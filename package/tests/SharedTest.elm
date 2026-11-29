module SharedTest exposing (suite)

{-| Drives `Shared.update` from the outside. A round's states are not exposed,
so how far one has got is read back through `Shared.loadedRound` and `Shared.roundId`
-- all a page can see of it either.
-}

import A2ui
import A2ui.Decode
import Array
import Data.Wec as Wec
import Data.Wec.Calendar as Calendar
import Data.Wec.CarImage as CarImage
import Data.Wec.Laps as WecLaps
import Data.Wec.Manufacturer as Manufacturer
import Dict
import Expect
import Http
import Internal.Jsonl as Jsonl
import Json.Decode as Decode
import Motorsport.Chart.Tracker.Config as Config exposing (MiniSectorShares(..))
import Motorsport.Lap.Announcement exposing (Announcement(..))
import Motorsport.MiniSector as MiniSector
import Motorsport.Replay as Replay
import Motorsport.Wec.Era as Era
import Shared
import Shared.Msg exposing (Msg(..))
import Test exposing (Test, describe, test)
import Time
import TimelineFeed


{-| One season of two rounds: the pair a stale response can be mistaken for.
-}
calendarJson : String
calendarJson =
    """
    { "seasons":
        [ { "season": 2025
          , "rounds":
                [ { "id": "spa_6h", "name": "6 Hours of Spa", "date": "2025-05-10"
                  , "summary": "/static/wec/2025/spa_6h.json"
                  , "laps": "/static/wec/2025/spa_6h_laps.jsonl"
                  , "timeline": "/static/wec/2025/spa_6h_timeline.jsonl"
                  }
                , { "id": "fuji_6h", "name": "6 Hours of Fuji", "date": "2025-09-28"
                  , "summary": "/static/wec/2025/fuji_6h.json"
                  , "laps": "/static/wec/2025/fuji_6h_laps.jsonl"
                  , "timeline": "/static/wec/2025/fuji_6h_timeline.jsonl"
                  }
                ]
          }
        ]
    }
    """


summaryJson : String
summaryJson =
    """
    { "name": "6 Hours of Spa"
    , "season": 2025
    , "date": "2025-05-10"
    , "race": { "duration": "6:00:00.000", "timeLimit": "6:00:00.000", "lapTotal": 2 }
    , "track":
        { "sectors":
            { "s1": { "start": 0.0, "share": 0.3 }
            , "s2": { "start": 0.3, "share": 0.4 }
            , "s3": { "start": 0.7, "share": 0.3 }
            }
        }
    , "startingGrid":
        { "basis": "lap1_s1"
        , "entries":
            [ { "position": 1
              , "car":
                    { "carNumber": "7", "drivers": [ { "name": "KOBAYASHI" } ]
                    , "class": "HYPERCAR", "group": "H"
                    , "team": "Toyota Gazoo Racing", "manufacturer": "Toyota"
                    }
              }
            ]
        }
    , "index":
        { "lapCompletions": [ { "lap": 1, "elapsed": "1:53.000" } ]
        , "bestTimeChanges":
            { "fastestLapTime":
                [ { "elapsed": "1:53.000", "time": "1:53.000", "carNumber": "7", "lap": 1, "driver": "KOBAYASHI" } ]
            , "sectors": { "s1": [], "s2": [], "s3": [] }
            , "miniSectors":
                [ { "name": "SCL2", "changes": [] }, { "name": "Z4", "changes": [] }
                , { "name": "IP1", "changes": [] }, { "name": "Z12", "changes": [] }
                , { "name": "SCLC", "changes": [] }, { "name": "A7-1", "changes": [] }
                , { "name": "IP2", "changes": [] }, { "name": "A8-1", "changes": [] }
                , { "name": "SCLB", "changes": [] }, { "name": "PORIN", "changes": [] }
                , { "name": "POROUT", "changes": [] }, { "name": "PITREF", "changes": [] }
                , { "name": "SCL1", "changes": [] }, { "name": "FORDOUT", "changes": [] }
                , { "name": "FL", "changes": [] }
                ]
            }
        , "flagChanges": [ { "elapsed": "1:00.000", "flag": "safetyCar" } ]
        , "announcements": [ { "carNumber": "7", "lap": 1, "announcement": "retired" } ]
        }
    }
    """


lapsJsonl : String
lapsJsonl =
    """{ "carNumber": "7", "lapNumber": 1, "position": 0, "driverName": "KOBAYASHI", "lap": { "time": "1:53.000", "improvement": 0 }, "sectors": { "s1": { "time": "30.000", "improvement": 0 }, "s2": { "time": "45.000", "improvement": 0 }, "s3": { "time": "38.000", "improvement": 0 } }, "elapsed": "1:53.000", "crossingFinishLineInPit": "", "pitTime": "", "flagAtFl": "GF" }
"""


