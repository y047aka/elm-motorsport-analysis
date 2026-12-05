module Motorsport.Race.SnapshotTest exposing (fieldWithTailenders, suite)

import Expect
import Internal.ChangePoints as ChangePoints exposing (ChangePoints)
import Motorsport.BestTimes as BestTimes
import Motorsport.Class as Class exposing (Class)
import Motorsport.Duration exposing (Duration)
import Motorsport.Gap as Gap
import Motorsport.Instant as Instant
import Motorsport.Lap as Lap exposing (Lap)
import Motorsport.Lap.Performance as Performance exposing (PerformanceLevel(..), SegmentState(..))
import Motorsport.Manufacturer as Manufacturer
import Motorsport.MiniSector as MiniSector exposing (MiniSectors)
import Motorsport.Race as Race
import Motorsport.Race.Car as Car exposing (Car)
import Motorsport.Race.Snapshot as Snapshot exposing (CarAt, Lane, Snapshot)
import Motorsport.Sector as Sector exposing (Sector(..))
import Motorsport.Status as Status exposing (Status)
import Motorsport.TestHelpers.Driver exposing (driverNamed)
import Motorsport.TestHelpers.Lap as TestLap
import Fixture.Class as FixtureClass
import Test exposing (Test, describe, test)


suite : Test
suite =
    describe "Motorsport.Race.Snapshot"
        [ describe "the field is put in the order it is running in"
            [ test "the car further into the race leads, whatever order the entry list came in" <|
                \_ ->
                    snapshotAt 7000
                        |> Snapshot.toList
                        |> List.map (\car -> ( car.standing.position, car.metadata.carNumber ))
                        |> Expect.equal [ ( 1, "2" ), ( 2, "1" ) ]
            , test "the leader is the car in first" <|
                \_ ->
                    snapshotAt 7000
                        |> Snapshot.leader
                        |> Maybe.map (.metadata >> .carNumber)
                        |> Expect.equal (Just "2")
            , test "the leader is not behind itself, so it reports no gap" <|
                \_ ->
                    snapshotAt 7000
                        |> Snapshot.toList
                        |> List.map (.standing >> .gapToLeader >> Gap.toString)
                        |> List.head
                        |> Expect.equal (Just "-")
            , test "the car behind reports one" <|
                \_ ->
                    snapshotAt 7000
                        |> carAt "1"
                        |> Maybe.map (.standing >> .gapToLeader >> Gap.toString)
                        |> Expect.notEqual (Just "-")
            , test "nothing runs ahead of the leader either, so it reports no interval" <|
                \_ ->
                    snapshotAt 7000
                        |> carAt "2"
                        |> Maybe.map (.standing >> .intervalToAhead >> Gap.toString)
                        |> Expect.equal (Just "-")
            , test "and the car in second is racing the leader, so its interval is that same gap" <|
                \_ ->
                    snapshotAt 7000
                        |> carAt "1"
                        |> Maybe.map
                            (\car ->
                                Gap.toString car.standing.intervalToAhead
                                    == Gap.toString car.standing.gapToLeader
                            )
                        |> Expect.equal (Just True)
            , test "a car blanking the sectors ahead of it does not lead the lap it is on" <|
                \_ ->
                    -- At 7.000 car 1 is 1.000 into its second lap and car 2,
                    -- which blanked S1 and S2 of that lap, is 0.500 into the
                    -- same lap -- behind. The blanks would read car 2 as
                    -- being in the last sector, which outranks every car in
                    -- the earlier ones.
                    blankedChaserAt 7000
                        |> Snapshot.toList
                        |> List.map (\car -> ( car.standing.position, car.metadata.carNumber ))
                        |> Expect.equal [ ( 1, "1" ), ( 2, "2" ) ]
            ]
        , describe "cars are placed within their class as well as within the field"
            [ test "a class of two numbers its cars 1 and 2, whatever they stand overall" <|
                \_ ->
                    -- Car 1 is second overall and first of its class.
                    Snapshot.inClass (classOf "HYPERCAR") fieldWithTailenders
                        |> List.map (\car -> ( car.metadata.carNumber, car.standing.positionInClass ))
                        |> Expect.equal [ ( "1", 1 ), ( "3", 2 ) ]
            , test "a class no car races in is empty" <|
                \_ ->
                    Snapshot.inClass (classOf "LMP2") fieldWithTailenders
                        |> List.map (.metadata >> .carNumber)
                        |> Expect.equal []
            , test "the classes come out grouped, the leader's first" <|
                \_ ->
                    snapshotAt 7000
                        |> Snapshot.toClassList
                        |> List.map (Tuple.second >> List.map (.metadata >> .carNumber))
                        |> Expect.equal [ [ "2" ], [ "1" ] ]
            , test "a class is led by its own front, however far down the order that car is" <|
                \_ ->
                    -- Car 2 is LMGT3 and leads the field; the Hypercars it is
                    -- ahead of are racing car 1, which is second overall.
                    Snapshot.classLeader (classOf "HYPERCAR") fieldWithTailenders
                        |> Maybe.map (.metadata >> .carNumber)
                        |> Expect.equal (Just "1")
            , test "a car of another class does not become the leader of this one" <|
                \_ ->
                    Snapshot.classLeader (classOf "LMGT3") fieldWithTailenders
                        |> Maybe.map (.metadata >> .carNumber)
                        |> Expect.equal (Just "2")
            , test "a class no car races in has no leader" <|
                \_ ->
                    Snapshot.classLeader (classOf "LMP2") fieldWithTailenders
                        |> Expect.equal Nothing
            ]
        , describe "the sectors of the lap a car is on"
            [ test "are complete behind it and untouched ahead of it" <|
                \_ ->
                    -- Car 1 started its second lap at 6.000 and the clock says
                    -- 7.000: a second in, which is all of S1 and none of S2.
                    sectorStatesOf "1" (snapshotAt 7000)
                        |> Maybe.map (Sector.toList >> List.map (Tuple.mapSecond stateName))
                        |> Expect.equal
                            (Just [ ( S1, "Completed" ), ( S2, "InProgress 0" ), ( S3, "NotEntered" ) ])
            , test "are rated against the record as it stood at that moment" <|
                \_ ->
                    -- Of the laps run by 7.000, car 1's S1 of 1.000 is the
                    -- quickest anyone has gone through S1.
                    sectorStatesOf "1" (snapshotAt 7000)
                        |> Maybe.andThen (Sector.get S1 >> Performance.ratedOf)
                        |> Maybe.map .performance
                        |> Expect.equal (Just Fastest)
            , test "carry no rating until the car is through them, though the data holds the times all along" <|
                \_ ->
                    -- Car 1's S2 and S3 times are in the race data from the
                    -- start; what stops them reaching a view early is that
                    -- neither sector is `Completed` at 7.000.
                    sectorStatesOf "1" (snapshotAt 7000)
                        |> Maybe.map
                            (Sector.values >> List.map (Performance.ratedOf >> Maybe.map .time))
                        |> Expect.equal (Just [ Just 1000, Nothing, Nothing ])
            ]
        , describe "the mini-sector a car is in, where the source data records mini-sectors"
            [ test "is the one the clock falls in, and says how far through it the car is" <|
                \_ ->
                    -- Fifteen even mini-sectors of 1.000, so 3.500 is half way
                    -- through the fourth of them in track order.
                    carAt "7" (leMansFieldAt 3500)
                        |> Maybe.andThen (.currentLap >> .miniSectors >> recordedMiniSectors)
                        |> Maybe.andThen .current
                        |> Expect.equal (Just { miniSector = "Z12", position = 3, progress = 0.5, time = 1000 })
            , test "each of them reads complete behind the car, part way at it, and untouched ahead" <|
                \_ ->
                    carAt "7" (leMansFieldAt 3500)
                        |> Maybe.andThen (.currentLap >> .miniSectors >> recordedMiniSectors)
                        |> Maybe.map
                            (\{ states } ->
                                ( stateNamed "IP1" states, stateNamed "Z12" states, stateNamed "SCLC" states )
                            )
                        |> Expect.equal (Just ( "Completed", "InProgress 0.5", "NotEntered" ))
            , test "and where the data records none there is nothing to read at that grain, though there is still a sector" <|
                \_ ->
                    carAt "1" (snapshotAt 7000)
                        |> Maybe.map
                            (.currentLap
                                >> (\lap -> ( lap.miniSectors, Maybe.map .sector lap.sector ))
                            )
                        |> Expect.equal (Just ( Snapshot.NotRecorded, Just S2 ))
            ]
        , describe "a stretch of the lap the source data cannot place"
            [ test "stops the sectors filling in, rather than reading as one the car is through" <|
                \_ ->
                    -- Car 5's S3 has no time, so nothing places the car from
                    -- 3.000, where S2 ended, to the line at 6.000.
                    sectorStatesOf "5" (fieldWithUntimedSectors [ S3 ] 5000)
                        |> Maybe.map (Sector.values >> List.map stateName)
                        |> Expect.equal (Just [ "Completed", "Completed", "NotEntered" ])
            , test "leaves every sector unentered where the lap places none of them" <|
                \_ ->
                    sectorStatesOf "5" (fieldWithUntimedSectors [ S1, S2, S3 ] 3000)
                        |> Maybe.map (Sector.values >> List.map stateName)
                        |> Expect.equal (Just [ "NotEntered", "NotEntered", "NotEntered" ])
            , test "and reads them all as behind the car once the lap is over, blanks and all" <|
                \_ ->
                    sectorStatesOf "5" (fieldWithUntimedSectors [ S3 ] 6000)
                        |> Maybe.map (Sector.values >> List.map stateName)
                        |> Expect.equal (Just [ "Completed", "Completed", "Completed" ])
            , test "stops the mini-sectors filling in at the last one the lap can place" <|
                \_ ->
                    -- SCLC's running total is what places SCLC and starts
                    -- A7-1, so 5.500 falls in a stretch two mini-sectors wide.
                    miniSectorStatesOf (leMansFieldMissing "SCLC" 5500)
                        |> Maybe.map
                            (\states ->
                                ( stateNamed "Z12" states, stateNamed "SCLC" states, stateNamed "FL" states )
                            )
                        |> Expect.equal (Just ( "Completed", "NotEntered", "NotEntered" ))
            , test "leaves every mini-sector unentered where the gap is the first of them" <|
                \_ ->
                    miniSectorStatesOf (leMansFieldMissing "SCL2" 1500)
                        |> Maybe.map (MiniSector.values >> List.map stateName)
                        |> Expect.equal (Just (List.repeat 15 "NotEntered"))
            , test "and reads them all as behind the car once the lap is over" <|
                \_ ->
                    miniSectorStatesOf (leMansFieldMissing "SCLC" 15000)
                        |> Maybe.map (MiniSector.values >> List.map stateName)
                        |> Expect.equal (Just (List.repeat 15 "Completed"))
            ]
        , describe "the record a running lap is rated against is the car's own, at that moment"
            [ test "it is the best of the laps the car has finished, not of the one it is running" <|
                \_ ->
                    -- Car 2's second lap is a 4.000 and at 7.000 it is still
                    -- on it, so its record is the 5.000 of the first.
                    carAt "2" (snapshotAt 7000)
                        |> Maybe.andThen .bestLap
                        |> Maybe.map .time
                        |> Expect.equal (Just 5000)
            , test "a car on its opening lap has no record to be rated against" <|
                \_ ->
                    carAt "2" (snapshotAt 3000)
                        |> Maybe.andThen .bestLap
                        |> Maybe.map .time
                        |> Expect.equal Nothing
            ]
        , describe "a class's best lap, at that moment"
            [ test "is the fastest any car of the class has finished, whether or not every car has finished one" <|
                \_ ->
                    -- Car 3 is still on its opening lap at 7.000; car 1, its
                    -- classmate, finished a 6.000.
                    Snapshot.classBestLap (classOf "HYPERCAR") fieldWithTailenders
                        |> Expect.equal (Just 6000)
            , test "is the class's own, not the field's" <|
                \_ ->
                    Snapshot.classBestLap (classOf "LMGT3") fieldWithTailenders
                        |> Expect.equal (Just 5000)
            , test "is none before any car of the class has finished a lap" <|
                \_ ->
                    Snapshot.classBestLap (classOf "HYPERCAR") (snapshotAt 3000)
                        |> Expect.equal Nothing
            ]
        , describe "the lap the car has just finished"
            [ test "a car on its opening lap has none" <|
                \_ ->
                    -- Car 3 is still on its opening lap at 7.000, where the
                    -- other two are on their second.
                    carAt "3" fieldWithTailenders
                        |> Maybe.map .lastLap
                        |> Expect.equal (Just Snapshot.NoLapYet)
            , test "and a car that has finished one has its time and its sectors" <|
                \_ ->
                    -- Car 2's opening lap is a 5.000 of 1.500, 1.500 and 2.000,
                    -- and at 7.000 that is the lap behind it.
                    carAt "2" (snapshotAt 7000)
                        |> Maybe.andThen (.lastLap >> completedLastLap)
                        |> Maybe.map
                            (\{ rated, sectors } ->
                                ( rated |> Maybe.map .time
                                , Sector.values sectors |> List.map (Maybe.map .time)
                                )
                            )
                        |> Expect.equal (Just ( Just 5000, [ Just 1500, Just 1500, Just 2000 ] ))
            ]
        , describe "the field is the cars that are running"
            [ test "a car that has turned no lap is not in it" <|
                \_ ->
                    fieldWithTailenders
                        |> Snapshot.toList
                        |> List.map (.metadata >> .carNumber)
                        |> Expect.equal [ "2", "1", "3" ]
            , test "nor does it take a place in its class" <|
                \_ ->
                    Snapshot.inClass (classOf "LMGT3") fieldWithTailenders
                        |> List.map (.metadata >> .carNumber)
                        |> Expect.equal [ "2" ]
            ]
        , describe "one car can be read out of the field by number"
            [ test "the car that carries the number" <|
                \_ ->
                    Snapshot.get "3" fieldWithTailenders
                        |> Maybe.map (.standing >> .position)
                        |> Expect.equal (Just 3)
            , test "and nothing for a number no car carries" <|
                \_ ->
                    Snapshot.get "99" fieldWithTailenders
                        |> Expect.equal Nothing
            ]
        , -- What `at` does with the records is BestTimes' own, and tested there.
          -- What is this module's is which of the two it asks for: at 7.000 the
          -- quickest lap run so far is a 5.000, where the race's final answer
          -- would be car 2's 4.000, still ahead of the clock.
          test "the records are the ones the race held at that moment, not the ones it ends on" <|
            \_ ->
                snapshotAt 7000
                    |> Snapshot.bestTimes
                    |> (.fastestLapTime >> BestTimes.timeOf)
                    |> Expect.equal (Just 5000)
        , -- The counter is `Race.lapCountAt`'s answer and tested there. What is
          -- this module's is that the clock it is read at is the snapshot's own.
          test "the lap counter reads where the clock is, not where the race ended" <|
            \_ ->
                [ 4999, 5000, 8999, 9000 ]
                    |> List.map (snapshotAt >> Snapshot.lapCount)
                    |> Expect.equal [ 0, 1, 1, 2 ]
        , describe "where a car stands"
            [ test "a stop is three states and the laps say which" <|
                \_ ->
                    -- Car 9 crossed the line in the pit lane at 10.000 and was
                    -- away 3.000 later; the lap it drove away on runs to 20.000.
                    [ 9999, 10000, 12999, 13000, 19999, 20000 ]
                        |> List.map (statusOf "9" stopping)
                        |> Expect.equal
                            [ Just Status.Racing
                            , Just Status.InPit
                            , Just Status.InPit
                            , Just Status.OutLap
                            , Just Status.OutLap
                            , Just Status.Racing
                            ]
            , test "a car that came out and went straight back in is in the pits again" <|
                \_ ->
                    -- Lap 2 is both ends of a stop, so the lap after it carries
                    -- one of its own: away at 13.000, back in at 20.000, away
                    -- again at 24.000.
                    [ 12999, 13000, 19999, 20000, 23999, 24000 ]
                        |> List.map (statusOf "12" stoppingTwice)
                        |> Expect.equal
                            [ Just Status.InPit
                            , Just Status.OutLap
                            , Just Status.OutLap
                            , Just Status.InPit
                            , Just Status.InPit
                            , Just Status.OutLap
                            ]
            , test "a race that is over is not a pit lane, whatever the last lap was" <|
                \_ ->
                    -- Car 8's laps end on the one it came back out on, so the
                    -- clock falls through to it for ever after. The end of its
                    -- race is what it reads as, not the stop that lap began.
                    [ 19999, 20000, 99999 ]
                        |> List.map (statusOf "8" retiringOnAnOutLap)
                        |> Expect.equal
                            [ Just Status.OutLap, Just Status.Retired, Just Status.Retired ]
            ]
        , describe "the lane a car is standing in"
            [ test "the two crossings the lane times come with the car" <|
                \_ ->
                    -- Car 9 crosses into the lane at 10.000, which is the end of
                    -- lap 1, and the lane times it over 3.000 to 13.000. Both are
                    -- known before the car is back on the road.
                    [ 9999, 10000, 12999, 13000, 19999, 20000 ]
                        |> List.map (laneOf "9" stopping >> Maybe.map crossings)
                        |> Expect.equal
                            [ Nothing
                            , Just ( 10000, 13000 )
                            , Just ( 10000, 13000 )
                            , Just ( 10000, 13000 )
                            , Just ( 10000, 13000 )
                            , Nothing
                            ]
            , test "the handover made in the box is the two laps disagreeing" <|
                \_ ->
                    laneOf "9" handingOver 13000
                        |> Maybe.map .handover
                        |> Expect.equal (Just (Just ( driverNamed "Driver 9", driverNamed "Mike CONWAY" )))
            , test "two laps naming the same driver made no handover" <|
                \_ ->
                    laneOf "9" stopping 13000
                        |> Maybe.map .handover
                        |> Expect.equal (Just Nothing)
            , test "a race that is over leaves the car out of the lane" <|
                \_ ->
                    [ 19999, 20000, 99999 ]
                        |> List.map (laneOf "8" retiringOnAnOutLap >> Maybe.map (.stop >> .enteredAt))
                        |> Expect.equal
                            [ Just (Instant.fromDuration 10000), Nothing, Nothing ]
            ]
        ]



