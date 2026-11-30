module TimelineFeed.Catalog exposing
    ( catalogId, flagName, ratingName
    , Feed, Post, Node(..), Segments(..), Rating
    , fromSurface, countUpTo
    )

{-| The reading of a surface written in the timeline column's A2UI catalog into a `Feed`, and the catalog's spellings the renderer needs.

The catalog itself is `data/a2ui/timeline.catalog.json`: the components, their properties and what each means are its, and the backend's tests hold what `Round.TimelineFeed` writes to it.
Nothing holds this reading to it but the lines of a backend file `TimelineFeedTest` reads, so a component or a property added there is read here by hand.

A component whose properties are not what the catalog says is refused, and so is a surface whose posts are out of the order of their `elapsed`, which the race clock reveals them by.
A surface whose components nest deeper than `maxDepth` is refused too, which is what stops one whose components name each other in a ring.

@docs catalogId, flagName, ratingName
@docs Feed, Post, Node, Segments, Rating
@docs fromSurface, countUpTo

-}

import A2ui exposing (Component, Surface)
import Array exposing (Array)
import Dict
import Json.Decode as Decode exposing (Decoder)
import Json.Decode.Extra exposing (optionalNullableField)
import Motorsport.Duration exposing (Duration)
import Motorsport.Flag as Flag exposing (Flag(..))
import Motorsport.Instant as Instant exposing (Instant)
import Motorsport.Lap.Performance as Performance exposing (PerformanceLevel(..))
import Motorsport.MiniSector exposing (MiniSectors)
import Motorsport.Race.Car exposing (CarNumber)
import Motorsport.Sector as Sector exposing (BySector)


catalogId : String
catalogId =
    "urn:elm-motorsport-analysis:a2ui:catalog:timeline:1"


{-| A flag as `RaceControlAvatar.flag` spells it: the spelling the Flix `Motorsport.Flag` writes, which `Flag.fromString` reads back.
-}
flagName : Flag -> String
flagName flag =
    case flag of
        FullCourseYellow ->
            "fullCourseYellow"

        SafetyCar ->
            "safetyCar"

        RedFlag ->
            "redFlag"

        GreenFlag ->
            "greenFlag"


