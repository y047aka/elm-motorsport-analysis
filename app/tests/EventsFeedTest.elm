module EventsFeedTest exposing (suite)

import A2ui exposing (Message(..), Value(..))
import Array
import Dict
import EventsFeed
import EventsFeed.Agent as Agent
import EventsFeed.Catalog as Catalog exposing (Node(..), Segments(..))
import Expect
import Fuzz exposing (Fuzzer)
import Json.Decode as Decode
import Json.Encode as Encode
import Motorsport.Class as Class
import Motorsport.Driver as Driver exposing (Driver)
import Motorsport.Flag as Flag exposing (Flag(..))
import Motorsport.Instant as Instant
import Motorsport.Lap as Lap exposing (Lap)
import Motorsport.Lap.Performance as Performance exposing (PerformanceLevel(..))
import Motorsport.Manufacturer as Manufacturer
import Motorsport.Race.Car exposing (Car)
import Motorsport.Race.Timeline as Timeline exposing (Timeline)
import Motorsport.Race.TimelineEvent as TimelineEvent
import Motorsport.Sector as Sector
import PersonName.Parse exposing (fromUppercasedSurname)
import Test exposing (Test, describe, fuzz, test)


{-| Lines of the kept COTA timeline, so the surface is said over what the round itself serves.
-}
cota : Timeline
cota =
    [ """{ "elapsed": "0.000", "event": "raceStart" }"""
    , """{ "elapsed": "3:19.104", "event": "safetyCar" }"""
    , """{ "elapsed": "6:27.414", "event": "fastestLap", "carNumber": "83", "lap": 2, "driver": "Philip HANSON", "performance": { "lap": { "time": "3:08.310", "fastest": "3:08.310", "personalBest": "3:08.310" }, "sectors": { "s1": { "time": "40.152", "fastest": "40.152", "personalBest": "40.152" }, "s2": { "time": "1:12.811", "fastest": "1:12.811", "personalBest": "1:12.811" }, "s3": { "time": "1:15.347", "fastest": "1:09.182", "personalBest": "1:13.095" } } } }"""
    , """{ "elapsed": "1:00:20.613", "event": "redFlag" }"""
    ]
        |> String.join "\n"
        |> TimelineEvent.fromJsonl
        |> Result.withDefault []
        |> Timeline.fromList


