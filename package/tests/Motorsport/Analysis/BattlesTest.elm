module Motorsport.Analysis.BattlesTest exposing (suite)

import Expect
import Internal.ChangePoints as ChangePoints
import Motorsport.Analysis.Battles as Battles exposing (Battle, Trend(..))
import Motorsport.BestTimes as BestTimes
import Motorsport.Class as Class exposing (Class)
import Motorsport.Duration exposing (Duration)
import Motorsport.Instant as Instant
import Motorsport.Lap as Lap exposing (Lap)
import Motorsport.Manufacturer as Manufacturer
import Motorsport.Race as Race
import Motorsport.Race.Car as Car exposing (Car)
import Motorsport.Race.Snapshot as Snapshot exposing (Snapshot)
import Motorsport.Sector as Sector exposing (Sector(..))
import Motorsport.TestHelpers.Driver exposing (driverNamed)
import Motorsport.TestHelpers.Lap as TestLap
import Motorsport.Wec.Class as WecClass
import Motorsport.Wec.Era as Era
import NonEmpty
import Test exposing (Test, describe, test)


suite : Test
suite =
    describe "Motorsport.Analysis.Battles"
        [ describe "who is fighting"
            [ test "class-mates fighting the one ahead, the closest battle first" <|
                \_ ->
                    Battles.among (fieldAt [])
                        |> List.map carNumbers
                        |> Expect.equal [ [ "7", "8" ], [ "1", "2", "3" ] ]
            , test "the gap is the road between class-mates, a car of another class on it included" <|
                \_ ->
                    -- Car 7, a GT3, runs between Hypercars 2 and 3.
                    Battles.among (fieldAt [])
                        |> List.concatMap (.duels >> NonEmpty.toList)
                        |> List.map (\duel -> ( duel.ahead.metadata.carNumber, duel.behind.metadata.carNumber, duel.gap ))
                        |> Expect.equal [ ( "7", "8", 500 ), ( "1", "2", 600 ), ( "2", "3", 800 ) ]
            , test "a car of another class close behind is traffic, not a rival" <|
                \_ ->
                    -- Car 8, a GT3, runs 100 behind Hypercar 3.
                    Battles.among (fieldAt [])
                        |> List.all (\battle -> List.all (\car -> car.metadata.class == battle.class) (Battles.cars battle))
                        |> Expect.equal True
            , test "a class-mate a lap down is being lapped, not fought" <|
                \_ ->
                    -- Car 5 is a lap behind Hypercar 4 and half a second behind it on the road.
                    Battles.among (fieldAt [])
                        |> List.concatMap Battles.cars
                        |> List.map (.metadata >> .carNumber)
                        |> List.member "5"
                        |> Expect.equal False
            , test "the smallest gap of a battle is the one it is ordered by" <|
                \_ ->
                    Battles.among (fieldAt [])
                        |> List.map Battles.tightest
                        |> Expect.equal [ 500, 600 ]
            ]
        , describe "close for two laps, or close and coming closer"
            [ test "within 1.5s at the line on each of the last two laps, though coming no closer" <|
                \_ ->
                    pairAt (always 1200)
                        |> Expect.equal [ [ "1", "2" ] ]
            , test "within 1.5s on the last lap and not the one before is not two laps" <|
                \_ ->
                    pairAt
                        (\lapNumber ->
                            if lapNumber == 8 then
                                1600

                            else
                                1200
                        )
                        |> Expect.equal []
            , test "within a second now is fighting, whichever way the gap is going" <|
                \_ ->
                    pairAt (\lapNumber -> 300 + 100 * (lapNumber - 4))
                        |> Expect.equal [ [ "1", "2" ] ]
            , test "closing fast enough to be within a second inside three laps" <|
                \_ ->
                    pairAt (\lapNumber -> 2500 + 600 * (9 - lapNumber))
                        |> Expect.equal [ [ "1", "2" ] ]
            , test "or past it by then" <|
                \_ ->
                    pairAt (\lapNumber -> 2900 + 1500 * (9 - lapNumber))
                        |> Expect.equal [ [ "1", "2" ] ]
            , test "closing too slowly to be within a second inside three laps is not" <|
                \_ ->
                    pairAt (\lapNumber -> 2500 + 300 * (9 - lapNumber))
                        |> Expect.equal []
            , test "further back than three seconds is not, however fast it is closing" <|
                \_ ->
                    pairAt (\lapNumber -> 3200 + 1000 * (9 - lapNumber))
                        |> Expect.equal []
            ]
        , describe "a car in the pit lane"
            [ test "is in no battle, and the cars either side of it are not fighting through it" <|
                \_ ->
                    -- Car 2 drove out of the lane at the head of the lap it is on.
                    Battles.among (fieldAt [ "2" ])
                        |> List.map carNumbers
                        |> Expect.equal [ [ "7", "8" ] ]
            ]
        , describe "which way a duel is going"
            [ test "a gap that comes down at the line lap after lap is closing, by that much a lap" <|
                \_ ->
                    trendOver (\lapNumber -> 3000 - 200 * lapNumber) identity
                        |> Expect.equal (Just (Closing 200))
            , test "and one that goes up is opening" <|
                \_ ->
                    trendOver (\lapNumber -> 1000 + 150 * lapNumber) identity
                        |> Expect.equal (Just (Opening 150))
            , test "and one that stays where it is is holding" <|
                \_ ->
                    trendOver (always 800) identity
                        |> Expect.equal (Just Holding)
            , test "a lap through the pit lane or under a procedure says nothing of the fight, nor do the laps before it" <|
                \_ ->
                    -- Lap 3 lost five seconds in the lane and lap 4 behind a full course yellow.
                    trendOver
                        (\lapNumber ->
                            3000
                                - 200
                                * lapNumber
                                + (if lapNumber == 3 || lapNumber == 4 then
                                    5000

                                   else
                                    0
                                  )
                        )
                        (\lap ->
                            case lap.lap of
                                3 ->
                                    { lap | crossing = Lap.EntryAtEnd }

                                4 ->
                                    { lap | flag = Lap.FullCourseYellow }

                                _ ->
                                    lap
                        )
                        |> Expect.equal (Just (Closing 200))
            , test "a stop moves every gap after it, so the laps before it are not read" <|
                \_ ->
                    -- Car 1 lost a minute stopping at the end of lap 4; car 2 has been closing by 0.200 a lap all along.
                    trendOver
                        (\lapNumber ->
                            3000
                                - 200
                                * lapNumber
                                - (if lapNumber <= 4 then
                                    60000

                                   else
                                    0
                                  )
                        )
                        (\lap ->
                            if lap.lap == 4 then
                                { lap | crossing = Lap.EntryAtEnd }

                            else
                                lap
                        )
                        |> Expect.equal (Just (Closing 200))
            , test "the laps outside the range are not read" <|
                \_ ->
                    -- Opening by 1.000 a lap until lap 4, holding from there.
                    trendOverRange { first = 4, last = 8 }
                        (\lapNumber -> 1000 * min lapNumber 4)
                        identity
                        |> Expect.equal (Just Holding)
            , test "one lap has no direction" <|
                \_ ->
                    trendOverRange { first = 8, last = 8 } (always 800) identity
                        |> Expect.equal Nothing
            ]
        ]


