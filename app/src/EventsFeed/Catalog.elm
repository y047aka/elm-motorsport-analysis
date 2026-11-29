module EventsFeed.Catalog exposing
    ( catalogId, flagName, ratingName
    , Feed, Post, Node(..), Segments(..), Rating
    , components, fromSurface, countUpTo
    )

{-| The events column's A2UI catalog: the components a surface for it may hold, written out of a `Feed` by `components` and read back into one by `fromSurface`.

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

`children` is a list of ids or a template. A car is named by its number and nothing more: its colours, class and team are the field's, looked up where it is drawn.
A driver is named as the feed spells them, and how a name is shortened is the renderer's.
The backend's `Round.EventsFeed` is the producer this catalog is written for, and writes these names and spellings on its own side; `catalogId` is where the two agree.
There is no property for a colour or a class name: how each component looks is the renderer's.

The posts are revealed by the race clock against their `elapsed`, so a surface whose posts are out of that order is refused rather than revealed out of turn.
A surface whose components nest deeper than `maxDepth` is refused too, which is what stops one whose components name each other in a ring.

@docs catalogId, flagName, ratingName
@docs Feed, Post, Node, Segments, Rating
@docs components, fromSurface, countUpTo

-}

import A2ui exposing (Component, Scope, Surface, Value(..))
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
    "urn:elm-motorsport-analysis:a2ui:catalog:events-feed:3"


