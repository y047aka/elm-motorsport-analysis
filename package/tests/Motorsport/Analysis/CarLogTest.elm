module Motorsport.Analysis.CarLogTest exposing (suite)

import Expect
import Motorsport.Analysis.CarLog as CarLog
import Motorsport.Class as Class
import Motorsport.Driver exposing (Driver)
import Motorsport.Instant as Instant exposing (Instant)
import Motorsport.Lap as Lap exposing (Lap)
import Motorsport.Lap.Announcement exposing (Announcement(..))
import Motorsport.Lap.Performance as Performance
import Motorsport.Manufacturer as Manufacturer
import Motorsport.Race.Car exposing (Car)
import Motorsport.TestHelpers.Driver exposing (driverNamed)
import Motorsport.TestHelpers.Lap as TestLap
import Test exposing (Test, describe, test)


suite : Test
suite =
    describe "Motorsport.Analysis.CarLog"
        [ describe "what was announced"
            [ test "the car's own, newest first, in the words the field prints them in" <|
                \_ ->
                    [ lapAt 1 60000 |> announcing [ OvertakeForLead ]
                    , lapAt 2 120000 |> announcing [ Retired ]
                    ]
                        |> linesBy 200000
                        |> List.map (\line -> ( line.lap, line.label ))
                        |> Expect.equal [ ( 2, "Retired" ), ( 1, "Overtake for Lead" ) ]
            , test "a leader in the pits is the field's to tell" <|
                \_ ->
                    [ lapAt 1 60000 |> announcing [ LeaderInPit ] ]
                        |> linesBy 200000
                        |> Expect.equal []
            , test "the class's record is left to the lap that set it" <|
                \_ ->
                    -- The announcement and the lap's own line name 60000 and
                    -- 1:00.000 both, so one of them is kept: the lap's.
                    [ improved 1 60000 60000 |> announcing [ FastestLap ] ]
                        |> linesBy 100000
                        |> Expect.all
                            [ List.map .lap >> Expect.equal [ 1 ]
                            , List.map .label >> Expect.equal [ "1:00.000" ]
                            , List.map .level >> Expect.equal [ Performance.Fastest ]
                            ]
            , test "each record keeps the rating it took, whichever lap broke it next" <|
                \_ ->
                    -- Lap 2 is the record at 120000 and lap 1 was the record at
                    -- 60000, so both lines are rated as records although only one
                    -- of them is the record the clock stands on.
                    [ improved 1 60000 60000 |> announcing [ FastestLap ]
                    , improved 2 55000 120000 |> announcing [ FastestLap ]
                    ]
                        |> linesBy 200000
                        |> List.map (\line -> ( line.lap, line.level ))
                        |> Expect.equal [ ( 2, Performance.Fastest ), ( 1, Performance.Fastest ) ]
            , test "a record the car's laps did not improve is the announcement's to tell" <|
                \_ ->
                    -- The lap took the class's record without improving the car's
                    -- own best, so nothing but the announcement tells it.
                    [ lapAt 1 60000 |> timed 61000 |> bestSoFar 60000 |> announcing [ FastestLap ] ]
                        |> linesBy 100000
                        |> List.map (\line -> ( line.lap, line.label, line.level ))
                        |> Expect.equal [ ( 1, "1:01.000", Performance.Fastest ) ]
            , test "a driver change is told by the runs, not the log" <|
                \_ ->
                    [ lapAt 1 60000 |> announcing [ DriverChange ], lapAt 2 120000 |> drivenBy conway ]
                        |> linesBy 200000
                        |> Expect.equal []
            , test "a lap the clock has not reached announces nothing yet" <|
                \_ ->
                    [ lapAt 1 60000, lapAt 2 120000 |> announcing [ Retired ] ]
                        |> linesBy 100000
                        |> Expect.equal []
            ]
        , describe "the laps"
            [ test "a stop is told as the lap the car crossed into the lane on" <|
                \_ ->
                    [ lapAt 1 60000
                    , lapAt 2 243000 |> timed 55000
                    , lapAt 3 313000 |> timed 70000 |> outOfLane 70000
                    ]
                        |> linesBy 400000
                        |> List.map (\line -> ( line.lap, line.label ))
                        |> Expect.equal [ ( 2, "Pit" ) ]
            , test "a stop whose in-lap the laps do not hold names the last one completed before the crossing" <|
                \_ ->
                    -- The crossing into the lane is at 243.000, where lap 2
                    -- would have ended but does not exist; the laps can only
                    -- say the car was on lap 1 when it arrived.
                    [ lapAt 1 100000
                    , lapAt 3 313000 |> timed 70000 |> outOfLane 70000
                    ]
                        |> linesBy 400000
                        |> List.map (\line -> ( line.lap, line.label ))
                        |> Expect.equal [ ( 1, "Pit" ) ]
            , test "a stop the car never came out of has no lane time to tell" <|
                \_ ->
                    [ lapAt 1 60000, lapAt 2 300000 |> timed 55000 |> intoLane ]
                        |> linesBy 400000
                        |> Expect.equal []
            , test "the laps that improved the car's own best, newest first" <|
                \_ ->
                    [ improved 1 60000 60000
                    , lapAt 2 120000 |> timed 61000 |> bestSoFar 60000
                    , improved 3 59000 180000
                    ]
                        |> linesBy 400000
                        |> List.map (\line -> ( line.lap, line.label, line.level ))
                        |> Expect.equal
                            [ ( 3, "59.000", Performance.PersonalBest )
                            , ( 1, "1:00.000", Performance.PersonalBest )
                            ]
            , test "a lap the clock has not run makes no line" <|
                \_ ->
                    [ improved 1 60000 60000
                    , lapAt 2 120000 |> timed 61000 |> bestSoFar 60000
                    , improved 3 59000 180000
                    ]
                        |> linesBy 150000
                        |> List.map (\line -> ( line.lap, line.label ))
                        |> Expect.equal [ ( 1, "1:00.000" ) ]
            ]
        , describe "the order"
            [ test "an announcement leads the lines of its moment, and a crossing is told before the lap it ended" <|
                \_ ->
                    [ improved 1 60000 60000
                    , improved 2 55000 243000 |> announcing [ OvertakeForLead ]
                    , lapAt 3 313000 |> timed 70000 |> bestSoFar 55000 |> outOfLane 70000
                    ]
                        |> linesBy 400000
                        |> List.map .label
                        |> Expect.equal [ "Overtake for Lead", "Pit", "55.000", "1:00.000" ]
            ]
        ]



