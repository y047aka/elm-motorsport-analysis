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
import Test exposing (Test, describe, test)
import TimelineFeed
import TimelineFeed.Catalog as Catalog exposing (Node(..), Segments(..))


suite : Test
suite =
    describe "TimelineFeed"
        [ backend
        , spellings
        , handBuiltTests
        ]



-- THE BACKEND'S FILE


{-| Lines `Round.TimelineFeed` wrote for 2025's COTA, with the feed's `children` cut to the three posts kept: race control's safety car, a fastest lap, and a driver change.
-}
cotaLines : String
cotaLines =
    [ """{ "version": "1.0", "createSurface": { "surfaceId": "timeline", "catalogId": "urn:elm-motorsport-analysis:a2ui:catalog:timeline:1" } }"""
    , """{ "version": "1.0", "updateComponents": { "surfaceId": "timeline", "components": [{ "id": "root", "component": "Feed", "head": "Race Timeline", "empty": "Nothing has happened yet", "end": "You have reached the start of the race", "children": ["p1", "p2", "p39"] }] } }"""
    , """{ "version": "1.0", "updateComponents": { "surfaceId": "timeline", "components": [{ "id": "p1", "component": "Post", "key": "1", "elapsed": 199104, "author": "Race Control", "stamp": "3:19", "avatar": "p1.avatar", "headline": "p1.headline", "body": "p1.body" }, { "id": "p1.avatar", "component": "RaceControlAvatar", "flag": "safetyCar" }, { "id": "p1.headline", "component": "Text", "text": "Field" }, { "id": "p1.body", "component": "Text", "text": "Safety Car" }] } }"""
    , """{ "version": "1.0", "updateComponents": { "surfaceId": "timeline", "components": [{ "id": "p2", "component": "Post", "key": "2", "elapsed": 387414, "author": "AF Corse", "stamp": "6:27 · Lap 2", "avatar": "p2.avatar", "headline": "p2.headline", "body": "p2.body" }, { "id": "p2.avatar", "component": "CarAvatar", "carNumber": "83" }, { "id": "p2.headline", "component": "Row", "children": ["p2.headline.0", "p2.headline.1"] }, { "id": "p2.headline.0", "component": "Text", "text": "#83" }, { "id": "p2.headline.1", "component": "ClassMark", "carNumber": "83" }, { "id": "p2.body", "component": "Column", "children": ["p2.body.0", "p2.body.1"] }, { "id": "p2.body.0", "component": "Line", "children": ["p2.body.0.0", "p2.body.0.1", "p2.body.0.2", "p2.body.0.3"] }, { "id": "p2.body.0.0", "component": "Text", "text": "Class Fastest Lap · " }, { "id": "p2.body.0.1", "component": "DriverName", "name": "Philip HANSON" }, { "id": "p2.body.0.2", "component": "Text", "text": " · " }, { "id": "p2.body.0.3", "component": "LapTime", "time": 188310, "rating": "fastest" }, { "id": "p2.body.1", "component": "SegmentStrip", "sectors": [{ "name": "S1", "time": 40152, "rating": "fastest" }, { "name": "S2", "time": 72811, "rating": "fastest" }, { "name": "S3", "time": 75347, "rating": "standard" }] }] } }"""
    , """{ "version": "1.0", "updateComponents": { "surfaceId": "timeline", "components": [{ "id": "p39", "component": "Post", "key": "39", "elapsed": 796461, "author": "Akkodis ASP Team", "stamp": "13:16 · Lap 4", "avatar": "p39.avatar", "headline": "p39.headline", "body": "p39.body" }, { "id": "p39.avatar", "component": "CarAvatar", "carNumber": "87" }, { "id": "p39.headline", "component": "Row", "children": ["p39.headline.0", "p39.headline.1"] }, { "id": "p39.headline.0", "component": "Text", "text": "#87" }, { "id": "p39.headline.1", "component": "ClassMark", "carNumber": "87" }, { "id": "p39.body", "component": "Handover", "handedOver": "Clemens SCHMID", "tookOver": "Petru UMBRARESCU" }] } }"""
    ]
        |> String.join "\n"


