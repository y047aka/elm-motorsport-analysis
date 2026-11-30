module Motorsport.Analysis.CarLogTest exposing (suite)

import Expect
import Motorsport.Analysis.CarLog as CarLog
import Motorsport.Class as Class
import Motorsport.Driver exposing (Driver)
import Motorsport.Instant as Instant exposing (Instant)
import Motorsport.Lap as Lap exposing (Lap)
import Motorsport.Lap.Performance as Performance
import Motorsport.Manufacturer as Manufacturer
import Motorsport.Race as Race exposing (Race)
import Motorsport.Race.Car exposing (Car)
import Motorsport.TestHelpers.Driver exposing (driverNamed)
import Motorsport.TestHelpers.Lap as TestLap
import Motorsport.Wec.Class as WecClass
import Motorsport.Wec.Era as Era
import Test exposing (Test, describe, test)


suite : Test
suite =
    describe "Motorsport.Analysis.CarLog"
        [ describe "the end of the car's race"
            [ test "a last crossing short of the time limit is a retirement" <|
                \_ ->
                    [ lapAt 1 60000, lapAt 2 120000 ]
                        |> endedBy 200000
                        |> List.map (\line -> ( line.lap, line.label ))
                        |> Expect.equal [ ( 2, "Retired" ) ]
            , test "a last crossing past the time limit is a finish" <|
                \_ ->
                    [ lapAt 1 60000, lapAt 2 120000 ]
                        |> endedWithin 100000 200000
                        |> List.map (\line -> ( line.lap, line.label ))
                        |> Expect.equal [ ( 2, "Finished" ) ]
            , test "a last crossing the clock has not reached tells nothing yet" <|
                \_ ->
                    [ lapAt 1 60000, lapAt 2 120000 ]
                        |> endedBy 100000
                        |> Expect.equal []
            ]
        , describe "the class's records"
            [ test "a lap faster than any its class had completed is the record" <|
                \_ ->
                    [ lapAt 1 60000 |> timed 70000, improved 2 60000 120000 ]
                        |> linesAmong [ classmate [ lapAt 2 100000 |> timed 61000 ] ] 200000
                        |> List.map (\line -> ( line.lap, line.level ))
                        |> Expect.equal [ ( 2, Performance.Fastest ) ]
            , test "a classmate's faster lap before it leaves it the car's own best" <|
                \_ ->
                    [ lapAt 1 60000 |> timed 70000, improved 2 60000 120000 ]
                        |> linesAmong [ classmate [ lapAt 2 100000 |> timed 59000 ] ] 200000
                        |> List.map (\line -> ( line.lap, line.level ))
                        |> Expect.equal [ ( 2, Performance.PersonalBest ) ]
            , test "a time equal to the record takes nothing" <|
                \_ ->
                    [ lapAt 1 60000 |> timed 70000, improved 2 60000 120000 ]
                        |> linesAmong [ classmate [ lapAt 2 100000 |> timed 60000 ] ] 200000
                        |> List.map .level
                        |> Expect.equal [ Performance.PersonalBest ]
            , test "another class's laps are no record of this one's" <|
                \_ ->
                    [ lapAt 1 60000 |> timed 70000, improved 2 60000 120000 ]
                        |> linesAmong [ inAnotherClass [ lapAt 2 100000 |> timed 50000 ] ] 200000
                        |> List.map .level
                        |> Expect.equal [ Performance.Fastest ]
            , test "lap 1 is no record" <|
                \_ ->
                    [ improved 1 60000 60000 ]
                        |> linesBy 100000
                        |> List.map .level
                        |> Expect.equal [ Performance.PersonalBest ]
            , test "each record keeps the rating it took, whichever lap broke it next" <|
                \_ ->
                    -- Lap 2 was the record at 120000 and the classmate's lap beat it at 150000, so lap 2 is rated as the record it took although the clock stands past it.
                    [ lapAt 1 60000 |> timed 70000, improved 2 60000 120000 ]
                        |> linesAmong [ classmate [ lapAt 2 150000 |> timed 55000 ] ] 200000
                        |> List.map .level
                        |> Expect.equal [ Performance.Fastest ]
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
                        |> List.map (\line -> ( line.lap, line.label ))
                        |> Expect.equal [ ( 3, "59.000" ), ( 1, "1:00.000" ) ]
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
            [ test "the end of the car's race leads the lines of its moment" <|
                \_ ->
                    [ improved 1 60000 60000, improved 2 55000 120000 ]
                        |> endedBy 200000
                        |> List.map .label
                        |> Expect.equal [ "Retired", "55.000", "1:00.000" ]
            , test "a crossing into the lane is told before the lap it ended" <|
                \_ ->
                    [ improved 1 60000 60000
                    , improved 2 55000 243000
                    , lapAt 3 313000 |> timed 70000 |> bestSoFar 55000 |> outOfLane 70000
                    ]
                        |> linesBy 400000
                        |> List.map .label
                        |> Expect.equal [ "Pit", "55.000", "1:00.000" ]
            ]
        ]



-- FIXTURES


{-| The car's lines with a lap still to run past the clock, so its race has not ended.
-}
linesBy : Int -> List Lap -> List CarLog.Line
linesBy =
    linesAmong []


linesAmong : List Car -> Int -> List Lap -> List CarLog.Line
linesAmong others ms laps =
    let
        car =
            carWith (laps ++ [ lapAt 99 99999999 ])
    in
    CarLog.lines (clock ms) (raceOf { timeLimit = sixHours } (car :: others)) car


{-| The car's lines where its laps are all it ran, in a race of six hours.
-}
endedBy : Int -> List Lap -> List CarLog.Line
endedBy =
    endedWithin sixHours


endedWithin : Int -> Int -> List Lap -> List CarLog.Line
endedWithin timeLimit ms laps =
    CarLog.lines (clock ms) (raceOf { timeLimit = timeLimit } [ carWith laps ]) (carWith laps)


sixHours : Int
sixHours =
    21600000


raceOf : { timeLimit : Int } -> List Car -> Race
raceOf { timeLimit } =
    Race.fromCars { timeLimit = Instant.fromDuration timeLimit, index = Race.emptyIndex }


classmate : List Lap -> Car
classmate laps =
    let
        car =
            carWith laps

        metadata =
            car.metadata
    in
    { car | metadata = { metadata | carNumber = "8" } }


inAnotherClass : List Lap -> Car
inAnotherClass laps =
    let
        car =
            classmate laps

        metadata =
            car.metadata
    in
    { car | metadata = { metadata | carNumber = "92", class = Class.fromString (WecClass.grid Era.Gt3AsThirdClass) "LMGT3" } }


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