carNumbers : Battle -> List String
carNumbers =
    Battles.cars >> List.map (.metadata >> .carNumber)




{-| The battles at 850.000 between Hypercar 1 and Hypercar 2, which crossed the line `gapAt` behind it on each lap: eight laps finished, and `gapAt 9` the gap on the road on the ninth.
-}
pairAt : (Int -> Duration) -> List (List String)
pairAt gapAt =
    let
        carOf carNumber offsetAt =
            { metadata = metadataOf carNumber (classOf "HYPERCAR")
            , startPosition = 1
            , laps = List.range 1 9 |> List.map (\lapNumber -> lapOf carNumber lapNumber (lapNumber * 100000 + offsetAt lapNumber))
            }
    in
    Race.fromCars { timeLimit = Instant.fromDuration 10000000, index = noIndex }
        [ carOf "1" (always 0), carOf "2" gapAt ]
        |> Snapshot.at { elapsed = Instant.fromDuration 850000 }
        |> Battles.among
        |> List.map carNumbers


{-| Hypercar 2 behind Hypercar 1 at `gapAt` each lap's line, read over all eight laps, with `alter` applied to car 2's laps.
-}
trendOver : (Int -> Duration) -> (Lap -> Lap) -> Maybe Trend
trendOver =
    trendOverRange { first = 1, last = 8 }


