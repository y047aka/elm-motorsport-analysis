module TimelineFeedTest exposing (suite)

import A2ui exposing (Message(..))
import A2ui.Decode
import Array
import Dict
import Expect
import Internal.Jsonl as Jsonl
import Json.Encode as Encode
import Motorsport.Lap.Performance as Performance exposing (PerformanceLevel(..))
import Motorsport.MiniSector as MiniSector
import TestDriver exposing (named)
import Test exposing (Test, describe, test)
import TestHelpers.ServedFeed.Cota6h
import TestHelpers.ServedFeed.LeMans24h
import TimelineFeed
import TimelineFeed.Catalog as Catalog exposing (Node(..), Segments(..))


suite : Test
suite =
    describe "TimelineFeed"
        [ backend
        , served
        , handBuiltTests
        ]



-- THE BACKEND'S FILE


{-| Lines `Round.TimelineFeed` wrote for 2025's COTA, with the feed's `children` cut to the four posts kept: race control's safety car and when it was lifted, a battle, a fastest lap, and a lone stop that changed driver.
-}
cotaLines : String
cotaLines =
    [ """{ "version": "1.0", "createSurface": { "surfaceId": "timeline", "catalogId": "urn:elm-motorsport-analysis:a2ui:catalog:timeline:1" } }"""
    , """{ "version": "1.0", "updateComponents": { "surfaceId": "timeline", "components": [{ "id": "root", "component": "Feed", "empty": "Nothing has happened yet", "end": "You have reached the start of the race", "children": ["p1", "p2", "p3", "p40"] }] } }"""
    , """{ "version": "1.0", "updateComponents": { "surfaceId": "timeline", "components": [{ "id": "p1", "component": "Post", "elapsed": 199104, "headline": "p1.headline", "body": "p1.body" }, { "id": "p1.headline", "component": "Text", "text": "Safety Car" }, { "id": "p1.body", "component": "Neutralisation", "since": 199104, "until": 3620613 }] } }"""
    , """{ "version": "1.0", "updateComponents": { "surfaceId": "timeline", "components": [{ "id": "p2", "component": "Post", "elapsed": 226693, "headline": "p2.headline", "body": "p2.body" }, { "id": "p2.headline", "component": "Text", "text": "Battle" }, { "id": "p2.body", "component": "Battle", "chases": [{ "carNumber": "77", "driver": "Bernardo SOUSA", "ahead": "88", "aheadDriver": "Stefano GATTUSO", "msPerLap": 1041, "crossedAt": 226693 }] }] } }"""
    , """{ "version": "1.0", "updateComponents": { "surfaceId": "timeline", "components": [{ "id": "p3", "component": "CarPost", "elapsed": 387414, "headline": "p3.headline", "carNumber": "83", "body": "p3.body" }, { "id": "p3.headline", "component": "Text", "text": "Class Fastest Lap" }, { "id": "p3.body", "component": "FastestLap", "driver": "Philip HANSON", "time": 188310, "lap": 2, "grain": "sectors", "cells": [{ "name": "S1", "time": 40152, "rating": "fastest" }, { "name": "S2", "time": 72811, "rating": "fastest" }, { "name": "S3", "time": 75347, "rating": "standard" }] }] } }"""
    , """{ "version": "1.0", "updateComponents": { "surfaceId": "timeline", "components": [{ "id": "p40", "component": "Post", "elapsed": 796461, "headline": "p40.headline", "body": "p40.body" }, { "id": "p40.headline", "component": "Text", "text": "Pit Stop" }, { "id": "p40.body", "component": "PitWindow", "stops": [{ "carNumber": "87", "enteredAt": 796461, "lap": 4, "laneTime": 67461, "handedOver": "Clemens SCHMID", "driver": "Petru UMBRARESCU" }] }] } }"""
    ]
        |> String.join "\n"