-- FIXTURE
--
-- Two cars, one in each of two classes, so class position and overall position
-- cannot be confused for one another. Car 2 completes laps at 5.000 and 9.000,
-- car 1 at 6.000 and 12.000, which puts car 2 ahead throughout.


snapshotAt : Duration -> Snapshot
snapshotAt elapsed =
    Race.fromCars { timeLimit = Instant.raceStart, index = fieldIndex } [ carOne, carTwo ]
        |> Snapshot.at { elapsed = Instant.fromDuration elapsed }


{-| The indices the two-car field is read with, as `Round.Index` counts them out
of the rows: car 2 leads both laps, so the counter goes up at 5.000 and 9.000,
and car 2's opening lap takes every record at 5.000 where a later lap does not
beat it. The wider field below only adds laps that end after anything here is
read, so it is read with the same indices.
-}
fieldIndex : Race.Index
fieldIndex =
    { lapCompletions = ChangePoints.fromList [ ( Instant.fromDuration 5000, 1 ), ( Instant.fromDuration 9000, 2 ) ]
    , bestTimeChanges =
        { fastestLapTime = changes [ { at = 5000, car = "2", lap = 1, time = 5000 }, { at = 9000, car = "2", lap = 2, time = 4000 } ]
        , fastestSectors =
            { s1 = changes [ { at = 5000, car = "2", lap = 1, time = 1500 }, { at = 6000, car = "1", lap = 1, time = 1000 } ]
            , s2 = changes [ { at = 5000, car = "2", lap = 1, time = 1500 } ]
            , s3 = changes [ { at = 5000, car = "2", lap = 1, time = 2000 }, { at = 9000, car = "2", lap = 2, time = 1000 } ]
            }
        , fastestMiniSectors = []
        }
    , flagChanges = ChangePoints.empty
    }


