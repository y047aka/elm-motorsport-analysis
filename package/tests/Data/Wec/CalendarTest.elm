module Data.Wec.CalendarTest exposing (suite)

import Data.Wec.Calendar as Calendar
import Expect
import Json.Decode as Decode
import Test exposing (Test, describe, test)


{-| Two seasons running the same round, which is the case the app cannot resolve
on the id alone. Shaped as `data/wec/calendar.json` is.
-}
json : String
json =
    """
    { "series": "wec"
    , "seasons":
        [ { "season": 2026
          , "rounds":
                [ { "id": "spa_6h", "date": "2026-05-09", "name": "6 Hours of Spa", "circuit": "spa" } ]
          }
        , { "season": 2025
          , "rounds":
                [ { "id": "spa_6h", "date": "2025-05-10", "name": "6 Hours of Spa", "circuit": "spa" }
                , { "id": "fuji_6h", "date": "2025-09-28", "name": "6 Hours of Fuji", "circuit": "fuji" }
                ]
          }
        ]
    }
    """


decoded : { series : String, calendar : Calendar.Calendar }
decoded =
    Decode.decodeString Calendar.decoder json
        |> Result.withDefault { series = "", calendar = [] }


suite : Test
suite =
    describe "Data.Wec.Calendar"
        [ describe "decoder"
            [ test "reads the series the calendar is" <|
                \_ ->
                    decoded.series
                        |> Expect.equal "wec"
            , test "keeps the seasons in the order the file lists them" <|
                \_ ->
                    -- The first season is the latest one, and that ordering is
                    -- the whole of what the index page reads to say so.
                    decoded.calendar
                        |> List.map .season
                        |> Expect.equalLists [ 2026, 2025 ]
            , test "keeps each season's rounds in the order it ran them" <|
                \_ ->
                    decoded.calendar
                        |> List.concatMap (.rounds >> List.map .id)
                        |> Expect.equalLists [ "spa_6h", "spa_6h", "fuji_6h" ]
            , test "fails rather than listing a round nobody can name or date" <|
                \_ ->
                    -- The calendar file requires both, so a file missing one is broken rather than a round to be shown without a name.
                    [ """{ "series": "wec", "seasons": [ { "season": 2025, "rounds": [ { "id": "spa_6h", "date": "2025-05-10" } ] } ] }"""
                    , """{ "series": "wec", "seasons": [ { "season": 2025, "rounds": [ { "id": "spa_6h", "name": "6 Hours of Spa" } ] } ] }"""
                    ]
                        |> List.map (\feed -> Decode.decodeString Calendar.decoder feed |> Result.toMaybe)
                        |> Expect.equalLists [ Nothing, Nothing ]
            ]
        , describe "files"
            [ test "names a round's files as the API serves them" <|
                \_ ->
                    Calendar.files "wec" 2025 { id = "spa_6h", name = "6 Hours of Spa", date = "2025-05-10" }
                        |> Expect.equal
                            { summary = "/api/wec/2025/spa_6h.json"
                            , laps = "/api/wec/2025/spa_6h_laps.jsonl"
                            , timeline = "/api/wec/2025/spa_6h_timeline.jsonl"
                            }
            ]
        , describe "findRound"
            [ test "tells apart the same round in two different seasons" <|
                \_ ->
                    decoded.calendar
                        |> Calendar.findRound { season = "2025", event = "spa_6h" }
                        |> Maybe.map (\( season, round ) -> ( season.season, round.date ))
                        |> Expect.equal (Just ( 2025, "2025-05-10" ))
            , test "turns down anything the calendar does not list" <|
                \_ ->
                    -- A season that ran no such round, and a season with no
                    -- rounds at all.
                    [ { season = "2026", event = "fuji_6h" }
                    , { season = "2024", event = "spa_6h" }
                    ]
                        |> List.map (\params -> Calendar.findRound params decoded.calendar)
                        |> Expect.equalLists [ Nothing, Nothing ]
            , test "matches the season as the string the URL carried" <|
                \_ ->
                    decoded.calendar
                        |> Calendar.findRound { season = "02025", event = "spa_6h" }
                        |> Expect.equal Nothing
            ]
        ]