trendOverRange : { first : Int, last : Int } -> (Int -> Duration) -> (Lap -> Lap) -> Maybe Trend
trendOverRange range gapAt alter =
    let
        carOf carNumber offsetAt =
            { metadata = metadataOf carNumber (classOf "HYPERCAR")
            , startPosition = 1
            , laps = List.range 1 8 |> List.map (\lapNumber -> lapOf carNumber lapNumber (lapNumber * 100000 + offsetAt lapNumber))
            }

        snapshot =
            Race.fromCars { timeLimit = Instant.fromDuration 10000000, index = noIndex }
                [ carOf "1" (always 0)
                , carOf "2" gapAt |> (\car -> { car | laps = List.map alter car.laps })
                ]
                |> Snapshot.at { elapsed = Instant.fromDuration 850000 }
    in
    Maybe.map2 (\ahead behind -> { ahead = ahead, behind = behind, gap = 0 })
        (Snapshot.get "1" snapshot)
        (Snapshot.get "2" snapshot)
        |> Maybe.andThen (Battles.trend range (Snapshot.lapHistory snapshot))



-- FIXTURE
--
-- Every car laps in 100.000, so the gaps the field opens on stay as they are.
-- At 350.000 every car is in the second sector of its fourth lap, car 5 of its
-- third, and the gap between two cars on the same lap is the difference of
-- their offsets.
--
--   offset   0  600  1000  1400  1500  5000  (+lap) 5500
--   car      1    2     7     3     8     4          5
--   class    H    H    G3     H    G3     H          H


{-| The field at 350.000, with the cars named driving out of the pit lane on the lap they are on.
-}
fieldAt : List String -> Snapshot
fieldAt outOfThePits =
    let
        carOf carNumber class offset =
            { metadata = metadataOf carNumber (classOf class)
            , startPosition = 1
            , laps =
                List.range 1 8
                    |> List.map (\lapNumber -> lapOf carNumber lapNumber (lapNumber * 100000 + offset))
                    |> (if List.member carNumber outOfThePits then
                            List.map pitAtFourth

                        else
                            identity
                       )
            }
    in
    Race.fromCars { timeLimit = Instant.fromDuration 10000000, index = noIndex }
        [ carOf "1" "HYPERCAR" 0
        , carOf "2" "HYPERCAR" 600
        , carOf "7" "LMGT3" 1000
        , carOf "3" "HYPERCAR" 1400
        , carOf "8" "LMGT3" 1500
        , carOf "4" "HYPERCAR" 5000
        , carOf "5" "HYPERCAR" 105500
        ]
        |> Snapshot.at { elapsed = Instant.fromDuration 350000 }


{-| Lap 3 ends in the pit lane and lap 4 carries the stop, the car back on the road 20.000 into it.
-}
pitAtFourth : Lap -> Lap
pitAtFourth lap =
    case lap.lap of
        3 ->
            { lap | crossing = Lap.EntryAtEnd }

        4 ->
            { lap | crossing = Lap.ExitAtStart 20000 }

        _ ->
            lap


{-| A lap of 100.000 crossing the line at `elapsed`, cut 30/30/40 into its sectors.
-}
lapOf : String -> Int -> Duration -> Lap
lapOf carNumber lapNumber elapsed =
    { emptyLap
        | carNumber = carNumber
        , driver = driverNamed ("Driver " ++ carNumber)
        , lap = lapNumber
        , time = Just 100000
        , elapsed = Instant.fromDuration elapsed
        , sectors =
            Sector.initialize
                (\sector ->
                    { time =
                        Just <|
                            case sector of
                                S1 ->
                                    30000

                                S2 ->
                                    30000

                                S3 ->
                                    40000
                    , personalBest = Nothing
                    }
                )
    }


emptyLap : Lap
emptyLap =
    TestLap.empty


noIndex : Race.Index
noIndex =
    { lapCompletions = ChangePoints.empty
    , bestTimeChanges = BestTimes.empty
    , flagChanges = ChangePoints.empty
    }


classOf : String -> Class
classOf =
    Class.fromString (WecClass.grid Era.Gt3AsThirdClass)


metadataOf : String -> Class -> Car.Metadata
metadataOf carNumber class =
    { carNumber = carNumber
    , drivers = [ driverNamed ("Driver " ++ carNumber) ]
    , class = class
    , group = "H"
    , team = "Team " ++ carNumber
    , manufacturer = Manufacturer.unknown
    , imageUrl = Nothing
    }