{-| The indices of the one-car Le Mans round: its single lap ends at 15.000 and
takes every record there is, the fifteen mini-sectors included.

`leMansFieldMissing` drops a mini-sector's running total rather than its time,
so it is read with these too.

-}
leMansIndex : Race.Index
leMansIndex =
    { lapCompletions = ChangePoints.fromList [ ( Instant.fromDuration 15000, 1 ) ]
    , bestTimeChanges =
        { fastestLapTime = setBy "7" 15000 15000
        , fastestSectors =
            { s1 = setBy "7" 15000 3000
            , s2 = setBy "7" 15000 4000
            , s3 = setBy "7" 15000 8000
            }
        , fastestMiniSectors = everyMiniSector (\_ -> setBy "7" 15000 1000)
        }
    , flagChanges = ChangePoints.empty
    }


{-| The indices of the one-car round whose lap the source data did not time
through `untimed`. A sector it has no time for takes no record.
-}
untimedSectorsIndex : List Sector -> Race.Index
untimedSectorsIndex untimed =
    { lapCompletions = ChangePoints.fromList [ ( Instant.fromDuration 6000, 1 ) ]
    , bestTimeChanges =
        { fastestLapTime = setBy "5" 6000 6000
        , fastestSectors =
            Sector.initialize
                (\sector ->
                    if List.member sector untimed then
                        ChangePoints.empty

                    else
                        setBy "5" 6000 (Sector.get sector { s1 = 1000, s2 = 2000, s3 = 3000 })
                )
        , fastestMiniSectors = []
        }
    , flagChanges = ChangePoints.empty
    }


