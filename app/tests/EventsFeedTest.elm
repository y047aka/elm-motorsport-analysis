module EventsFeedTest exposing (suite)

import A2ui exposing (Message(..), Value(..))
import Array
import Dict
import EventsFeed
import EventsFeed.Catalog as Catalog exposing (Node(..), Segments(..))
import Expect
import Fuzz exposing (Fuzzer)
import Json.Decode as Decode
import Json.Encode as Encode
import Motorsport.Flag as Flag exposing (Flag(..))
import Motorsport.Lap.Performance as Performance exposing (PerformanceLevel(..))
import Test exposing (Test, describe, fuzz, test)


suite : Test
suite =
    describe "EventsFeed"
        [ wire
        , backend
        , spellings
        , producers
        ]



-- THE WIRE


{-| A feed as the agent's messages print it, parsed back and read by the catalog: the round a remote agent's messages take.
-}
printedAndRead : Catalog.Feed -> Result String Catalog.Feed
printedAndRead f =
    [ CreateSurface { surfaceId = "events", catalogId = Catalog.catalogId, components = Catalog.components f, dataModel = Nothing } ]
        |> Encode.list A2ui.encode
        |> Encode.encode 0
        |> Decode.decodeString (Decode.list A2ui.decoder)
        |> Result.mapError Decode.errorToString
        |> Result.andThen (A2ui.surface "events")
        |> Result.andThen Catalog.fromSurface


{-| `Array`'s `==` compares how the array was built as well as what it holds, so the posts are compared as a list.
-}
comparable : Catalog.Feed -> ( ( String, String, String ), List Catalog.Post )
comparable f =
    ( ( f.head, f.empty, f.end ), Array.toList f.posts )


wire : Test
wire =
    describe "the catalog's components"
        [ fuzz feedFuzzer "read back as the feed they were written from" <|
            \f ->
                printedAndRead f
                    |> Result.map comparable
                    |> Expect.equal (Ok (comparable f))
        ]


ms : Fuzzer Int
ms =
    Fuzz.intRange 0 100000000


levelFuzzer : Fuzzer PerformanceLevel
levelFuzzer =
    Fuzz.oneOfValues [ Fastest, PersonalBest, Standard ]


ratingFuzzer : Fuzzer Catalog.Rating
ratingFuzzer =
    Fuzz.maybe (Fuzz.map2 Performance.RatedTime ms levelFuzzer)


segmentsFuzzer : Fuzzer Segments
segmentsFuzzer =
    Fuzz.oneOf
        [ Fuzz.map3 (\s1 s2 s3 -> BySectors { s1 = s1, s2 = s2, s3 = s3 }) ratingFuzzer ratingFuzzer ratingFuzzer
        , Fuzz.map ByMiniSectors (Fuzz.listOfLengthBetween 0 4 (Fuzz.map2 (\name value -> { name = name, value = value }) Fuzz.string ratingFuzzer))
        ]


nodeFuzzer : Int -> Fuzzer Node
nodeFuzzer depth =
    let
        leaves =
            [ Fuzz.map Text Fuzz.string
            , Fuzz.map CarAvatar Fuzz.string
            , Fuzz.map RaceControlAvatar (Fuzz.maybe (Fuzz.oneOfValues [ FullCourseYellow, SafetyCar, RedFlag, GreenFlag ]))
            , Fuzz.map ClassMark Fuzz.string
            , Fuzz.map2 (\time rating -> LapTime { time = time, rating = rating }) ms levelFuzzer
            , Fuzz.map SegmentStrip segmentsFuzzer
            , Fuzz.map DriverName Fuzz.string
            , Fuzz.map2 (\handedOver tookOver -> Handover { handedOver = handedOver, tookOver = tookOver }) Fuzz.string Fuzz.string
            ]
    in
    if depth <= 0 then
        Fuzz.oneOf leaves

    else
        let
            children =
                Fuzz.listOfLengthBetween 0 3 (nodeFuzzer (depth - 1))
        in
        Fuzz.oneOf (leaves ++ [ Fuzz.map Row children, Fuzz.map Column children, Fuzz.map Line children ])


postFuzzer : Fuzzer Catalog.Post
postFuzzer =
    Fuzz.map7 Catalog.Post Fuzz.string ms (nodeFuzzer 1) (nodeFuzzer 2) Fuzz.string (nodeFuzzer 3) Fuzz.string


feedFuzzer : Fuzzer Catalog.Feed
feedFuzzer =
    Fuzz.map4 (\head empty end posts -> { head = head, empty = empty, end = end, posts = Array.fromList (List.sortBy .elapsed posts) })
        Fuzz.string
        Fuzz.string
        Fuzz.string
        (Fuzz.listOfLengthBetween 0 4 postFuzzer)



