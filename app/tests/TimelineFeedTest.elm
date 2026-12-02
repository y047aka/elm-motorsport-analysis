module TimelineFeedTest exposing (suite)

import A2ui exposing (Message(..))
import A2ui.Decode
import Array
import Dict
import Expect
import Internal.Jsonl as Jsonl
import Json.Encode as Encode
import Motorsport.Flag as Flag exposing (Flag(..))
import Motorsport.Lap.Performance as Performance exposing (PerformanceLevel(..))
import Motorsport.MiniSector as MiniSector
import Test exposing (Test, describe, test)
import TestHelpers.ServedFeed.Cota6h
import TestHelpers.ServedFeed.LeMans24h
import TimelineFeed
import TimelineFeed.Catalog as Catalog exposing (By(..), Node(..), Segments(..))


suite : Test
suite =
    describe "TimelineFeed"
        [ backend
        , served
        , handBuiltTests
        ]



-- THE BACKEND'S FILE


{-| Lines `Round.TimelineFeed` wrote for 2025's COTA, with the feed's `children` cut to the four posts kept: race control's safety car, a car chasing another, a fastest lap, and a stop that changed driver.
-}
cotaLines : String
cotaLines =
    [ """{ "version": "1.0", "createSurface": { "surfaceId": "timeline", "catalogId": "urn:elm-motorsport-analysis:a2ui:catalog:timeline:1" } }"""
    , """{ "version": "1.0", "updateComponents": { "surfaceId": "timeline", "components": [{ "id": "root", "component": "Feed", "empty": "Nothing has happened yet", "end": "You have reached the start of the race", "children": ["p1", "p2", "p3", "p40"] }] } }"""
    , """{ "version": "1.0", "updateComponents": { "surfaceId": "timeline", "components": [{ "id": "p1", "component": "Post", "elapsed": 199104, "stamp": "3:19", "avatar": "p1.avatar", "headline": "p1.headline", "author": "p1.author", "body": "p1.body" }, { "id": "p1.avatar", "component": "RaceControlAvatar", "flag": "safetyCar" }, { "id": "p1.headline", "component": "Text", "text": "Field" }, { "id": "p1.author", "component": "Text", "text": "Race Control" }, { "id": "p1.body", "component": "Text", "text": "Safety Car" }] } }"""
    , """{ "version": "1.0", "updateComponents": { "surfaceId": "timeline", "components": [{ "id": "p2", "component": "CarPost", "elapsed": 226693, "stamp": "3:46 · Lap 1", "carNumber": "77", "body": "p2.body" }, { "id": "p2.body", "component": "Chasing", "ahead": "88", "msPerLap": 1041 }] } }"""
    , """{ "version": "1.0", "updateComponents": { "surfaceId": "timeline", "components": [{ "id": "p3", "component": "CarPost", "elapsed": 387414, "stamp": "6:27 · Lap 2", "carNumber": "83", "body": "p3.body" }, { "id": "p3.body", "component": "FastestLap", "driver": "Philip HANSON", "time": 188310, "grain": "sectors", "cells": [{ "name": "S1", "time": 40152, "rating": "fastest" }, { "name": "S2", "time": 72811, "rating": "fastest" }, { "name": "S3", "time": 75347, "rating": "standard" }] }] } }"""
    , """{ "version": "1.0", "updateComponents": { "surfaceId": "timeline", "components": [{ "id": "p40", "component": "CarPost", "elapsed": 796461, "stamp": "13:16 · Lap 4", "carNumber": "87", "body": "p40.body" }, { "id": "p40.body", "component": "PitStop", "laneTime": 67461, "handedOver": "Clemens SCHMID", "driver": "Petru UMBRARESCU" }] } }"""
    ]
        |> String.join "\n"


backend : Test
backend =
    test "the backend's lines read as the posts they say" <|
        \_ ->
            Jsonl.decode A2ui.Decode.decoder cotaLines
                |> Result.andThen TimelineFeed.fromMessages
                |> Result.map (.posts >> Array.toList >> List.map (\p -> ( ( p.key, p.elapsed, p.stamp ), p.by, p.body )))
                |> Expect.equal
                    (Ok
                        [ ( ( "p1", 199104, "3:19" ), ByFrame { avatar = RaceControlAvatar (Just SafetyCar), headline = Text "Field", author = Text "Race Control" }, Text "Safety Car" )
                        , ( ( "p2", 226693, "3:46 · Lap 1" ), ByCar "77", Chasing "88" 1041 )
                        , ( ( "p3", 387414, "6:27 · Lap 2" )
                          , ByCar "83"
                          , FastestLap
                                { driver = "Philip HANSON"
                                , time = 188310
                                , segments =
                                    BySectors
                                        { s1 = Just { time = 40152, performance = Fastest }
                                        , s2 = Just { time = 72811, performance = Fastest }
                                        , s3 = Just { time = 75347, performance = Standard }
                                        }
                                }
                          )
                        , ( ( "p40", 796461, "13:16 · Lap 4" )
                          , ByCar "87"
                          , PitStop { laneTime = Just 67461, seat = Just { driver = "Petru UMBRARESCU", handedOver = Just "Clemens SCHMID" } }
                          )
                        ]
                    )