{-| A record one lap took and nothing beat, on the lap that car completed at
`at`.
-}
setBy : String -> Duration -> Duration -> ChangePoints BestTimes.Holder
setBy carNumber at time =
    changes [ { at = at, car = carNumber, lap = 1, time = time } ]


{-| One record's changes: `at` is the moment it changed hands and `time` what
it then stood at.
-}
changes : List { at : Duration, car : String, lap : Int, time : Duration } -> ChangePoints BestTimes.Holder
changes held =
    held
        |> List.map
            (\change ->
                ( Instant.fromDuration change.at
                , { time = change.time
                  , carNumber = change.car
                  , lap = change.lap
                  , driver = driverNamed ("Driver " ++ change.car)
                  }
                )
            )
        |> ChangePoints.fromList


carAt : String -> Snapshot -> Maybe CarAt
carAt =
    Snapshot.get


sectorStatesOf : String -> Snapshot -> Maybe Snapshot.CurrentSectorStates
sectorStatesOf carNumber snapshot =
    carAt carNumber snapshot
        |> Maybe.map (.currentLap >> .sectorStates)


{-| The fifteen mini-sectors the Le Mans fixtures are split by, in track order,
and a value for each.
-}
everyMiniSector : (String -> a) -> MiniSectors a
everyMiniSector f =
    List.map (\name -> { name = name, value = f name }) miniSectorNames