{-| The timeline column of that one lap, cut to its two posts: the race's start, and car 7 retiring, having crossed the line once and never again, which is a long way short of the six hours the round was scheduled for.
-}
timelineJsonl : String
timelineJsonl =
    """{ "version": "1.0", "createSurface": { "surfaceId": "timeline", "catalogId": "urn:elm-motorsport-analysis:a2ui:catalog:timeline:1" } }
{ "version": "1.0", "updateComponents": { "surfaceId": "timeline", "components": [{ "id": "root", "component": "Feed", "head": "Race Timeline", "empty": "Nothing has happened yet", "end": "You have reached the start of the race", "children": ["p0", "p1"] }] } }
{ "version": "1.0", "updateComponents": { "surfaceId": "timeline", "components": [{ "id": "p0", "component": "Post", "key": "0", "elapsed": 0, "author": "Race Control", "stamp": "0", "avatar": "p0.avatar", "headline": "p0.headline", "body": "p0.body" }, { "id": "p0.avatar", "component": "RaceControlAvatar" }, { "id": "p0.headline", "component": "Text", "text": "Field" }, { "id": "p0.body", "component": "Text", "text": "Race Start" }] } }
{ "version": "1.0", "updateComponents": { "surfaceId": "timeline", "components": [{ "id": "p1", "component": "Post", "key": "1", "elapsed": 113000, "author": "Toyota Gazoo Racing", "stamp": "1:53 · Lap 1", "avatar": "p1.avatar", "headline": "p1.headline", "body": "p1.body" }, { "id": "p1.avatar", "component": "CarAvatar", "carNumber": "7" }, { "id": "p1.headline", "component": "Text", "text": "#7" }, { "id": "p1.body", "component": "Text", "text": "Retired" }] } }
"""


manufacturersJson : String
manufacturersJson =
    """
    { "manufacturers":
        [ { "name": "Toyota"
          , "color": "oklch(0.6 0 0)"
          , "logo": "/assets/manufacturer-logos/toyota.png"
          }
        ]
    }
    """


carImagesJson : String
carImagesJson =
    """
    { "seasons":
        { "2025":
            { "basePath": "/static/images/wec/2025"
            , "cars":
                { "7":
                    { "default": "toyota-7.png"
                    , "rounds": { "le_mans_24h": "toyota-7-le-mans.png" }
                    }
                }
            }
        }
    }
    """


summary : Maybe Wec.Event
summary =
    eventAt "spa_6h"


eventAt : String -> Maybe Wec.Event
eventAt round =
    Era.fromSeason 2025
        |> Maybe.andThen
            (\era ->
                Decode.decodeString
                    (Wec.eventDecoder era manufacturers (photographAt round))
                    summaryJson
                    |> Result.toMaybe
            )


photographAt : String -> String -> Maybe String
photographAt round carNumber =
    CarImage.url carImages { season = 2025, round = round, carNumber = carNumber }


{-| The photograph the round's one car is given, which is the whole of what a
round changes about it.
-}
liveryAt : String -> Maybe String
liveryAt round =
    eventAt round
        |> Maybe.andThen (.startingGrid >> .entries >> List.head)
        |> Maybe.andThen (.car >> .imageUrl)


laps : List WecLaps.RawLap
laps =
    WecLaps.fromJsonl lapsJsonl
        |> Result.withDefault []


timeline : List A2ui.Message
timeline =
    Jsonl.decode A2ui.Decode.decoder timelineJsonl
        |> Result.withDefault []


{-| A fixture that failed to decode leaves the round unchanged rather than
passing an assertion by accident. The fixture test below is what says so.
-}
deliverSummary : { season : Int, id : String } -> Shared.Model -> Shared.Model
deliverSummary key model =
    case summary of
        Just decoded ->
            step (JsonLoaded_Wec key (Ok decoded)) model

        Nothing ->
            model


deliverLaps : { season : Int, id : String } -> Shared.Model -> Shared.Model
deliverLaps key model =
    step (LapsLoaded_Wec key (Ok laps)) model


deliverTimeline : { season : Int, id : String } -> Shared.Model -> Shared.Model
deliverTimeline key model =
    step (TimelineLoaded_Wec key (Ok timeline)) model