-- THE BACKEND'S FILE


{-| Lines `Round.EventsFeed` wrote for 2025's COTA, with the feed's `children` cut to the three posts kept: race control's safety car, a fastest lap, and a driver change.
-}
cotaLines : String
cotaLines =
    [ """{ "version": "1.0", "createSurface": { "surfaceId": "events", "catalogId": "urn:elm-motorsport-analysis:a2ui:catalog:events-feed:3" } }"""
    , """{ "version": "1.0", "updateComponents": { "surfaceId": "events", "components": [{ "id": "root", "component": "Feed", "head": "Race Timeline", "empty": "Nothing has happened yet", "end": "You have reached the start of the race", "children": ["p1", "p2", "p39"] }] } }"""
    , """{ "version": "1.0", "updateComponents": { "surfaceId": "events", "components": [{ "id": "p1", "component": "Post", "key": "1", "elapsed": 199104, "author": "Race Control", "stamp": "3:19", "avatar": "p1.avatar", "headline": "p1.headline", "body": "p1.body" }, { "id": "p1.avatar", "component": "RaceControlAvatar", "flag": "safetyCar" }, { "id": "p1.headline", "component": "Text", "text": "Field" }, { "id": "p1.body", "component": "Text", "text": "Safety Car" }] } }"""
    , """{ "version": "1.0", "updateComponents": { "surfaceId": "events", "components": [{ "id": "p2", "component": "Post", "key": "2", "elapsed": 387414, "author": "AF Corse", "stamp": "6:27 · Lap 2", "avatar": "p2.avatar", "headline": "p2.headline", "body": "p2.body" }, { "id": "p2.avatar", "component": "CarAvatar", "carNumber": "83" }, { "id": "p2.headline", "component": "Row", "children": ["p2.headline.0", "p2.headline.1"] }, { "id": "p2.headline.0", "component": "Text", "text": "#83" }, { "id": "p2.headline.1", "component": "ClassMark", "carNumber": "83" }, { "id": "p2.body", "component": "Column", "children": ["p2.body.0", "p2.body.1"] }, { "id": "p2.body.0", "component": "Line", "children": ["p2.body.0.0", "p2.body.0.1", "p2.body.0.2", "p2.body.0.3"] }, { "id": "p2.body.0.0", "component": "Text", "text": "Class Fastest Lap · " }, { "id": "p2.body.0.1", "component": "DriverName", "name": "Philip HANSON" }, { "id": "p2.body.0.2", "component": "Text", "text": " · " }, { "id": "p2.body.0.3", "component": "LapTime", "time": 188310, "rating": "fastest" }, { "id": "p2.body.1", "component": "SegmentStrip", "sectors": [{ "name": "S1", "time": 40152, "rating": "fastest" }, { "name": "S2", "time": 72811, "rating": "fastest" }, { "name": "S3", "time": 75347, "rating": "standard" }] }] } }"""
    , """{ "version": "1.0", "updateComponents": { "surfaceId": "events", "components": [{ "id": "p39", "component": "Post", "key": "39", "elapsed": 796461, "author": "Akkodis ASP Team", "stamp": "13:16 · Lap 4", "avatar": "p39.avatar", "headline": "p39.headline", "body": "p39.body" }, { "id": "p39.avatar", "component": "CarAvatar", "carNumber": "87" }, { "id": "p39.headline", "component": "Row", "children": ["p39.headline.0", "p39.headline.1"] }, { "id": "p39.headline.0", "component": "Text", "text": "#87" }, { "id": "p39.headline.1", "component": "ClassMark", "carNumber": "87" }, { "id": "p39.body", "component": "Handover", "handedOver": "Clemens SCHMID", "tookOver": "Petru UMBRARESCU" }] } }"""
    ]
        |> String.join "\n"


backend : Test
backend =
    test "the backend's lines read as the posts they say" <|
        \_ ->
            EventsFeed.fromJsonl cotaLines
                |> Result.map (.posts >> Array.toList >> List.map (\p -> ( ( p.key, p.elapsed, p.stamp ), ( p.author, p.avatar, p.headline ), p.body )))
                |> Expect.equal
                    (Ok
                        [ ( ( "1", 199104, "3:19" ), ( "Race Control", RaceControlAvatar (Just SafetyCar), Text "Field" ), Text "Safety Car" )
                        , ( ( "2", 387414, "6:27 · Lap 2" )
                          , ( "AF Corse", CarAvatar "83", Row [ Text "#83", ClassMark "83" ] )
                          , Column
                                [ Line [ Text "Class Fastest Lap · ", DriverName "Philip HANSON", Text " · ", LapTime { time = 188310, rating = Fastest } ]
                                , SegmentStrip
                                    (BySectors
                                        { s1 = Just { time = 40152, performance = Fastest }
                                        , s2 = Just { time = 72811, performance = Fastest }
                                        , s3 = Just { time = 75347, performance = Standard }
                                        }
                                    )
                                ]
                          )
                        , ( ( "39", 796461, "13:16 · Lap 4" )
                          , ( "Akkodis ASP Team", CarAvatar "87", Row [ Text "#87", ClassMark "87" ] )
                          , Handover { handedOver = "Clemens SCHMID", tookOver = "Petru UMBRARESCU" }
                          )
                        ]
                    )