miniSectorNames : List String
miniSectorNames =
    [ "SCL2", "Z4", "IP1", "Z12", "SCLC", "A7-1", "IP2", "A8-1", "SCLB", "PORIN", "POROUT", "PITREF", "SCL1", "FORDOUT", "FL" ]


{-| Which state one named mini-sector is in.
-}
stateNamed : String -> Snapshot.CurrentMiniSectorStates -> String
stateNamed name states =
    states
        |> MiniSector.get name
        |> Maybe.map stateName
        |> Maybe.withDefault "Absent"


{-| The mini-sector strip of the one car every Le Mans fixture here fields.
-}
miniSectorStatesOf : Snapshot -> Maybe Snapshot.CurrentMiniSectorStates
miniSectorStatesOf snapshot =
    carAt "7" snapshot
        |> Maybe.andThen (.currentLap >> .miniSectors >> recordedMiniSectors)
        |> Maybe.map .states


completedLastLap :
    Snapshot.LastLap
    ->
        Maybe
            { rated : Maybe Performance.RatedTime
            , sectors : Performance.SectorPerformance
            , miniSectors : Maybe Performance.MiniSectorPerformance
            }
completedLastLap lastLap =
    case lastLap of
        Snapshot.Completed completed ->
            Just completed

        Snapshot.NoLapYet ->
            Nothing