backend : Test
backend =
    test "the backend's lines read as the posts they say" <|
        \_ ->
            Jsonl.decode A2ui.Decode.decoder cotaLines
                |> Result.andThen TimelineFeed.fromMessages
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
    test "every flag the catalog spells, Flag.fromString reads back" <|
        \_ ->
            [ FullCourseYellow, SafetyCar, RedFlag, GreenFlag ]
                |> List.map (Catalog.flagName >> Flag.fromString)
                |> Expect.equal (List.map Just [ FullCourseYellow, SafetyCar, RedFlag, GreenFlag ])



-- A SURFACE BUILT BY HAND


{-| A surface of one `Text`-bodied post per `( key, elapsed )`, every property a literal, with `extra` added to its components and the feed's `children` and the first body's `text` as given.
-}
handBuilt : { catalogId : String, children : Encode.Value, text : Encode.Value } -> List ( String, Int ) -> List A2ui.Component -> Result String Catalog.Feed
handBuilt given posts extra =
    let
        component id name properties =
            { id = id, component = name, properties = Dict.fromList properties }

        postComponents i ( key, elapsed ) =
            let
                id =
                    "p" ++ String.fromInt i
            in
            [ component id
                "Post"
                [ ( "key", Encode.string key )
                , ( "elapsed", Encode.int elapsed )
                , ( "avatar", Encode.string (id ++ ".avatar") )
                , ( "headline", Encode.string (id ++ ".headline") )
                , ( "author", Encode.string "Race Control" )
                , ( "body", Encode.string (id ++ ".body") )
                , ( "stamp", Encode.string "" )
                ]
            , component (id ++ ".avatar") "RaceControlAvatar" []
            , component (id ++ ".headline") "Text" [ ( "text", Encode.string "Field" ) ]
            , component (id ++ ".body")
                "Text"
                [ ( "text"
                  , if i == 0 then
                        given.text

                    else
                        Encode.string ("post " ++ key)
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
                [ ( "head", Encode.string "h" ), ( "empty", Encode.string "e" ), ( "end", Encode.string "n" ), ( "children", given.children ) ]
                :: List.concat (List.indexedMap postComponents posts)
                ++ extra
        }
    ]
        |> A2ui.surface "timeline"
        |> Result.andThen Catalog.fromSurface


ids : List String -> Encode.Value
ids =
    Encode.list Encode.string


twoPosts : { catalogId : String, children : Encode.Value, text : Encode.Value }
twoPosts =
    { catalogId = Catalog.catalogId, children = ids [ "p0", "p1" ], text = Encode.string "post 0" }


handBuiltTests : Test
handBuiltTests =
    let
        ring =
            [ { id = "p0.body", component = "Row", properties = Dict.singleton "children" (ids [ "p0.body" ]) } ]

        unknown =
            [ { id = "p0.body", component = "Marquee", properties = Dict.empty } ]

        refused name result =
            test name <|
                \_ -> result |> Result.toMaybe |> Expect.equal Nothing
    in
    describe "a surface built by hand"
        [ test "reads as the posts it lists, in order" <|
            \_ ->
                handBuilt twoPosts [ ( "0", 1 ), ( "1", 2 ) ] []
                    |> Result.map (.posts >> Array.toList >> List.map (\p -> ( p.key, p.body )))
                    |> Expect.equal (Ok [ ( "0", Text "post 0" ), ( "1", Text "post 1" ) ])
        , refused "posts out of the clock's order are refused" (handBuilt twoPosts [ ( "0", 2 ), ( "1", 1 ) ] [])
        , refused "another catalog's surface is refused" (handBuilt { twoPosts | catalogId = "urn:another" } [ ( "0", 1 ), ( "1", 2 ) ] [])
        , refused "a component the catalog has none of is refused" (handBuilt twoPosts [ ( "0", 1 ), ( "1", 2 ) ] unknown)
        , refused "components that name each other in a ring are refused, not followed for ever" (handBuilt twoPosts [ ( "0", 1 ), ( "1", 2 ) ] ring)
        , refused "a binding is refused, not read as the text it points at"
            (handBuilt { twoPosts | text = Encode.object [ ( "@path", Encode.string "/text" ) ] } [ ( "0", 1 ), ( "1", 2 ) ] [])
        , refused "a template is refused, not read as the posts it would make"
            (handBuilt { twoPosts | children = Encode.object [ ( "path", Encode.string "/posts" ), ( "componentId", Encode.string "p0" ) ] } [ ( "0", 1 ), ( "1", 2 ) ] [])
        ]