-- THE BACKEND'S OWN FILES, AS THE APP READS THEM


{-| How many of each thing a round's timeline holds, each one a property the backend
writes by name and this side reads by the same name.

A property renamed on one side and not the other moves a number here. The required
properties -- `carNumber`, `enteredAt`, `text`, `grain` -- fail the read outright; the
optional ones -- `laneTime`, `driver`, `handedOver`, `time`, `rating` -- arrive as
nothing, so the read alone would notice nothing.
-}
type alias Shapes =
    { posts : Int
    , carPosts : Int
    , flaggedAvatars : Int
    , textBodies : Int
    , stops : Int
    , stopsLaneTime : Int
    , stopsDriver : Int
    , stopsHandedOver : Int
    , windows : Int
    , windowStops : Int
    , windowStopsLaneTime : Int
    , windowStopsDriver : Int
    , windowStopsHandedOver : Int
    , finishes : Int
    , finishers : Int
    , fastestLaps : Int
    , fastestLapsMiniSectors : Int
    , ratedCells : Int
    }


{-| The counts, read off the decoded feed.
-}
shapes : Catalog.Feed -> Shapes
shapes f =
    let
        each : (Catalog.Post -> Int) -> Int
        each what =
            Array.foldl (\p n -> n + what p) 0 f.posts

        oneOr : Maybe a -> Int
        oneOr =
            Maybe.map (always 1) >> Maybe.withDefault 0

        laneTimeOf p =
            case p.body of
                PitStop { laneTime } ->
                    laneTime

                _ ->
                    Nothing

        seatOf p =
            case p.body of
                PitStop { seat } ->
                    seat

                _ ->
                    Nothing

        stopsOf p =
            case p.body of
                PitWindow stops ->
                    stops

                _ ->
                    []

        finishersOf p =
            case p.body of
                Finish finishers ->
                    finishers

                _ ->
                    []

        ratedCellsOf p =
            case p.body of
                FastestLap { segments } ->
                    case segments of
                        BySectors { s1, s2, s3 } ->
                            List.length (List.filter ((/=) Nothing) [ s1, s2, s3 ])

                        ByMiniSectors mini ->
                            mini |> MiniSector.values |> List.filter ((/=) Nothing) |> List.length

                _ ->
                    0
    in
    { posts = each (\_ -> 1)
    , carPosts =
        each
            (\p ->
                case p.by of
                    ByCar _ ->
                        1

                    _ ->
                        0
            )
    , flaggedAvatars =
        each
            (\p ->
                case p.by of
                    ByFrame { avatar } ->
                        case avatar of
                            RaceControlAvatar (Just _) ->
                                1

                            _ ->
                                0

                    _ ->
                        0
            )
    , textBodies =
        each
            (\p ->
                case p.body of
                    Text _ ->
                        1

                    _ ->
                        0
            )
    , stops =
        each
            (\p ->
                case p.body of
                    PitStop _ ->
                        1

                    _ ->
                        0
            )
    , stopsLaneTime = each (\p -> oneOr (laneTimeOf p))
    , stopsDriver = each (\p -> oneOr (seatOf p))
    , stopsHandedOver = each (\p -> seatOf p |> Maybe.andThen .handedOver |> oneOr)
    , windows =
        each
            (\p ->
                case p.body of
                    PitWindow _ ->
                        1

                    _ ->
                        0
            )
    , windowStops = each (\p -> List.length (stopsOf p))
    , windowStopsLaneTime = each (\p -> List.length (List.filter (\s -> s.laneTime /= Nothing) (stopsOf p)))
    , windowStopsDriver = each (\p -> List.length (List.filter (\s -> s.seat /= Nothing) (stopsOf p)))
    , windowStopsHandedOver = each (\p -> List.length (List.filter (\s -> Maybe.andThen .handedOver s.seat /= Nothing) (stopsOf p)))
    , finishes =
        each
            (\p ->
                case p.body of
                    Finish _ ->
                        1

                    _ ->
                        0
            )
    , finishers = each (\p -> List.length (finishersOf p))
    , fastestLaps =
        each
            (\p ->
                case p.body of
                    FastestLap _ ->
                        1

                    _ ->
                        0
            )
    , fastestLapsMiniSectors =
        each
            (\p ->
                case p.body of
                    FastestLap { segments } ->
                        case segments of
                            ByMiniSectors _ ->
                                1

                            _ ->
                                0

                    _ ->
                        0
            )
    , ratedCells = each ratedCellsOf
    }


leMans : Shapes
leMans =
    { posts = 977
    , carPosts = 525
    , flaggedAvatars = 24
    , textBodies = 48
    , stops = 404
    , stopsLaneTime = 404
    , stopsDriver = 404
    , stopsHandedOver = 129
    , windows = 426
    , windowStops = 1492
    , windowStopsLaneTime = 1492
    , windowStopsDriver = 1492
    , windowStopsHandedOver = 482
    , finishes = 1
    , finishers = 49
    , fastestLaps = 30
    , fastestLapsMiniSectors = 30
    , ratedCells = 448
    }


