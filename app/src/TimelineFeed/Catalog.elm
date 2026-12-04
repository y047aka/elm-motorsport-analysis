module TimelineFeed.Catalog exposing
    ( catalogId
    , Feed, Post, Node(..), Stop, Seat, Finisher, Chase, Segments(..), Rating
    , fromSurface
    )

{-| The reading of a surface written in the timeline column's A2UI catalog into a `Feed`.

The catalog itself is `data/a2ui/timeline.catalog.json`: the components, their properties and what each means are its, and the backend's tests hold what `Round.TimelineFeed` writes to it.
`TimelineFeedTest` reads both kept rounds' own `_timeline.jsonl` -- the bytes `app/codegen/ServedFeed.elm` puts into the app's tests -- back through this reading, so a property the two sides spell differently fails there. A component no kept round writes is still read here by hand.

A component whose properties are not what the catalog says is refused, and so is a driver
named by nothing a name can be read from: a driver is read into a `Driver` here, as the laps
are, so every name the timeline draws is spelled by `Motorsport.Driver`.

@docs catalogId
@docs Feed, Post, Node, Stop, Seat, Finisher, Chase, Segments, Rating
@docs fromSurface

-}

import A2ui exposing (Component, Surface)
import Array exposing (Array)
import Decode.Driver
import Dict
import Json.Decode as Decode exposing (Decoder)
import Json.Decode.Extra exposing (optionalNullableField)
import Motorsport.Driver exposing (Driver)
import Motorsport.Duration exposing (Duration)
import Motorsport.Lap.Performance as Performance exposing (PerformanceLevel(..))
import Motorsport.MiniSector exposing (MiniSectors)
import Motorsport.Race.Car exposing (CarNumber)
import Motorsport.Sector as Sector exposing (BySector)


catalogId : String
catalogId =
    "urn:elm-motorsport-analysis:a2ui:catalog:timeline:1"


{-| A rating as a segment's `rating` spells it.
-}
ratingName : PerformanceLevel -> String
ratingName level =
    case level of
        Fastest ->
            "fastest"

        PersonalBest ->
            "personalBest"

        Standard ->
            "standard"


type alias Feed =
    { empty : String
    , end : String
    , posts : Array Post
    }


{-| `key` is the post's component id. `headline` is the name of what happened, which the
backend writes as a `Text` and nothing else. `car` is the car a `CarPost` is about, and
`body` is absent where the headline says all there is.
-}
type alias Post =
    { key : String
    , elapsed : Duration
    , headline : String
    , car : Maybe CarNumber
    , body : Maybe Node
    }


type Node
    = Text String
    | Lap Int
    | LeadTaken { from : CarNumber, lap : Int }
    | Neutralisation { since : Duration, until : Maybe Duration }
    | Battle (List Chase)
    | FastestLap { driver : Driver, time : Duration, lap : Int, beat : Maybe Duration, segments : Segments }
    | PitWindow (List Stop)
    | Finish (List Finisher)


{-| Whom a stop's post stands under: the driver the car goes back out under, and the
driver it came in under where that was someone else.
-}
type alias Seat =
    { driver : Driver
    , handedOver : Maybe Driver
    }


{-| One car's turn down the lane, when, the lap it came in on, and how long the lane took: the app shows the stops
of a window its own clock has reached. The round times every stop. A stop names the driver
its car goes back out under, since a wave is drawn as one post.
-}
type alias Stop =
    { carNumber : CarNumber
    , enteredAt : Duration
    , lap : Int
    , laneTime : Duration
    , seat : Seat
    }


{-| A car taking the chequered flag, and when: the app shows the cars its own clock has
reached, in the order they crossed the line.
-}
type alias Finisher =
    { carNumber : CarNumber
    , crossedAt : Duration
    }


{-| One car closing on the car ahead of it, at milliseconds a lap, and the chasing car's
crossing that opened the chase: the app shows the chases of a fight its own clock has
reached. Each car comes with who drove it on that lap.
-}
type alias Chase =
    { carNumber : CarNumber
    , driver : Driver
    , ahead : CarNumber
    , aheadDriver : Driver
    , msPerLap : Int
    , crossedAt : Duration
    }


type alias Rating =
    Maybe Performance.RatedTime


type Segments
    = BySectors (BySector Rating)
    | ByMiniSectors (MiniSectors Rating)



-- READING A SURFACE BACK


fromSurface : Surface -> Result String Feed
fromSurface s =
    if s.catalogId /= catalogId then
        Err ("catalog " ++ s.catalogId ++ " is not " ++ catalogId)

    else
        A2ui.component s "root"
            |> Result.andThen (A2ui.ofType "Feed")
            |> Result.andThen (feed s)


feed : Surface -> Component -> Result String Feed
feed s c =
    Result.map3 Feed
        (string c "empty")
        (string c "end")
        (A2ui.children c "children"
            |> Result.andThen (List.map (A2ui.component s >> Result.andThen (post s)) >> combine)
            |> Result.map Array.fromList
        )