recordedMiniSectors :
    Snapshot.MiniSectorReading
    -> Maybe { states : Snapshot.CurrentMiniSectorStates, current : Maybe Lap.MiniSectorProgress }
recordedMiniSectors reading =
    case reading of
        Snapshot.Recorded recorded ->
            Just recorded

        Snapshot.NotRecorded ->
            Nothing


{-| Which state a segment is in, without the rating it carries -- for a test
about where on the lap the car is, which would otherwise have to restate every
time the lap holds.
-}
stateName : SegmentState -> String
stateName state =
    case state of
        NotEntered ->
            "NotEntered"

        InProgress progress ->
            "InProgress " ++ String.fromFloat progress

        Completed _ ->
            "Completed"


{-| A wider field, for what two cars cannot show: two of them sharing a class,
and one that never took to the track and so does not join it. Read at 7.000, as
the two-car fixture is, so the cars they share stand where they stand there.
-}
fieldWithTailenders : Snapshot
fieldWithTailenders =
    Race.fromCars { timeLimit = Instant.raceStart, index = fieldIndex } [ carOne, carTwo, carThree, nonStarter ]
        |> Snapshot.at { elapsed = Instant.fromDuration 7000 }


{-| Car 1's classmate, and a long way behind it: still on its opening lap at
7.000, where cars 1 and 2 are both on their second.
-}
carThree : Car
carThree =
    { metadata = metadataOf "3" (classOf "HYPERCAR")
    , startPosition = 3
    , laps = withRunningBests [ lapOf "3" 1 20000 20000 { s1 = 6000, s2 = 7000, s3 = 7000 } ]
    }


{-| A car from a circuit whose source data records mini-sectors, which the two
above are not from. Its one lap runs for 15.000 in fifteen even mini-sectors of
1.000 apiece, so the mini-sector a clock falls in is the clock divided by a
thousand, and how far through it is the remainder.
-}
leMansFieldAt : Duration -> Snapshot
leMansFieldAt elapsed =
    Race.fromCars { timeLimit = Instant.raceStart, index = leMansIndex } [ leMansCar ]
        |> Snapshot.at { elapsed = Instant.fromDuration elapsed }


leMansCar : Car
leMansCar =
    { metadata = metadataOf "7" (classOf "HYPERCAR")
    , startPosition = 1
    , laps =
        withRunningBests
            [ lapOf "7" 1 15000 15000 { s1 = 3000, s2 = 4000, s3 = 8000 }
                |> withEvenMiniSectors 1000
            ]
    }


{-| The same car, with one mini-sector's running total missing, as the source
data leaves one it has no total for. That total places its own mini-sector and
starts the next, so losing it loses both.
-}
leMansFieldMissing : String -> Duration -> Snapshot
leMansFieldMissing missing elapsed =
    Race.fromCars { timeLimit = Instant.raceStart, index = leMansIndex }
        [ { leMansCar | laps = List.map (withoutRunningTotalFor missing) leMansCar.laps } ]
        |> Snapshot.at { elapsed = Instant.fromDuration elapsed }


withoutRunningTotalFor : String -> Lap -> Lap
withoutRunningTotalFor missing lap =
    { lap
        | miniSectors =
            lap.miniSectors
                |> Maybe.map
                    (List.map
                        (\entry ->
                            if entry.name == missing then
                                { name = entry.name, value = { time = entry.value.time, elapsedInLap = Nothing, personalBest = entry.value.personalBest } }

                            else
                                entry
                        )
                    )
    }


{-| A car the source data did not time through some of its sectors, which it
leaves blank rather than at zero. Its one lap runs from the start to 6.000.
-}
fieldWithUntimedSectors : List Sector -> Duration -> Snapshot
fieldWithUntimedSectors untimed elapsed =
    Race.fromCars { timeLimit = Instant.raceStart, index = untimedSectorsIndex untimed } [ carWithoutSectorTimes untimed ]
        |> Snapshot.at { elapsed = Instant.fromDuration elapsed }