backend : Test
backend =
    test "the backend's lines read as the posts they say" <|
        \_ ->
            Jsonl.decode A2ui.Decode.decoder cotaLines
                |> Result.andThen TimelineFeed.fromMessages
                |> Result.map (.posts >> Array.toList >> List.map (\p -> ( ( p.key, p.elapsed ), ( p.headline, p.car ), p.body )))
                |> Expect.equal
                    (Ok
                        [ ( ( "p1", 199104 ), ( "Safety Car", Nothing ), Just (Neutralisation { since = 199104, until = Just 3620613 }) )
                        , ( ( "p2", 226693 ), ( "Battle", Nothing ), Just (Battle [ { carNumber = "77", driver = named "Bernardo SOUSA", ahead = "88", aheadDriver = named "Stefano GATTUSO", msPerLap = 1041, crossedAt = 226693 } ]) )
                        , ( ( "p3", 387414 )
                          , ( "Class Fastest Lap", Just "83" )
                          , Just
                                (FastestLap
                                    { driver = named "Philip HANSON"
                                    , time = 188310
                                    , lap = 2
                                    , beat = Nothing
                                    , segments =
                                        BySectors
                                            { s1 = Just { time = 40152, performance = Fastest }
                                            , s2 = Just { time = 72811, performance = Fastest }
                                            , s3 = Just { time = 75347, performance = Standard }
                                            }
                                    }
                                )
                          )
                        , ( ( "p40", 796461 )
                          , ( "Pit Stop", Nothing )
                          , Just (PitWindow [ { carNumber = "87", enteredAt = 796461, lap = 4, laneTime = 67461, seat = { driver = named "Petru UMBRARESCU", handedOver = Just (named "Clemens SCHMID") } } ])
                          )
                        ]
                    )



-- THE BACKEND'S OWN FILES, AS THE APP READS THEM


