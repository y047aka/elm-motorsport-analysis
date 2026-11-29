module TimelineFeed.Catalog exposing
    ( catalogId, flagName, ratingName
    , Feed, Post, Node(..), Segments(..), Rating
    , fromSurface, countUpTo
    )

{-| The timeline column's A2UI catalog: the components a surface for it may hold, and `fromSurface`, the reading of one into a `Feed`.

A post is a frame of three slots, and what fills a slot is a tree of the components below, so a post of a new kind is a new arrangement of them rather than a new component.

| Component | Properties |
| ------------------- | ----------------------------------------------------------------------------------------------- |
| `Feed` | `head`, `empty`, `end` (strings); `children` (`Post`s) |
| `Post` | `key`, `author`, `stamp` (strings); `elapsed` (race milliseconds); `avatar`, `headline`, `body` (one component's id each) |
| `Text` | `text` |
| `Row` | `children` -- laid side by side, centred on one line |
| `Column` | `children` -- stacked |
| `Line` | `children` -- run together as one line of text |
| `CarAvatar` | `carNumber` |
| `RaceControlAvatar` | `flag`? (`flagName`'s spelling) |
| `ClassMark` | `carNumber` |
| `LapTime` | `time` (milliseconds), `rating` (`ratingName`'s spelling) |
| `SegmentStrip` | `miniSectors` or `sectors`: `[{name, time?, rating?}]` |
| `DriverName` | `name` -- as the timing feed spells it |
| `Handover` | `handedOver`, `tookOver` -- two names as the feed spells them |

`children` is a list of ids. A car is named by its number and nothing more: its colours, class and team are the field's, looked up where it is drawn.
A driver is named as the feed spells them, and how a name is shortened is the renderer's.
The backend's `Round.TimelineFeed` is the producer this catalog is written for, and writes these names and spellings on its own side; `catalogId` is where the two agree.
There is no property for a colour or a class name: how each component looks is the renderer's.

The posts are revealed by the race clock against their `elapsed`, so a surface whose posts are out of that order is refused rather than revealed out of turn.
A surface whose components nest deeper than `maxDepth` is refused too, which is what stops one whose components name each other in a ring.

@docs catalogId, flagName, ratingName
@docs Feed, Post, Node, Segments, Rating
@docs fromSurface, countUpTo

-}

import A2ui exposing (Component, Surface, Value(..))
import Array exposing (Array)
import Dict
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
            case Dict.get name c.properties of
                Just (JString id) ->
                    node s maxDepth id

                _ ->
                    Err (c.id ++ "." ++ name ++ " names no component")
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
            optional (expectString >> Result.andThen flagOf) c "flag"
                |> Result.map RaceControlAvatar

        "ClassMark" ->
            Result.map ClassMark (string c "carNumber")

        "LapTime" ->
            Result.map2 (\time rating -> LapTime { time = time, rating = rating })
                (int_ c "time")
                (required (expectString >> Result.andThen ratingOf) c "rating")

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
        ( Just miniSectors, Nothing ) ->
            cellsOf miniSectors |> Result.map (ByMiniSectors >> SegmentStrip) |> Result.mapError (prefix c "miniSectors")

        ( Nothing, Just sectors ) ->
            cellsOf sectors |> Result.map (bySector >> BySectors >> SegmentStrip) |> Result.mapError (prefix c "sectors")

        _ ->
            Err (c.id ++ " holds neither miniSectors nor sectors, or both")


cellsOf : Value -> Result String (List { name : String, value : Rating })
cellsOf value =
    case value of
        JArray elements ->
            Array.toList elements |> List.map cellOf |> combine

        _ ->
            Err "is not a list"


cellOf : Value -> Result String { name : String, value : Rating }
cellOf value =
    case value of
        JObject fields ->
            let
                field name read =
                    case Dict.get name fields of
                        Nothing ->
                            Ok Nothing

                        Just JNull ->
                            Ok Nothing

                        Just v ->
                            Result.map Just (read v)
            in
            Result.map3 (\name time level -> { name = name, value = Maybe.map2 Performance.RatedTime time level })
                (Dict.get "name" fields |> Result.fromMaybe "a cell has no name" |> Result.andThen expectString)
                (field "time" expectInt)
                (field "rating" (expectString >> Result.andThen ratingOf))

        _ ->
            Err "a cell is not an object"


{-| A sector the list does not name has no rating, as a sector the feed gave no time for has none.
-}
bySector : List { name : String, value : Rating } -> BySector Rating
bySector list =
    let
        byName =
            Dict.fromList (List.map (\cell -> ( cell.name, cell.value )) list)
    in
    Sector.initialize (\sector -> Dict.get (Sector.toString sector) byName |> Maybe.andThen identity)


flagOf : String -> Result String Flag
flagOf name =
    Flag.fromString name |> Result.fromMaybe ("no flag " ++ name)


ratingOf : String -> Result String PerformanceLevel
ratingOf name =
    case List.filter (\level -> ratingName level == name) [ Fastest, PersonalBest, Standard ] of
        level :: _ ->
            Ok level

        [] ->
            Err ("no rating " ++ name)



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
    required expectString


int_ : Component -> String -> Result String Int
int_ =
    required expectInt


required : (Value -> Result String a) -> Component -> String -> Result String a
required read c name =
    optional read c name
        |> Result.andThen (Result.fromMaybe (c.id ++ "." ++ name ++ " is missing"))


{-| A property that is not there, or is null, is `Nothing`; one that is there and of the wrong shape is an error.
-}
optional : (Value -> Result String a) -> Component -> String -> Result String (Maybe a)
optional read c name =
    case Dict.get name c.properties of
        Nothing ->
            Ok Nothing

        Just JNull ->
            Ok Nothing

        Just value ->
            read value |> Result.map Just |> Result.mapError (prefix c name)


expectString : Value -> Result String String
expectString value =
    case value of
        JString s ->
            Ok s

        _ ->
            Err "is not a string"


expectInt : Value -> Result String Int
expectInt value =
    case value of
        JNumber n ->
            if toFloat (round n) == n then
                Ok (round n)

            else
                Err "is not a whole number"

        _ ->
            Err "is not a number"


prefix : Component -> String -> String -> String
prefix c name problem =
    c.id ++ "." ++ name ++ " " ++ problem


andMap : Result String a -> Result String (a -> b) -> Result String b
andMap =
    Result.map2 (|>)


combine : List (Result String a) -> Result String (List a)
combine =
    List.foldr (Result.map2 (::)) (Ok [])