-- FIXTURES


linesBy : Int -> List Lap -> List CarLog.Line
linesBy ms laps =
    CarLog.lines (clock ms) (carWith laps)


clock : Int -> { elapsed : Instant }
clock ms =
    { elapsed = Instant.fromDuration ms }


instant : Int -> Instant
instant =
    Instant.fromDuration


{-| A lap the feed left untimed: what a lap the car is still driving reads as.
-}
lapAt : Int -> Int -> Lap
lapAt lapNumber elapsed =
    { empty | lap = lapNumber, elapsed = instant elapsed }


timed : Int -> Lap -> Lap
timed time lap =
    { lap | time = Just time }


bestSoFar : Int -> Lap -> Lap
bestSoFar best lap =
    { lap | best = Just best }


{-| A lap that improved the car's own best: the feed carries its time as the best
running to and including it.
-}
improved : Int -> Int -> Int -> Lap
improved lapNumber time elapsed =
    lapAt lapNumber elapsed |> timed time |> bestSoFar time


intoLane : Lap -> Lap
intoLane lap =
    { lap | crossing = Lap.EntryAtEnd }


outOfLane : Int -> Lap -> Lap
outOfLane laneTime lap =
    { lap | crossing = Lap.ExitAtStart laneTime }


announcing : List Announcement -> Lap -> Lap
announcing announced lap =
    { lap | announced = announced }


drivenBy : Driver -> Lap -> Lap
drivenBy driver lap =
    { lap | driver = driver }


carWith : List Lap -> Car
carWith laps =
    { metadata =
        { carNumber = "7"
        , drivers = [ kobayashi, conway ]
        , class = Class.none
        , group = "H"
        , team = "Toyota Racing"
        , manufacturer = Manufacturer.unknown
        , imageUrl = Nothing
        }
    , startPosition = 1
    , laps = laps
    }


kobayashi : Driver
kobayashi =
    driverNamed "Kamui KOBAYASHI"


conway : Driver
conway =
    driverNamed "Mike CONWAY"


empty : Lap
empty =
    let
        base =
            TestLap.empty
    in
    { base | carNumber = "7", driver = kobayashi }