{-| How many of each thing a round's timeline holds, each one a property the backend
writes by name and this side reads by the same name.

A property renamed on one side and not the other moves a number here. The required
properties -- `carNumber`, `enteredAt`, `lap`, `laneTime`, `driver`, `text`, `grain` -- fail the read
outright; the optional ones -- `handedOver`, `until`, `time`, `rating` -- arrive as
nothing, so the read alone would notice nothing.
-}
type alias Shapes =
    { posts : Int
    , carPosts : Int
    , headlinesAlone : Int
    , laps : Int
    , leadsTaken : Int
    , neutralisations : Int
    , neutralisationsLifted : Int
    , windows : Int
    , windowStops : Int
    , windowStopsHandedOver : Int
    , finishes : Int
    , finishers : Int
    , battles : Int
    , chases : Int
    , fastestLaps : Int
    , fastestLapsBeat : Int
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

        stopsOf p =
            case p.body of
                Just (PitWindow stops) ->
                    stops

                _ ->
                    []

        finishersOf p =
            case p.body of
                Just (Finish finishers) ->
                    finishers

                _ ->
                    []

        chasesOf p =
            case p.body of
                Just (Battle chases) ->
                    chases

                _ ->
                    []

        ratedCellsOf p =
            case p.body of
                Just (FastestLap { segments }) ->
                    case segments of
                        BySectors { s1, s2, s3 } ->
                            List.length (List.filter ((/=) Nothing) [ s1, s2, s3 ])

                        ByMiniSectors mini ->
                            mini |> MiniSector.values |> List.filter ((/=) Nothing) |> List.length

                _ ->
                    0
    in
    { posts = each (\_ -> 1)
    , carPosts = each (\p -> oneOr p.car)
    , headlinesAlone = each (\p -> 1 - oneOr p.body)
    , laps =
        each
            (\p ->
                case p.body of
                    Just (Lap _) ->
                        1

                    _ ->
                        0
            )
    , leadsTaken =
        each
            (\p ->
                case p.body of
                    Just (LeadTaken _) ->
                        1

                    _ ->
                        0
            )
    , neutralisations =
        each
            (\p ->
                case p.body of
                    Just (Neutralisation _) ->
                        1

                    _ ->
                        0
            )
    , neutralisationsLifted =
        each
            (\p ->
                case p.body of
                    Just (Neutralisation { until }) ->
                        oneOr until

                    _ ->
                        0
            )
    , windows =
        each
            (\p ->
                case p.body of
                    Just (PitWindow _) ->
                        1

                    _ ->
                        0
            )
    , windowStops = each (\p -> List.length (stopsOf p))
    , windowStopsHandedOver = each (\p -> List.length (List.filter (\s -> s.seat.handedOver /= Nothing) (stopsOf p)))
    , finishes =
        each
            (\p ->
                case p.body of
                    Just (Finish _) ->
                        1

                    _ ->
                        0
            )
    , finishers = each (\p -> List.length (finishersOf p))
    , battles = each (\p -> List.length (List.take 1 (chasesOf p)))
    , chases = each (\p -> List.length (chasesOf p))
    , fastestLaps =
        each
            (\p ->
                case p.body of
                    Just (FastestLap _) ->
                        1

                    _ ->
                        0
            )
    , fastestLapsBeat =
        each
            (\p ->
                case p.body of
                    Just (FastestLap { beat }) ->
                        oneOr beat

                    _ ->
                        0
            )
    , fastestLapsMiniSectors =
        each
            (\p ->
                case p.body of
                    Just (FastestLap { segments }) ->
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
    { posts = 970
    , carPosts = 53
    , headlinesAlone = 13
    , laps = 13
    , leadsTaken = 10
    , neutralisations = 12
    , neutralisationsLifted = 12
    , windows = 830
    , windowStops = 1896
    , windowStopsHandedOver = 611
    , finishes = 1
    , finishers = 49
    , battles = 61
    , chases = 68
    , fastestLaps = 30
    , fastestLapsBeat = 27
    , fastestLapsMiniSectors = 30
    , ratedCells = 448
    }


cota : Shapes
cota =
    { posts = 225
    , carPosts = 131
    , headlinesAlone = 8
    , laps = 7
    , leadsTaken = 4
    , neutralisations = 9
    , neutralisationsLifted = 9
    , windows = 69
    , windowStops = 179
    , windowStopsHandedOver = 67
    , finishes = 1
    , finishers = 29
    , battles = 7
    , chases = 9
    , fastestLaps = 120
    , fastestLapsBeat = 118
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
                , ( "headline", Encode.string (id ++ ".headline") )
                , ( "body", Encode.string (id ++ ".body") )
                ]
            , component (id ++ ".headline") "Text" [ ( "text", Encode.string "Safety Car" ) ]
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
                    |> Expect.equal (Ok [ ( "p0", Just (Text "post 0") ), ( "p1", Just (Text "post 1") ) ])
        , refused "posts out of the clock's order are refused" (handBuilt twoPosts [ 2, 1 ] [])
        , refused "another catalog's surface is refused" (handBuilt { twoPosts | catalogId = "urn:another" } [ 1, 2 ] [])
        , refused "a component the catalog has none of is refused" (handBuilt twoPosts [ 1, 2 ] unknown)
        , refused "a headline that is not a Text is refused"
            (handBuilt twoPosts
                [ 1, 2 ]
                [ { id = "p0.headline"
                  , component = "Lap"
                  , properties = Dict.fromList [ ( "lap", Encode.int 1 ) ]
                  }
                ]
            )
        , refused "a stop that names no driver is refused"
            (handBuilt twoPosts
                [ 1, 2 ]
                [ { id = "p0.body"
                  , component = "PitWindow"
                  , properties =
                        Dict.fromList
                            [ ( "stops", Encode.list identity [ Encode.object [ ( "carNumber", Encode.string "7" ), ( "enteredAt", Encode.int 1 ), ( "lap", Encode.int 1 ), ( "laneTime", Encode.int 1 ) ] ] ) ]
                  }
                ]
            )
        , refused "a stop whose driver is named by nothing a name can be read from is refused, not drawn as spelled"
            (handBuilt twoPosts
                [ 1, 2 ]
                [ { id = "p0.body"
                  , component = "PitWindow"
                  , properties =
                        Dict.fromList
                            [ ( "stops", Encode.list identity [ Encode.object [ ( "carNumber", Encode.string "7" ), ( "enteredAt", Encode.int 1 ), ( "lap", Encode.int 1 ), ( "laneTime", Encode.int 1 ), ( "driver", Encode.string " " ) ] ] ) ]
                  }
                ]
            )
        , refused "a stop the round did not time is refused"
            (handBuilt twoPosts
                [ 1, 2 ]
                [ { id = "p0.body"
                  , component = "PitWindow"
                  , properties =
                        Dict.fromList
                            [ ( "stops", Encode.list identity [ Encode.object [ ( "carNumber", Encode.string "7" ), ( "enteredAt", Encode.int 1 ), ( "driver", Encode.string "B" ) ] ] ) ]
                  }
                ]
            )
        , refused "a binding is refused, not read as the text it points at"
            (handBuilt { twoPosts | text = Encode.object [ ( "@path", Encode.string "/text" ) ] } [ 1, 2 ] [])
        , refused "a template is refused, not read as the posts it would make"
            (handBuilt { twoPosts | children = Encode.object [ ( "path", Encode.string "/posts" ), ( "componentId", Encode.string "p0" ) ] } [ 1, 2 ] [])
        ]