cota : Shapes
cota =
    { posts = 227
    , carPosts = 180
    , flaggedAvatars = 16
    , textBodies = 28
    , stops = 40
    , stopsLaneTime = 40
    , stopsDriver = 40
    , stopsHandedOver = 5
    , windows = 29
    , windowStops = 139
    , windowStopsLaneTime = 139
    , windowStopsDriver = 139
    , windowStopsHandedOver = 62
    , finishes = 1
    , finishers = 29
    , fastestLaps = 120
    , fastestLapsMiniSectors = 0
    , ratedCells = 360
    }


served : Test
served =
    let
        readsAs round lines expected =
            test round <|
                \_ ->
                    Jsonl.decode A2ui.Decode.decoder lines
                        |> Result.andThen TimelineFeed.fromMessages
                        |> Result.map shapes
                        |> Result.mapError (\problem -> round ++ " does not read: " ++ problem)
                        |> Expect.equal (Ok expected)
    in
    describe "the file the backend wrote reads through the decoder the column draws with"
        [ readsAs "2025/le_mans_24h" TestHelpers.ServedFeed.LeMans24h.lines leMans
        , readsAs "2025/cota_6h" TestHelpers.ServedFeed.Cota6h.lines cota
        ]


-- A SURFACE BUILT BY HAND


{-| A surface of one `Text`-bodied post per `elapsed`, every property a literal, with `extra` added to its components and the feed's `children` and the first body's `text` as given.
-}
handBuilt : { catalogId : String, children : Encode.Value, text : Encode.Value } -> List Int -> List A2ui.Component -> Result String Catalog.Feed
handBuilt given posts extra =
    let
        component id name properties =
            { id = id, component = name, properties = Dict.fromList properties }

        postComponents i elapsed =
            let
                id =
                    "p" ++ String.fromInt i
            in
            [ component id
                "Post"
                [ ( "elapsed", Encode.int elapsed )
                , ( "avatar", Encode.string (id ++ ".avatar") )
                , ( "headline", Encode.string (id ++ ".headline") )
                , ( "author", Encode.string (id ++ ".author") )
                , ( "body", Encode.string (id ++ ".body") )
                , ( "stamp", Encode.string "" )
                ]
            , component (id ++ ".avatar") "RaceControlAvatar" []
            , component (id ++ ".headline") "Text" [ ( "text", Encode.string "Field" ) ]
            , component (id ++ ".author") "Text" [ ( "text", Encode.string "Race Control" ) ]
            , component (id ++ ".body")
                "Text"
                [ ( "text"
                  , if i == 0 then
                        given.text

                    else
                        Encode.string ("post " ++ String.fromInt i)
                  )
                ]
            ]
    in
    [ CreateSurface { surfaceId = "timeline", catalogId = given.catalogId, components = [] }
    , UpdateComponents
        { surfaceId = "timeline"
        , components =
            component "root"
                "Feed"
                [ ( "empty", Encode.string "e" ), ( "end", Encode.string "n" ), ( "children", given.children ) ]
                :: List.concat (List.indexedMap postComponents posts)
                ++ extra
        }
    ]
        |> TimelineFeed.fromMessages


ids : List String -> Encode.Value
ids =
    Encode.list Encode.string


twoPosts : { catalogId : String, children : Encode.Value, text : Encode.Value }
twoPosts =
    { catalogId = Catalog.catalogId, children = ids [ "p0", "p1" ], text = Encode.string "post 0" }


handBuiltTests : Test
handBuiltTests =
    let
        unknown =
            [ { id = "p0.body", component = "Marquee", properties = Dict.empty } ]

        refused name result =
            test name <|
                \_ -> result |> Result.toMaybe |> Expect.equal Nothing
    in
    describe "a surface built by hand"
        [ test "reads as the posts it lists, in order" <|
            \_ ->
                handBuilt twoPosts [ 1, 2 ] []
                    |> Result.map (.posts >> Array.toList >> List.map (\p -> ( p.key, p.body )))
                    |> Expect.equal (Ok [ ( "p0", Text "post 0" ), ( "p1", Text "post 1" ) ])
        , refused "posts out of the clock's order are refused" (handBuilt twoPosts [ 2, 1 ] [])
        , refused "another catalog's surface is refused" (handBuilt { twoPosts | catalogId = "urn:another" } [ 1, 2 ] [])
        , refused "a component the catalog has none of is refused" (handBuilt twoPosts [ 1, 2 ] unknown)
        , refused "a binding is refused, not read as the text it points at"
            (handBuilt { twoPosts | text = Encode.object [ ( "@path", Encode.string "/text" ) ] } [ 1, 2 ] [])
        , refused "a template is refused, not read as the posts it would make"
            (handBuilt { twoPosts | children = Encode.object [ ( "path", Encode.string "/posts" ), ( "componentId", Encode.string "p0" ) ] } [ 1, 2 ] [])
        ]