{-| A flag as `RaceControlAvatar.flag` spells it: the timeline file's spelling, which `Flag.fromString` reads back.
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



-- WRITING A FEED OUT


{-| The feed as components, every property a literal. The ids are the components' places in the tree: `root`, its `n`th post `p<n>`, and a slot's components below the post's.
-}
components : Feed -> List Component
components f =
    let
        postIds =
            List.indexedMap (\i _ -> "p" ++ String.fromInt i) (Array.toList f.posts)
    in
    component "root"
        "Feed"
        [ ( "head", JString f.head )
        , ( "empty", JString f.empty )
        , ( "end", JString f.end )
        , ( "children", idList postIds )
        ]
        :: List.concat (List.map2 postComponents postIds (Array.toList f.posts))


postComponents : String -> Post -> List Component
postComponents id p =
    component id
        "Post"
        [ ( "key", JString p.key )
        , ( "elapsed", int p.elapsed )
        , ( "author", JString p.author )
        , ( "stamp", JString p.stamp )
        , ( "avatar", JString (id ++ ".avatar") )
        , ( "headline", JString (id ++ ".headline") )
        , ( "body", JString (id ++ ".body") )
        ]
        :: nodeComponents (id ++ ".avatar") p.avatar
        ++ nodeComponents (id ++ ".headline") p.headline
        ++ nodeComponents (id ++ ".body") p.body


nodeComponents : String -> Node -> List Component
nodeComponents id n =
    let
        leaf name properties =
            [ component id name properties ]

        container name nodes =
            let
                ids =
                    List.indexedMap (\i _ -> id ++ "." ++ String.fromInt i) nodes
            in
            component id name [ ( "children", idList ids ) ]
                :: List.concat (List.map2 nodeComponents ids nodes)
    in
    case n of
        Text s ->
            leaf "Text" [ ( "text", JString s ) ]

        Row nodes ->
            container "Row" nodes

        Column nodes ->
            container "Column" nodes

        Line nodes ->
            container "Line" nodes

        CarAvatar carNumber ->
            leaf "CarAvatar" [ ( "carNumber", JString carNumber ) ]

        RaceControlAvatar flag ->
            leaf "RaceControlAvatar" (present "flag" (Maybe.map (flagName >> JString) flag))

        ClassMark carNumber ->
            leaf "ClassMark" [ ( "carNumber", JString carNumber ) ]

        LapTime t ->
            leaf "LapTime" [ ( "time", int t.time ), ( "rating", JString (ratingName t.rating) ) ]

        SegmentStrip (BySectors sectors) ->
            leaf "SegmentStrip" [ ( "sectors", cells (List.map (Tuple.mapFirst Sector.toString) (Sector.toList sectors)) ) ]

        SegmentStrip (ByMiniSectors miniSectors) ->
            leaf "SegmentStrip" [ ( "miniSectors", cells (List.map (\entry -> ( entry.name, entry.value )) miniSectors) ) ]

        DriverName name ->
            leaf "DriverName" [ ( "name", JString name ) ]

        Handover names ->
            leaf "Handover" [ ( "handedOver", JString names.handedOver ), ( "tookOver", JString names.tookOver ) ]


cells : List ( String, Rating ) -> Value
cells =
    List.map
        (\( name, rating ) ->
            JObject
                (Dict.fromList
                    (( "name", JString name )
                        :: present "time" (Maybe.map (.time >> int) rating)
                        ++ present "rating" (Maybe.map (.performance >> ratingName >> JString) rating)
                    )
                )
        )
        >> Array.fromList
        >> JArray


component : String -> String -> List ( String, Value ) -> Component
component id name properties =
    { id = id, component = name, properties = Dict.fromList properties }


idList : List String -> Value
idList =
    List.map JString >> Array.fromList >> JArray


int : Int -> Value
int =
    toFloat >> JNumber


present : String -> Maybe Value -> List ( String, Value )
present key =
    Maybe.map (\value -> [ ( key, value ) ]) >> Maybe.withDefault []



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
        (string s A2ui.root c "head")
        (string s A2ui.root c "empty")
        (string s A2ui.root c "end")
        (childrenOf s A2ui.root c
            |> Result.andThen (List.map (\( scope, id ) -> named s id |> Result.andThen (expect "Post") |> Result.andThen (post s scope)) >> combine)
            |> Result.map Array.fromList
        )


post : Surface -> Scope -> Component -> Result String Post
post s scope c =
    let
        slot name =
            case Dict.get name c.properties of
                Just (JString id) ->
                    node s maxDepth scope id

                _ ->
                    Err (c.id ++ "." ++ name ++ " names no component")
    in
    Ok Post
        |> andMap (string s scope c "key")
        |> andMap (int_ s scope c "elapsed")
        |> andMap (slot "avatar")
        |> andMap (slot "headline")
        |> andMap (string s scope c "author")
        |> andMap (slot "body")
        |> andMap (string s scope c "stamp")


node : Surface -> Int -> Scope -> String -> Result String Node
node s depth scope id =
    if depth <= 0 then
        Err (id ++ " is nested deeper than " ++ String.fromInt maxDepth)

    else
        named s id |> Result.andThen (nodeOf s depth scope)


nodeOf : Surface -> Int -> Scope -> Component -> Result String Node
nodeOf s depth scope c =
    let
        container tag =
            childrenOf s scope c
                |> Result.andThen (List.map (\( childScope, id ) -> node s (depth - 1) childScope id) >> combine)
                |> Result.map tag
    in
    case c.component of
        "Text" ->
            Result.map Text (string s scope c "text")

        "Row" ->
            container Row

        "Column" ->
            container Column

        "Line" ->
            container Line

        "CarAvatar" ->
            Result.map CarAvatar (string s scope c "carNumber")

        "RaceControlAvatar" ->
            optional (expectString >> Result.andThen flagOf) s scope c "flag"
                |> Result.map RaceControlAvatar

        "ClassMark" ->
            Result.map ClassMark (string s scope c "carNumber")

        "LapTime" ->
            Result.map2 (\time rating -> LapTime { time = time, rating = rating })
                (int_ s scope c "time")
                (required (expectString >> Result.andThen ratingOf) s scope c "rating")

        "SegmentStrip" ->
            segmentStrip s scope c

        "DriverName" ->
            Result.map DriverName (string s scope c "name")

        "Handover" ->
            Result.map2 (\handedOver tookOver -> Handover { handedOver = handedOver, tookOver = tookOver })
                (string s scope c "handedOver")
                (string s scope c "tookOver")

        other ->
            Err (c.id ++ " is a " ++ other ++ ", which the catalog has no component for")


segmentStrip : Surface -> Scope -> Component -> Result String Node
segmentStrip s scope c =
    case ( A2ui.read s scope c "miniSectors", A2ui.read s scope c "sectors" ) of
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


{-| The components a container holds, each with the scope it is read in: its own for a list of ids, an item's for a template.
-}
childrenOf : Surface -> Scope -> Component -> Result String (List ( Scope, String ))
childrenOf s scope c =
    case A2ui.children c "children" of
        Just (A2ui.Static ids) ->
            Ok (List.map (Tuple.pair scope) ids)

        Just (A2ui.Template template) ->
            Ok (List.map (\item -> ( item, template.componentId )) (A2ui.items s scope template.path))

        Nothing ->
            Err (c.id ++ " has no children")


string : Surface -> Scope -> Component -> String -> Result String String
string =
    required expectString


int_ : Surface -> Scope -> Component -> String -> Result String Int
int_ =
    required expectInt


required : (Value -> Result String a) -> Surface -> Scope -> Component -> String -> Result String a
required read s scope c name =
    optional read s scope c name
        |> Result.andThen (Result.fromMaybe (c.id ++ "." ++ name ++ " is missing"))


{-| A property that is not there, or points at nothing, or is null, is `Nothing`; one that is there and of the wrong shape is an error.
-}
optional : (Value -> Result String a) -> Surface -> Scope -> Component -> String -> Result String (Maybe a)
optional read s scope c name =
    case A2ui.read s scope c name of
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