{-| A rating as `LapTime.rating` and a segment's `rating` spell it.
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
    { head : String
    , empty : String
    , end : String
    , posts : Array Post
    }


type alias Post =
    { key : String
    , elapsed : Duration
    , avatar : Node
    , headline : Node
    , author : String
    , body : Node
    , stamp : String
    }


type Node
    = Text String
    | Row (List Node)
    | Column (List Node)
    | Line (List Node)
    | CarAvatar CarNumber
    | RaceControlAvatar (Maybe Flag)
    | ClassMark CarNumber
    | LapTime { time : Duration, rating : PerformanceLevel }
    | SegmentStrip Segments
    | DriverName String
    | Handover { handedOver : String, tookOver : String }


type alias Rating =
    Maybe Performance.RatedTime


type Segments
    = BySectors (BySector Rating)
    | ByMiniSectors (MiniSectors Rating)


{-| How many posts the race clock has reached.
-}
countUpTo : Instant -> Feed -> Int
countUpTo clock f =
    search (Instant.toDuration clock) f.posts 0 (Array.length f.posts)


search : Duration -> Array Post -> Int -> Int -> Int
search clock all low high =
    if low >= high then
        low

    else
        let
            mid =
                low + ((high - low) // 2)
        in
        case Array.get mid all of
            Just p ->
                if p.elapsed <= clock then
                    search clock all (mid + 1) high

                else
                    search clock all low mid

            Nothing ->
                low



-- READING A SURFACE BACK


maxDepth : Int
maxDepth =
    32


fromSurface : Surface -> Result String Feed
fromSurface s =
    if s.catalogId /= catalogId then
        Err ("catalog " ++ s.catalogId ++ " is not " ++ catalogId)

    else
        named s "root"
            |> Result.andThen (expect "Feed")
            |> Result.andThen (feed s)
            |> Result.andThen inOrder


inOrder : Feed -> Result String Feed
inOrder f =
    let
        ordered p ( previous, ok ) =
            ( p.elapsed, ok && previous <= p.elapsed )
    in
    if Array.foldl ordered ( 0, True ) f.posts |> Tuple.second then
        Ok f

    else
        Err "the posts are not in the order of their elapsed time"


feed : Surface -> Component -> Result String Feed
feed s c =
    Result.map4 Feed
        (string c "head")
        (string c "empty")
        (string c "end")
        (childrenOf c
            |> Result.andThen (List.map (\id -> named s id |> Result.andThen (expect "Post") |> Result.andThen (post s)) >> combine)
            |> Result.map Array.fromList
        )


post : Surface -> Component -> Result String Post
post s c =
    let
        slot name =
            string c name |> Result.andThen (node s maxDepth)
    in
    Ok Post
        |> andMap (string c "key")
        |> andMap (int_ c "elapsed")
        |> andMap (slot "avatar")
        |> andMap (slot "headline")
        |> andMap (string c "author")
        |> andMap (slot "body")
        |> andMap (string c "stamp")


node : Surface -> Int -> String -> Result String Node
node s depth id =
    if depth <= 0 then
        Err (id ++ " is nested deeper than " ++ String.fromInt maxDepth)

    else
        named s id |> Result.andThen (nodeOf s depth)


nodeOf : Surface -> Int -> Component -> Result String Node
nodeOf s depth c =
    let
        container tag =
            childrenOf c
                |> Result.andThen (List.map (node s (depth - 1)) >> combine)
                |> Result.map tag
    in
    case c.component of
        "Text" ->
            Result.map Text (string c "text")

        "Row" ->
            container Row

        "Column" ->
            container Column

        "Line" ->
            container Line

        "CarAvatar" ->
            Result.map CarAvatar (string c "carNumber")

        "RaceControlAvatar" ->
            optional flagDecoder c "flag"
                |> Result.map RaceControlAvatar

        "ClassMark" ->
            Result.map ClassMark (string c "carNumber")

        "LapTime" ->
            Result.map2 (\time rating -> LapTime { time = time, rating = rating })
                (int_ c "time")
                (required ratingDecoder c "rating")

        "SegmentStrip" ->
            segmentStrip c

        "DriverName" ->
            Result.map DriverName (string c "name")

        "Handover" ->
            Result.map2 (\handedOver tookOver -> Handover { handedOver = handedOver, tookOver = tookOver })
                (string c "handedOver")
                (string c "tookOver")

        other ->
            Err (c.id ++ " is a " ++ other ++ ", which the catalog has no component for")


segmentStrip : Component -> Result String Node
segmentStrip c =
    case ( Dict.get "miniSectors" c.properties, Dict.get "sectors" c.properties ) of
        ( Just _, Nothing ) ->
            required (Decode.list cellDecoder) c "miniSectors" |> Result.map (ByMiniSectors >> SegmentStrip)

        ( Nothing, Just _ ) ->
            required (Decode.list cellDecoder) c "sectors" |> Result.map (bySector >> BySectors >> SegmentStrip)

        _ ->
            Err (c.id ++ " holds neither miniSectors nor sectors, or both")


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


named : Surface -> String -> Result String Component
named s id =
    Dict.get id s.components |> Result.fromMaybe ("no component " ++ id)


expect : String -> Component -> Result String Component
expect name c =
    if c.component == name then
        Ok c

    else
        Err (c.id ++ " is a " ++ c.component ++ ", not a " ++ name)


childrenOf : Component -> Result String (List String)
childrenOf c =
    A2ui.children c "children" |> Result.fromMaybe (c.id ++ " has no list of children")


string : Component -> String -> Result String String
string =
    required Decode.string


int_ : Component -> String -> Result String Int
int_ =
    required Decode.int


required : Decoder a -> Component -> String -> Result String a
required decoder c name =
    optional decoder c name
        |> Result.andThen (Result.fromMaybe (c.id ++ "." ++ name ++ " is missing"))


{-| A property that is not there, or is null, is `Nothing`; one that is there and of the wrong shape is an error.
-}
optional : Decoder a -> Component -> String -> Result String (Maybe a)
optional decoder c name =
    case Dict.get name c.properties of
        Nothing ->
            Ok Nothing

        Just value ->
            Decode.decodeValue (Decode.nullable decoder) value
                |> Result.mapError (Decode.errorToString >> prefix c name)


prefix : Component -> String -> String -> String
prefix c name problem =
    c.id ++ "." ++ name ++ " " ++ problem


andMap : Result String a -> Result String (a -> b) -> Result String b
andMap =
    Result.map2 (|>)


combine : List (Result String a) -> Result String (List a)
combine =
    List.foldr (Result.map2 (::)) (Ok [])