{-| Where the round's timeline column has got, which is the whole of what the file is to a page. A round that never loaded reads as `"no round"`.
-}
timelineState : Shared.Model -> String
timelineState model =
    case Maybe.map .timelineSurface (Shared.loadedRound model) of
        Nothing ->
            "no round"

        Just TimelineFeed.Arriving ->
            "arriving"

        Just (TimelineFeed.Read feed) ->
            "read " ++ String.fromInt (Array.length feed.posts)

        Just (TimelineFeed.Unreadable _) ->
            "unreadable"


spa : { season : Int, id : String }
spa =
    { season = 2025, id = "spa_6h" }


fuji : { season : Int, id : String }
fuji =
    { season = 2025, id = "fuji_6h" }


calendar : Calendar.Calendar
calendar =
    Decode.decodeString Calendar.decoder calendarJson
        |> Result.withDefault Calendar.empty


manufacturers : Manufacturer.Manufacturers
manufacturers =
    Decode.decodeString Manufacturer.decoder manufacturersJson
        |> Result.withDefault Dict.empty


carImages : CarImage.CarImages
carImages =
    Decode.decodeString CarImage.decoder carImagesJson
        |> Result.withDefault CarImage.none


fresh : Shared.Model
fresh =
    Shared.init "wec" |> Tuple.first


{-| Reached the way a link from the index page reaches it: the calendar was
already in when the URL arrived.
-}
loadingSpa : Shared.Model
loadingSpa =
    fresh
        |> step (CarImagesLoaded (Ok carImages))
        |> step (CalendarLoaded (Ok calendar))
        |> step (FetchJson_Wec { season = "2025", event = "spa_6h" })


{-| The same round the other way round, which is what a deep link does: the URL
is known before the calendar that says where its files are.
-}
loadingSpaByDeepLink : Shared.Model
loadingSpaByDeepLink =
    fresh
        |> step (FetchJson_Wec { season = "2025", event = "spa_6h" })
        |> step (CalendarLoaded (Ok calendar))
        |> step (CarImagesLoaded (Ok carImages))


step : Msg -> Shared.Model -> Shared.Model
step msg model =
    Shared.update msg model |> Tuple.first


{-| The mini-sectors a summary's `track` block hands back, or why the round was
refused.
-}
miniSectorsOf : String -> Result String (List String)
miniSectorsOf track =
    case Era.fromSeason 2025 of
        Nothing ->
            Err "no era for the season"

        Just era ->
            Decode.decodeString
                (Wec.eventDecoder era manufacturers (photographAt "spa_6h"))
                (summaryWithTrack track)
                |> Result.map (.track >> .config >> .miniSectors >> namesOf)
                |> Result.mapError Decode.errorToString


namesOf : MiniSectorShares -> List String
namesOf shares =
    case shares of
        NoMiniSectors ->
            []

        MiniSectorShares shares_ ->
            MiniSector.names shares_


{-| `summaryJson` with its `track` block given. An array in track order, spelled
as 2025's Le Mans feed spells it.
-}
leMansTrack : String
leMansTrack =
    """{ "sectors": { "s1": { "start": 0.0, "share": 0.3 }, "s2": { "start": 0.3, "share": 0.4 }, "s3": { "start": 0.7, "share": 0.3 } }
     , "miniSectors":
         [ { "name": "SCL2", "start": 0.0, "share": 0.04 }, { "name": "Z4", "start": 0.04, "share": 0.05 }
         , { "name": "IP1", "start": 0.09, "share": 0.07 }, { "name": "Z12", "start": 0.16, "share": 0.16 }
         , { "name": "SCLC", "start": 0.32, "share": 0.02 }, { "name": "A7-1", "start": 0.34, "share": 0.12 }
         , { "name": "IP2", "start": 0.46, "share": 0.08 }, { "name": "A8-1", "start": 0.54, "share": 0.03 }
         , { "name": "SCLB", "start": 0.57, "share": 0.18 }, { "name": "PORIN", "start": 0.75, "share": 0.08 }
         , { "name": "POROUT", "start": 0.83, "share": 0.08 }, { "name": "PITREF", "start": 0.91, "share": 0.03 }
         , { "name": "SCL1", "start": 0.94, "share": 0.02 }, { "name": "FORDOUT", "start": 0.96, "share": 0.02 }
         , { "name": "FL", "start": 0.98, "share": 0.02 }
         ] }"""


sectorsOnlyTrack : String
sectorsOnlyTrack =
    """{ "sectors": { "s1": { "start": 0.0, "share": 0.3 }, "s2": { "start": 0.3, "share": 0.4 }, "s3": { "start": 0.7, "share": 0.3 } } }"""