spellings : Test
spellings =
    test "every flag the catalog spells, the timeline file's reading takes back" <|
        \_ ->
            [ FullCourseYellow, SafetyCar, RedFlag, GreenFlag ]
                |> List.map (Catalog.flagName >> Flag.fromString)
                |> Expect.equal (List.map Just [ FullCourseYellow, SafetyCar, RedFlag, GreenFlag ])



-- ANOTHER PRODUCER'S SURFACE


{-| A surface as another producer could say it: one post template over the data model, every property bound, and `extra` added to its components.
-}
templated : String -> List ( String, Int ) -> List A2ui.Component -> Result String Catalog.Feed
templated catalogId items extra =
    let
        component id name properties =
            { id = id, component = name, properties = Dict.fromList properties }

        bound path =
            JObject (Dict.singleton "@path" (JString path))

        item ( key, elapsed ) =
            JObject (Dict.fromList [ ( "key", JString key ), ( "elapsed", JNumber (toFloat elapsed) ), ( "text", JString ("post " ++ key) ) ])
    in
    [ CreateSurface
        { surfaceId = "events"
        , catalogId = catalogId
        , components =
            [ component "root"
                "Feed"
                [ ( "head", JString "h" )
                , ( "empty", JString "e" )
                , ( "end", JString "n" )
                , ( "children", JObject (Dict.fromList [ ( "path", JString "/posts" ), ( "componentId", JString "post" ) ]) )
                ]
            , component "post"
                "Post"
                [ ( "key", bound "key" )
                , ( "elapsed", bound "elapsed" )
                , ( "avatar", JString "avatar" )
                , ( "headline", JString "headline" )
                , ( "author", JString "RC" )
                , ( "body", JString "body" )
                , ( "stamp", JString "" )
                ]
            , component "avatar" "RaceControlAvatar" []
            , component "headline" "Row" [ ( "children", JArray (Array.fromList [ JString "label" ]) ) ]
            , component "label" "Text" [ ( "text", bound "text" ) ]
            , component "body" "Text" [ ( "text", bound "text" ) ]
            ]
                ++ extra
        , dataModel = Just (JObject (Dict.singleton "posts" (JArray (Array.fromList (List.map item items)))))
        }
    ]
        |> A2ui.surface "events"
        |> Result.andThen Catalog.fromSurface


producers : Test
producers =
    let
        ring =
            [ { id = "body", component = "Row", properties = Dict.singleton "children" (JArray (Array.fromList [ JString "body" ])) } ]

        unknown =
            [ { id = "body", component = "Marquee", properties = Dict.empty } ]
    in
    describe "a surface another producer says"
        [ test "a template's bindings read each post's own item, down to the components it nests" <|
            \_ ->
                templated Catalog.catalogId [ ( "0", 1 ), ( "1", 2 ) ] []
                    |> Result.map (.posts >> Array.toList >> List.map (\p -> ( p.key, p.headline, p.body )))
                    |> Expect.equal
                        (Ok
                            [ ( "0", Row [ Text "post 0" ], Text "post 0" )
                            , ( "1", Row [ Text "post 1" ], Text "post 1" )
                            ]
                        )
        , test "posts out of the clock's order are refused" <|
            \_ ->
                templated Catalog.catalogId [ ( "0", 2 ), ( "1", 1 ) ] []
                    |> Result.toMaybe
                    |> Expect.equal Nothing
        , test "another catalog's surface is refused" <|
            \_ ->
                templated "urn:another" [ ( "0", 1 ) ] []
                    |> Result.toMaybe
                    |> Expect.equal Nothing
        , test "a component the catalog has none of is refused" <|
            \_ ->
                templated Catalog.catalogId [ ( "0", 1 ) ] unknown
                    |> Result.toMaybe
                    |> Expect.equal Nothing
        , test "components that name each other in a ring are refused, not followed for ever" <|
            \_ ->
                templated Catalog.catalogId [ ( "0", 1 ) ] ring
                    |> Result.toMaybe
                    |> Expect.equal Nothing
        ]