carWithoutSectorTimes : List Sector -> Car
carWithoutSectorTimes untimed =
    { metadata = metadataOf "5" (classOf "HYPERCAR")
    , startPosition = 1
    , laps =
        withRunningBests
            [ List.foldl withoutSectorTime
                (lapOf "5" 1 6000 6000 { s1 = 1000, s2 = 2000, s3 = 3000 })
                untimed
            ]
    }


withoutSectorTime : Sector -> Lap -> Lap
withoutSectorTime missing lap =
    { lap
        | sectors =
            Sector.map2
                (\sector times ->
                    if sector == missing then
                        { times | time = Nothing }

                    else
                        times
                )
                (Sector.initialize identity)
                lap.sectors
    }


{-| Give a lap the fifteen mini-sectors of Le Mans, each taking `each`, so the
nth of them in track order ends `n * each` into the lap.
-}
withEvenMiniSectors : Duration -> Lap -> Lap
withEvenMiniSectors each lap =
    { lap
        | miniSectors =
            List.indexedMap
                (\position name ->
                    { name = name
                    , value =
                        { time = Just each
                        , elapsedInLap = Just (each * (position + 1))
                        , personalBest = Nothing
                        }
                    }
                )
                miniSectorNames
                |> Just
    }


{-| Fill each lap's `best` in as the loader does: the least time the car had
turned up to and including that lap, so the lap in progress carries a record
that already counts its own time. Without it every fixture lap carries none, and
a test of what record a car held reads `Nothing` whatever the answer should be.
-}
withRunningBests : List Lap -> List Lap
withRunningBests laps =
    laps
        |> List.foldl
            (\lap ( standing, acc ) ->
                let
                    best =
                        case ( standing, lap.time ) of
                            ( Just held, Just time ) ->
                                Just (min held time)

                            ( Nothing, _ ) ->
                                lap.time

                            ( _, Nothing ) ->
                                standing
                in
                ( best, { lap | best = best } :: acc )
            )
            ( Nothing, [] )
        |> Tuple.second
        |> List.reverse


{-| A car that turned no lap at all -- which the loader cannot produce, since it
builds the entry list out of the lap records. Here to pin what `Snapshot` does
with one anyway: leaves it out of the field.
-}
nonStarter : Car
nonStarter =
    { metadata = metadataOf "4" (classOf "LMGT3")
    , startPosition = 4
    , laps = []
    }


carOne : Car
carOne =
    { metadata = metadataOf "1" (classOf "HYPERCAR")
    , startPosition = 1
    , laps =
        withRunningBests
            [ lapOf "1" 1 6000 6000 { s1 = 1000, s2 = 2000, s3 = 3000 }
            , lapOf "1" 2 6000 12000 { s1 = 1000, s2 = 2000, s3 = 3000 }
            ]
    }


{-| Car 1's classmate: its first lap ends at 6.500, half a second after car
1's, and the source data blanks S1 and S2 of the second lap it is on, which
car 1 is half a second further round.
-}
carBlanking : Car
carBlanking =
    { metadata = metadataOf "2" (classOf "HYPERCAR")
    , startPosition = 2
    , laps =
        withRunningBests
            [ lapOf "2" 1 6500 6500 { s1 = 1000, s2 = 2500, s3 = 3000 }
            , lapOf "2" 2 6000 12500 { s1 = 1000, s2 = 2500, s3 = 3000 }
                |> withoutSectorTime S1
                |> withoutSectorTime S2
            ]
    }


blankedChaserAt : Duration -> Snapshot
blankedChaserAt elapsed =
    Race.fromCars { timeLimit = Instant.raceStart, index = blankedChaserIndex } [ carOne, carBlanking ]
        |> Snapshot.at { elapsed = Instant.fromDuration elapsed }


blankedChaserIndex : Race.Index
blankedChaserIndex =
    { lapCompletions = ChangePoints.fromList [ ( Instant.fromDuration 6000, 1 ), ( Instant.fromDuration 6500, 2 ) ]
    , bestTimeChanges =
        { fastestLapTime = changes [ { at = 6000, car = "1", lap = 1, time = 6000 }, { at = 6500, car = "2", lap = 1, time = 6500 } ]
        , fastestSectors =
            { s1 = changes [ { at = 6000, car = "1", lap = 1, time = 1000 } ]
            , s2 = changes [ { at = 6000, car = "1", lap = 1, time = 2000 } ]
            , s3 = changes [ { at = 6000, car = "1", lap = 1, time = 3000 } ]
            }
        , fastestMiniSectors = []
        }
    , flagChanges = ChangePoints.empty
    }