{-| `summaryJson` with a given `track` object, so a case can say what shares the
round carries.
-}
summaryWithTrack : String -> String
summaryWithTrack track =
    """
    { "name": "6 Hours of Spa"
    , "season": 2025
    , "date": "2025-05-10"
    , "race": { "duration": "6:00:00.000", "timeLimit": "6:00:00.000", "lapTotal": 2 }
    , "track": """
        ++ track
        ++ """
    , "startingGrid":
        { "basis": "lap1_s1"
        , "entries":
            [ { "position": 1
              , "car":
                    { "carNumber": "7", "drivers": [ { "name": "KOBAYASHI" } ]
                    , "class": "HYPERCAR", "group": "H"
                    , "team": "Toyota Gazoo Racing", "manufacturer": "Toyota"
                    }
              }
            ]
        }
    , "index":
        { "lapCompletions": [ { "lap": 1, "elapsed": "1:53.000" } ]
        , "bestTimeChanges":
            { "fastestLapTime": []
            , "sectors": { "s1": [], "s2": [], "s3": [] }
            , "miniSectors": []
            }
        , "flagChanges": [ { "elapsed": "1:00.000", "flag": "safetyCar" } ]
        , "announcements": []
        }
    }
    """


suite : Test
suite =
    describe "Shared"
        [ test "the fixtures decode" <|
            \_ ->
                ( Maybe.map (.announcements >> List.map .announcement) summary, List.length laps, Result.map (.posts >> Array.length) (TimelineFeed.fromMessages timeline) )
                    |> Expect.equal ( Just [ Retired ], 1, Ok 2 )
        , test "puts what the summary announced of a car on the lap of its own it fell on" <|
            \_ ->
                loadingSpa
                    |> deliverSummary spa
                    |> deliverLaps spa
                    |> Shared.loadedRound
                    |> Maybe.map (.replay >> .race >> .cars >> List.concatMap (.laps >> List.map (\lap -> ( lap.lap, lap.announced ))))
                    |> Expect.equal (Just [ ( 1, [ Retired ] ) ])
        , test "puts on a car the livery it carried at the round being read" <|
            \_ ->
                ( liveryAt "spa_6h", liveryAt "le_mans_24h" )
                    |> Expect.equal
                        ( Just "/static/images/wec/2025/toyota-7.png"
                        , Just "/static/images/wec/2025/toyota-7-le-mans.png"
                        )
        , describe "the mini-sectors the summary carries"
            [ test "keeps the names and the order the array gives them" <|
                \_ ->
                    miniSectorsOf leMansTrack
                        |> Expect.equal (Ok [ "SCL2", "Z4", "IP1", "Z12", "SCLC", "A7-1", "IP2", "A8-1", "SCLB", "PORIN", "POROUT", "PITREF", "SCL1", "FORDOUT", "FL" ])
            , test "reads a summary that carries none as a round with none to draw" <|
                \_ ->
                    miniSectorsOf sectorsOnlyTrack
                        |> Expect.equal (Ok [])
            , test "refuses an array with no entries rather than drawing the ring" <|
                \_ ->
                    miniSectorsOf "{ \"sectors\": { \"s1\": { \"start\": 0.0, \"share\": 0.3 }, \"s2\": { \"start\": 0.3, \"share\": 0.4 }, \"s3\": { \"start\": 0.7, \"share\": 0.3 } }, \"miniSectors\": [] }"
                        |> Expect.err
            , test "refuses a name twice, which would put two stretches of the lap under one name" <|
                \_ ->
                    miniSectorsOf "{ \"sectors\": { \"s1\": { \"start\": 0.0, \"share\": 0.3 }, \"s2\": { \"start\": 0.3, \"share\": 0.4 }, \"s3\": { \"start\": 0.7, \"share\": 0.3 } }, \"miniSectors\": [ { \"name\": \"IP1\", \"start\": 0.0, \"share\": 0.5 }, { \"name\": \"IP1\", \"start\": 0.5, \"share\": 0.5 } ] }"
                        |> Expect.err
            ]
        , describe "update"
            [ test "resolves the round whichever of the URL, the calendar and the car images is last" <|
                \_ ->
                    [ loadingSpa, loadingSpaByDeepLink ]
                        |> List.map (Shared.roundId >> Maybe.map .name)
                        |> Expect.equalLists
                            [ Just "6 Hours of Spa", Just "6 Hours of Spa" ]
            , test "opens a round the car images did not reach" <|
                \_ ->
                    fresh
                        |> step (CarImagesLoaded (Err Http.NetworkError))
                        |> step (CalendarLoaded (Ok calendar))
                        |> step (FetchJson_Wec { season = "2025", event = "spa_6h" })
                        |> Shared.roundId
                        |> Maybe.map .name
                        |> Expect.equal (Just "6 Hours of Spa")
            , test "loads a round reached by a deep link" <|
                \_ ->
                    loadingSpaByDeepLink
                        |> deliverSummary spa
                        |> deliverLaps spa
                        |> deliverTimeline spa
                        |> Shared.loadedRound
                        |> Expect.notEqual Nothing
            , test "leaves a round the calendar does not list unresolved" <|
                \_ ->
                    fresh
                        |> step (CarImagesLoaded (Ok carImages))
                        |> step (CalendarLoaded (Ok calendar))
                        |> step (FetchJson_Wec { season = "2025", event = "monza_6h" })
                        |> (\m -> ( Shared.roundId m, Shared.loadedRound m ))
                        |> Expect.equal ( Nothing, Nothing )
            , test "shows no race until the summary and the laps are both in" <|
                \_ ->
                    [ loadingSpa |> deliverSummary spa
                    , loadingSpa |> deliverLaps spa
                    , loadingSpa |> deliverTimeline spa
                    , loadingSpa |> deliverSummary spa |> deliverTimeline spa
                    , loadingSpa |> deliverLaps spa |> deliverTimeline spa
                    ]
                        |> List.map (Shared.loadedRound >> (/=) Nothing)
                        |> Expect.equalLists [ False, False, False, False, False ]
            , test "builds the race off those two, whichever order they arrive" <|
                \_ ->
                    [ loadingSpa |> deliverSummary spa |> deliverLaps spa
                    , loadingSpa |> deliverLaps spa |> deliverSummary spa
                    , loadingSpa |> deliverTimeline spa |> deliverLaps spa |> deliverSummary spa
                    ]
                        |> List.map (Shared.loadedRound >> (/=) Nothing)
                        |> Expect.equalLists [ True, True, True ]
            , test "the timeline column does not hold the round back, and lands on it either side of loading" <|
                \_ ->
                    [ loadingSpa |> deliverSummary spa |> deliverLaps spa
                    , loadingSpa |> deliverTimeline spa |> deliverSummary spa |> deliverLaps spa
                    , loadingSpa |> deliverSummary spa |> deliverLaps spa |> deliverTimeline spa
                    ]
                        |> List.map timelineState
                        |> Expect.equalLists [ "arriving", "read 2", "read 2" ]
            , test "a timeline column that never arrives leaves the round rather than taking it away, and says so" <|
                \_ ->
                    loadingSpa
                        |> deliverSummary spa
                        |> deliverLaps spa
                        |> step (TimelineLoaded_Wec spa (Err Http.NetworkError))
                        |> Expect.all
                            [ Shared.loadedRound >> (/=) Nothing >> Expect.equal True
                            , timelineState >> Expect.equal "unreadable"
                            ]
            , test "messages that arrive and build no surface leave the round too, and say so" <|
                \_ ->
                    -- Every message read, and the surface they build one the catalog cannot take: no root to draw from.
                    loadingSpa
                        |> deliverSummary spa
                        |> deliverLaps spa
                        |> step (TimelineLoaded_Wec spa (Ok (List.take 1 timeline)))
                        |> Expect.all
                            [ Shared.loadedRound >> (/=) Nothing >> Expect.equal True
                            , timelineState >> Expect.equal "unreadable"
                            ]
            , test "drops a file left over from a round already navigated away from" <|
                \_ ->
                    -- Untagged, Fuji's laps would land beside Spa's summary
                    -- and be assembled into a race that never ran.
                    loadingSpa
                        |> deliverSummary spa
                        |> deliverTimeline spa
                        |> deliverLaps fuji
                        |> Shared.loadedRound
                        |> Expect.equal Nothing
            , test "reports playback running only once a race is loaded and started" <|
                \_ ->
                    let
                        loaded =
                            loadingSpa |> deliverSummary spa |> deliverLaps spa |> deliverTimeline spa
                    in
                    [ Shared.isPlaying loadingSpa
                    , Shared.isPlaying loaded
                    , Shared.isPlaying (loaded |> step (ReplayMsg (Replay.Start (Time.millisToPosix 0))))
                    ]
                        |> Expect.equalLists [ False, False, True ]
            , test "a stale set does not complete the round that is waiting" <|
                \_ ->
                    -- Every file of the round left behind, arriving together.
                    loadingSpa
                        |> deliverLaps fuji
                        |> deliverSummary fuji
                        |> deliverTimeline fuji
                        |> (\m -> ( Shared.roundId m |> Maybe.map .id, Shared.loadedRound m /= Nothing ))
                        |> Expect.equal ( Just "spa_6h", False )
            ]
        ]