post : Surface -> Component -> Result String Post
post s c =
    let
        child id =
            A2ui.component s id |> Result.andThen node

        car =
            case c.component of
                "CarPost" ->
                    Result.map Just (string c "carNumber")

                "Post" ->
                    Ok Nothing

                other ->
                    Err (c.id ++ " is a " ++ other ++ ", not a Post or a CarPost")
    in
    Ok (Post c.id)
        |> andMap (int_ c "elapsed")
        |> andMap
            (string c "headline"
                |> Result.andThen (A2ui.component s)
                |> Result.andThen (A2ui.ofType "Text")
                |> Result.andThen (\t -> string t "text")
            )
        |> andMap car
        |> andMap
            (A2ui.optional Decode.string c "body"
                |> Result.andThen (Maybe.map (child >> Result.map Just) >> Maybe.withDefault (Ok Nothing))
            )


node : Component -> Result String Node
node c =
    case c.component of
        "Text" ->
            Result.map Text (string c "text")

        "Lap" ->
            Result.map Lap (int_ c "lap")

        "LeadTaken" ->
            Result.map2 (\from lap -> LeadTaken { from = from, lap = lap })
                (string c "from")
                (int_ c "lap")

        "Neutralisation" ->
            Result.map2 (\since until -> Neutralisation { since = since, until = until })
                (int_ c "since")
                (A2ui.optional Decode.int c "until")

        "PitWindow" ->
            A2ui.required (Decode.list stopDecoder) c "stops"
                |> Result.map PitWindow

        "Finish" ->
            A2ui.required (Decode.list finisherDecoder) c "finishers"
                |> Result.map Finish

        "Battle" ->
            A2ui.required (Decode.list chaseDecoder) c "chases"
                |> Result.map Battle

        "FastestLap" ->
            Result.map5 (\driver time lap beat segments_ -> FastestLap { driver = driver, time = time, lap = lap, beat = beat, segments = segments_ })
                (A2ui.required Decode.Driver.decoder c "driver")
                (int_ c "time")
                (int_ c "lap")
                (A2ui.optional Decode.int c "beat")
                (segments c)

        other ->
            Err (c.id ++ " is a " ++ other ++ ", which the catalog has no component for")


stopDecoder : Decoder Stop
stopDecoder =
    Decode.map5 Stop
        (Decode.field "carNumber" Decode.string)
        (Decode.field "enteredAt" Decode.int)
        (Decode.field "lap" Decode.int)
        (Decode.field "laneTime" Decode.int)
        seatDecoder


chaseDecoder : Decoder Chase
chaseDecoder =
    Decode.map6 Chase
        (Decode.field "carNumber" Decode.string)
        (Decode.field "driver" Decode.Driver.decoder)
        (Decode.field "ahead" Decode.string)
        (Decode.field "aheadDriver" Decode.Driver.decoder)
        (Decode.field "msPerLap" Decode.int)
        (Decode.field "crossedAt" Decode.int)


finisherDecoder : Decoder Finisher
finisherDecoder =
    Decode.map2 Finisher
        (Decode.field "carNumber" Decode.string)
        (Decode.field "crossedAt" Decode.int)


{-| Whom a stop's post stands under. Every stop names its driver: the feed names the driver
of every lap.
-}
seatDecoder : Decoder Seat
seatDecoder =
    Decode.map2 Seat
        (Decode.field "driver" Decode.Driver.decoder)
        (optionalNullableField "handedOver" Decode.Driver.decoder)


segments : Component -> Result String Segments
segments c =
    Result.map2 (|>)
        (A2ui.required (Decode.list cellDecoder) c "cells")
        (string c "grain"
            |> Result.andThen
                (\grain ->
                    case grain of
                        "sectors" ->
                            Ok (bySector >> BySectors)

                        "miniSectors" ->
                            Ok ByMiniSectors

                        _ ->
                            Err (c.id ++ ".grain is " ++ grain ++ ", which is neither sectors nor miniSectors")
                )
        )


cellDecoder : Decoder { name : String, value : Rating }
cellDecoder =
    Decode.map3 (\name time level -> { name = name, value = Maybe.map2 Performance.RatedTime time level })
        (Decode.field "name" Decode.string)
        (optionalNullableField "time" Decode.int)
        (optionalNullableField "rating" ratingDecoder)


{-| A sector the list does not name has no rating, as a sector the feed gave no time for has none.
-}
bySector : List { name : String, value : Rating } -> BySector Rating
bySector list =
    let
        byName =
            Dict.fromList (List.map (\cell -> ( cell.name, cell.value )) list)
    in
    Sector.initialize (\sector -> Dict.get (Sector.toString sector) byName |> Maybe.andThen identity)


ratingDecoder : Decoder PerformanceLevel
ratingDecoder =
    Decode.string
        |> Decode.andThen
            (\name ->
                case List.filter (\level -> ratingName level == name) [ Fastest, PersonalBest, Standard ] of
                    level :: _ ->
                        Decode.succeed level

                    [] ->
                        Decode.fail ("no rating " ++ name)
            )



-- HELPERS


string : Component -> String -> Result String String
string =
    A2ui.required Decode.string


int_ : Component -> String -> Result String Int
int_ =
    A2ui.required Decode.int


andMap : Result String a -> Result String (a -> b) -> Result String b
andMap =
    Result.map2 (|>)


combine : List (Result String a) -> Result String (List a)
combine =
    List.foldr (Result.map2 (::)) (Ok [])
