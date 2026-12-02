module TimelineFeed.Catalog exposing
    ( catalogId
    , Feed, Post, By(..), Node(..), Stop, Seat, Finisher, Segments(..), Rating
    , fromSurface
    )

{-| The reading of a surface written in the timeline column's A2UI catalog into a `Feed`.

The catalog itself is `data/a2ui/timeline.catalog.json`: the components, their properties and what each means are its, and the backend's tests hold what `Round.TimelineFeed` writes to it.
`TimelineFeedTest` reads both kept rounds' own `_timeline.jsonl` -- the bytes `app/codegen/ServedFeed.elm` puts into the app's tests -- back through this reading, so a property the two sides spell differently fails there. A component no kept round writes is still read here by hand.

A component whose properties are not what the catalog says is refused.

@docs catalogId
@docs Feed, Post, By, Node, Stop, Seat, Finisher, Segments, Rating
@docs fromSurface

-}

import A2ui exposing (Component, Surface)
import Array exposing (Array)
import Dict
import Json.Decode as Decode exposing (Decoder)
import Json.Decode.Extra exposing (optionalNullableField)
import Motorsport.Duration exposing (Duration)
import Motorsport.Flag as Flag exposing (Flag)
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


{-| `key` is the post's component id.
-}
type alias Post =
    { key : String
    , elapsed : Duration
    , by : By
    , body : Node
    , stamp : String
    }


{-| A `CarPost`'s car, or a `Post`'s three slots.
-}
type By
    = ByCar CarNumber
    | ByFrame { avatar : Node, headline : Node, author : Node }


type Node
    = Text String
    | RaceControlAvatar (Maybe Flag)
    | PitWindowAvatar
    | PitStop { laneTime : Maybe Duration, seat : Maybe Seat }
    | Chasing CarNumber Int
    | FastestLap { driver : String, time : Duration, segments : Segments }
    | PitWindow (List Stop)
    | FinishAvatar
    | Finish (List Finisher)


{-| Whom a stop's post stands under: the driver the car goes back out under, and the
name the driver came in under where that was someone else. Both are spelled as the timing
feed spells them.
-}
type alias Seat =
    { driver : String
    , handedOver : Maybe String
    }


{-| One car's turn down the lane, and when: the app shows the stops of a window its own
clock has reached. A stop names the driver its car goes back out under, since a wave is
drawn as one post.
-}
type alias Stop =
    { carNumber : CarNumber
    , enteredAt : Duration
    , laneTime : Maybe Duration
    , seat : Maybe Seat
    }


{-| A car taking the chequered flag, and when: the app shows the cars its own clock has
reached, in the order they crossed the line.
-}
type alias Finisher =
    { carNumber : CarNumber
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
        slot name =
            string c name |> Result.andThen (A2ui.component s) |> Result.andThen node

        by =
            case c.component of
                "CarPost" ->
                    Result.map ByCar (string c "carNumber")

                "Post" ->
                    Result.map3 (\avatar headline author -> ByFrame { avatar = avatar, headline = headline, author = author })
                        (slot "avatar")
                        (slot "headline")
                        (slot "author")

                other ->
                    Err (c.id ++ " is a " ++ other ++ ", not a Post or a CarPost")
    in
    Result.map4 (Post c.id)
        (int_ c "elapsed")
        by
        (slot "body")
        (string c "stamp")


node : Component -> Result String Node
node c =
    case c.component of
        "Text" ->
            Result.map Text (string c "text")

        "RaceControlAvatar" ->
            A2ui.optional flagDecoder c "flag"
                |> Result.map RaceControlAvatar

        "PitWindowAvatar" ->
            Ok PitWindowAvatar

        "PitWindow" ->
            A2ui.required (Decode.list stopDecoder) c "stops"
                |> Result.map PitWindow

        "FinishAvatar" ->
            Ok FinishAvatar

        "Finish" ->
            A2ui.required (Decode.list finisherDecoder) c "finishers"
                |> Result.map Finish

        "PitStop" ->
            Result.map2 (\lane seat -> PitStop { laneTime = lane, seat = seat })
                (A2ui.optional Decode.int c "laneTime")
                (seatFrom c)

        "Chasing" ->
            Result.map2 Chasing
                (string c "ahead")
                (int_ c "msPerLap")

        "FastestLap" ->
            Result.map3 (\driver time segments_ -> FastestLap { driver = driver, time = time, segments = segments_ })
                (string c "driver")
                (int_ c "time")
                (segments c)

        other ->
            Err (c.id ++ " is a " ++ other ++ ", which the catalog has no component for")


stopDecoder : Decoder Stop
stopDecoder =
    Decode.map4 Stop
        (Decode.field "carNumber" Decode.string)
        (Decode.field "enteredAt" Decode.int)
        (optionalNullableField "laneTime" Decode.int)
        seatDecoder


finisherDecoder : Decoder Finisher
finisherDecoder =
    Decode.map2 Finisher
        (Decode.field "carNumber" Decode.string)
        (Decode.field "crossedAt" Decode.int)


{-| Whom a stop's post stands under. A stop whose laps name nobody names nobody, and a
`handedOver` with no `driver` beside it is read as no seat.
-}
seatDecoder : Decoder (Maybe Seat)
seatDecoder =
    Decode.maybe
        (Decode.map2 Seat
            (Decode.field "driver" Decode.string)
            (optionalNullableField "handedOver" Decode.string)
        )


{-| The same seat read off the properties of a component rather than out of a JSON object.
-}
seatFrom : Component -> Result String (Maybe Seat)
seatFrom c =
    A2ui.optional Decode.string c "driver"
        |> Result.andThen
            (\driver ->
                A2ui.optional Decode.string c "handedOver"
                    |> Result.map (\handedOver -> Maybe.map (\who -> Seat who handedOver) driver)
            )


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


flagDecoder : Decoder Flag
flagDecoder =
    Decode.string
        |> Decode.andThen
            (\name ->
                Flag.fromString name
                    |> Maybe.map Decode.succeed
                    |> Maybe.withDefault (Decode.fail ("no flag " ++ name))
            )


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
