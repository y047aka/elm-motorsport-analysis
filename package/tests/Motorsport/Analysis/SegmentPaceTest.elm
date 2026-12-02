module Motorsport.Analysis.SegmentPaceTest exposing (suite)

import Expect
import Motorsport.Analysis.SegmentPace as SegmentPace
import Motorsport.Duration exposing (Duration)
import Motorsport.Instant as Instant
import Motorsport.Lap as Lap exposing (Lap)
import Motorsport.Sector as Sector exposing (Sector(..))
import Motorsport.TestHelpers.Lap as TestLap
import Test exposing (Test, describe, test)


suite : Test
suite =
    describe "Motorsport.Analysis.SegmentPace"
        [ test "the run the car is on, its out-lap and its laps under a procedure left out" <|
            \_ ->
                -- Laps 1-3 are the first run, lap 3 coming in; laps 4-7 the second, lap 4 going out and lap 6 under a full course yellow.
                SegmentPace.ofLatestRun
                    [ lapOf 1 31000 Lap.NoCrossing Lap.Green
                    , lapOf 2 31000 Lap.NoCrossing Lap.Green
                    , lapOf 3 31000 Lap.EntryAtEnd Lap.Green
                    , lapOf 4 45000 (Lap.ExitAtStart 30000) Lap.Green
                    , lapOf 5 30500 Lap.NoCrossing Lap.Green
                    , lapOf 6 40000 Lap.NoCrossing Lap.FullCourseYellow
                    , lapOf 7 30100 Lap.NoCrossing Lap.Green
                    ]
                    |> (\pace -> ( pace.laps, Sector.get S1 pace.sectors ))
                    |> Expect.equal ( 2, Just 30100 )
        , test "the median, so one slow clean lap does not move it" <|
            \_ ->
                SegmentPace.ofLatestRun
                    [ lapOf 1 30000 Lap.NoCrossing Lap.Green
                    , lapOf 2 30200 Lap.NoCrossing Lap.Green
                    , lapOf 3 38000 Lap.NoCrossing Lap.Green
                    ]
                    |> .sectors
                    |> Sector.get S1
                    |> Expect.equal (Just 30200)
        , test "just out of the pits, the run before is the latest reading there is" <|
            \_ ->
                SegmentPace.ofLatestRun
                    [ lapOf 1 31000 Lap.NoCrossing Lap.Green
                    , lapOf 2 31400 Lap.NoCrossing Lap.Green
                    , lapOf 3 31000 Lap.EntryAtEnd Lap.Green
                    , lapOf 4 45000 (Lap.ExitAtStart 30000) Lap.Green
                    ]
                    |> (\pace -> ( pace.laps, Sector.get S1 pace.sectors ))
                    |> Expect.equal ( 2, Just 31000 )
        , test "each mini-sector by its name, in the order the first clean lap drove them" <|
            \_ ->
                SegmentPace.ofLatestRun
                    [ lapOf 1 30000 Lap.NoCrossing Lap.Green |> withMiniSectors [ ( "IP1", 10000 ), ( "IP2", 20000 ) ]
                    , lapOf 2 30000 Lap.NoCrossing Lap.Green |> withMiniSectors [ ( "IP2", 21000 ), ( "IP1", 9000 ) ]
                    , lapOf 3 30000 Lap.NoCrossing Lap.Green |> withMiniSectors [ ( "IP1", 9500 ), ( "IP2", 20500 ) ]
                    ]
                    |> .miniSectors
                    |> Expect.equal (Just [ { name = "IP1", value = Just 9500 }, { name = "IP2", value = Just 20500 } ])
        , test "no mini-sectors where no clean lap recorded any" <|
            \_ ->
                SegmentPace.ofLatestRun [ lapOf 1 30000 Lap.NoCrossing Lap.Green ]
                    |> .miniSectors
                    |> Expect.equal Nothing
        ]


{-| A lap whose every sector took `s1`, crossing the line where the lap number says.
-}
lapOf : Int -> Duration -> Lap.Crossing -> Lap.Flag -> Lap
lapOf lapNumber s1 crossing flag =
    let
        empty =
            TestLap.empty
    in
    { empty
        | lap = lapNumber
        , time = Just (s1 * 3)
        , elapsed = Instant.fromDuration (lapNumber * 100000)
        , crossing = crossing
        , flag = flag
        , sectors = Sector.initialize (\_ -> { time = Just s1, personalBest = Nothing })
    }


withMiniSectors : List ( String, Duration ) -> Lap -> Lap
withMiniSectors times lap =
    { lap
        | miniSectors =
            Just (List.map (\( name, time ) -> { name = name, value = { time = Just time, elapsedInLap = Nothing, personalBest = Nothing } }) times)
    }