suite : Test
suite =
    describe "EventsFeed"
        [ wire
        , surface
        , withTheCar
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
        , test "the surface the column draws is the feed the agent built" <|
            \_ ->
                EventsFeed.surfaceOf [ car7 ] car7Timeline
                    |> Result.map comparable
                    |> Expect.equal (Ok (comparable (Agent.feed [ car7 ] car7Timeline)))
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



-- THE AGENT'S SURFACE


surface : Test
surface =
    let
        feed =
            EventsFeed.surfaceOf [] cota
    in
    describe "the agent's surface, read back by the catalog"
        [ test "one post per event, keyed by its place in the timeline" <|
            \_ ->
                feed
                    |> Result.map (.posts >> Array.toList >> List.map .key)
                    |> Expect.equal (Ok [ "0", "1", "2", "3" ])
        , test "race control wears the flag it shows" <|
            \_ ->
                feed
                    |> Result.map (.posts >> Array.toList >> List.map .avatar)
                    |> Expect.equal
                        (Ok
                            [ RaceControlAvatar Nothing
                            , RaceControlAvatar (Just SafetyCar)
                            , RaceControlAvatar Nothing
                            , RaceControlAvatar (Just RedFlag)
                            ]
                        )
        , test "a car the field has no row for is posted by race control" <|
            \_ ->
                feed
                    |> Result.map (.posts >> Array.get 2 >> Maybe.map (\p -> ( p.author, p.headline )))
                    |> Expect.equal (Ok (Just ( "Race Control", Text "Field" )))
        , test "the fastest lap is the driver, the time, and the segments as they were rated when it was set" <|
            \_ ->
                feed
                    |> Result.map (.posts >> Array.get 2 >> Maybe.map .body)
                    |> Expect.equal
                        (Ok
                            (Just
                                (Column
                                    [ Line [ Text "Class Fastest Lap · P.HANSON", Text " · ", LapTime { time = 188310, rating = Fastest } ]
                                    , SegmentStrip
                                        (BySectors
                                            { s1 = Just { time = 40152, performance = Fastest }
                                            , s2 = Just { time = 72811, performance = Fastest }
                                            , s3 = Just { time = 75347, performance = Standard }
                                            }
                                        )
                                    ]
                                )
                            )
                        )
        , test "the stamp is the moment and the lap" <|
            \_ ->
                feed
                    |> Result.map (.posts >> Array.get 2 >> Maybe.map .stamp)
                    |> Expect.equal (Ok (Just "6:27 · Lap 2"))
        , test "the clock reveals the posts at or before it" <|
            \_ ->
                feed
                    |> Result.map
                        (\f ->
                            List.map (\t -> Catalog.countUpTo (Instant.fromDuration t) f)
                                [ 0, 199103, 199104, 387414, 3620613 ]
                        )
                    |> Expect.equal (Ok [ 1, 1, 2, 3, 4 ])
        ]


driverNamed : String -> Driver
driverNamed name =
    case fromUppercasedSurname name of
        Just person ->
            Driver.fromName person

        Nothing ->
            Debug.todo ("no driver named " ++ name)


lapOf : Int -> Driver -> Int -> Lap
lapOf lapNumber driver elapsed =
    { carNumber = "7"
    , driver = driver
    , lap = lapNumber
    , position = Nothing
    , time = Nothing
    , sectors = Sector.initialize (always { time = Nothing, personalBest = Nothing })
    , best = Nothing
    , elapsed = Instant.fromDuration elapsed
    , crossing = Lap.NoCrossing
    , flag = Lap.Green
    , miniSectors = Nothing
    }


{-| Car 7, handed from one driver to the other between its first lap and its second.
-}
car7 : Car
car7 =
    { metadata =
        { carNumber = "7"
        , drivers = []
        , class = Class.none
        , group = "H"
        , team = "Toyota Racing"
        , manufacturer = Manufacturer.unknown
        , imageUrl = Nothing
        }
    , startPosition = 1
    , laps = [ lapOf 1 (driverNamed "Kamui KOBAYASHI") 60000, lapOf 2 (driverNamed "Mike CONWAY") 120000 ]
    }


{-| Car 7's driver change, and a fastest lap of its whose second sector is the car's own best and not the field's.
-}
car7Timeline : Timeline
car7Timeline =
    [ """{ "elapsed": "1:30.000", "event": "driverChange", "carNumber": "7", "lap": 1 }"""
    , """{ "elapsed": "2:00.000", "event": "fastestLap", "carNumber": "7", "lap": 2, "driver": "Mike CONWAY", "performance": { "lap": { "time": "2:00.000", "fastest": "2:00.000", "personalBest": "2:00.000" }, "sectors": { "s1": { "time": "40.000", "fastest": "40.000", "personalBest": "40.000" }, "s2": { "time": "40.000", "fastest": "39.000", "personalBest": "40.000" }, "s3": { "time": "40.000", "fastest": "39.000", "personalBest": "39.500" } } } }"""
    ]
        |> String.join "\n"
        |> TimelineEvent.fromJsonl
        |> Result.withDefault []
        |> Timeline.fromList


withTheCar : Test
withTheCar =
    let
        feed =
            EventsFeed.surfaceOf [ car7 ] car7Timeline

        first =
            feed |> Result.map (.posts >> Array.get 0)
    in
    describe "a car the field has a row for"
        [ test "is named by its number, and posted by its team" <|
            \_ ->
                first
                    |> Result.map (Maybe.map (\p -> ( p.avatar, p.headline, p.author )))
                    |> Expect.equal (Ok (Just ( CarAvatar "7", Row [ Text "#7", ClassMark "7" ], "Toyota Racing" )))
        , test "a driver change names the two drivers off the car's laps" <|
            \_ ->
                first
                    |> Result.map (Maybe.map .body)
                    |> Expect.equal (Ok (Just (Text "K.KOBAYASHI → M.CONWAY")))
        , test "a segment that is the car's own best and not the field's reads as a personal best" <|
            \_ ->
                feed
                    |> Result.map
                        (.posts
                            >> Array.get 1
                            >> Maybe.map
                                (\p ->
                                    case p.body of
                                        Column [ _, SegmentStrip (BySectors sectors) ] ->
                                            List.map (Maybe.map .performance) (Sector.values sectors)

                                        _ ->
                                            []
                                )
                        )
                    |> Expect.equal (Ok (Just [ Just Fastest, Just PersonalBest, Just Standard ]))
        ]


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