carTwo : Car
carTwo =
    { metadata = metadataOf "2" (classOf "LMGT3")
    , startPosition = 2
    , laps =
        withRunningBests
            [ lapOf "2" 1 5000 5000 { s1 = 1500, s2 = 1500, s3 = 2000 }
            , lapOf "2" 2 4000 9000 { s1 = 1500, s2 = 1500, s3 = 1000 }
            ]
    }


classOf : String -> Class
classOf =
    Class.fromString FixtureClass.wec2025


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


{-| Sector times with no personal best against them, so a sector reads as
`Fastest` or as `Standard` and never as a personal best -- which is what keeps
the rating test about the race's record rather than the driver's own.
-}
lapOf : String -> Int -> Duration -> Duration -> { s1 : Duration, s2 : Duration, s3 : Duration } -> Lap
lapOf carNumber lapNumber time elapsed sectors =
    { empty
        | carNumber = carNumber
        , driver = driverNamed ("Driver " ++ carNumber)
        , lap = lapNumber
        , position = Just 1
        , time = Just time
        , elapsed = Instant.fromDuration elapsed
        , sectors =
            Sector.initialize
                (\sector ->
                    { time =
                        Just <|
                            case sector of
                                S1 ->
                                    sectors.s1

                                S2 ->
                                    sectors.s2

                                S3 ->
                                    sectors.s3
                    , personalBest = Nothing
                    }
                )
    }


empty : Lap
empty =
    TestLap.empty


{-| A race long enough that nothing here reads as over, held at a car of its own
so the field above is left to the orderings it is there for.
-}
statusOf : String -> Car -> Duration -> Maybe Status
statusOf carNumber car elapsed =
    Race.fromCars { timeLimit = Instant.fromDuration 60000, index = fieldIndex } [ car ]
        |> Snapshot.at { elapsed = Instant.fromDuration elapsed }
        |> carAt carNumber
        |> Maybe.map .status


{-| The lane the car is standing in, which the snapshot reads off the same laps
the status is read off.
-}
laneOf : String -> Car -> Duration -> Maybe Lane
laneOf carNumber car elapsed =
    Race.fromCars { timeLimit = Instant.fromDuration 60000, index = fieldIndex } [ car ]
        |> Snapshot.at { elapsed = Instant.fromDuration elapsed }
        |> carAt carNumber
        |> Maybe.andThen .inLane


{-| The two crossings of the lane, spelled as the clock spells them.
-}
crossings : Lane -> ( Duration, Duration )
crossings lane =
    ( Instant.toDuration lane.stop.enteredAt, Instant.toDuration lane.stop.exitedAt )


{-| One stop: in at the end of lap 1, away 3.000 into lap 2, and out on the road
again from lap 3.
-}
stopping : Car
stopping =
    stopperWith "9"
        [ pitLapOf "9" 1 10000 10000 Lap.EntryAtEnd
        , pitLapOf "9" 2 10000 20000 (Lap.ExitAtStart 3000)
        , pitLapOf "9" 3 10000 30000 Lap.NoCrossing
        ]


{-| The same stop, taken out by a second driver: the lap it came in on names the
first, the one it went out on the second.
-}
handingOver : Car
handingOver =
    stopperWith "9"
        [ pitLapOf "9" 1 10000 10000 Lap.EntryAtEnd
        , pitLapOf "9" 2 10000 20000 (Lap.ExitAtStart 3000) |> drivenBy "Mike CONWAY"
        , pitLapOf "9" 3 10000 30000 Lap.NoCrossing
        ]


{-| The same, except that lap 2 ends in the pit lane as well, so lap 3 is
another lap that begins with a stop.
-}
stoppingTwice : Car
stoppingTwice =
    stopperWith "12"
        [ pitLapOf "12" 1 10000 10000 Lap.EntryAtEnd
        , pitLapOf "12" 2 10000 20000 (Lap.ExitAndEntry 3000)
        , pitLapOf "12" 3 10000 30000 (Lap.ExitAtStart 4000)
        ]


{-| A car whose race ends on the lap it came back out on.
-}
retiringOnAnOutLap : Car
retiringOnAnOutLap =
    stopperWith "8"
        [ pitLapOf "8" 1 10000 10000 Lap.EntryAtEnd
        , pitLapOf "8" 2 10000 20000 (Lap.ExitAtStart 3000)
        ]


stopperWith : String -> List Lap -> Car
stopperWith carNumber laps =
    { metadata = metadataOf carNumber (classOf "HYPERCAR")
    , startPosition = 1
    , laps = laps
    }


pitLapOf : String -> Int -> Duration -> Duration -> Lap.Crossing -> Lap
pitLapOf carNumber lapNumber time elapsed pit =
    let
        base =
            lapOf carNumber lapNumber time elapsed { s1 = 1000, s2 = 2000, s3 = 3000 }
    in
    { base | crossing = pit }


drivenBy : String -> Lap -> Lap
drivenBy name lap =
    { lap | driver = driverNamed name }
