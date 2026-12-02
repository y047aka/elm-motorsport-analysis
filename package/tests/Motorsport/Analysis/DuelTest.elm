module Motorsport.Analysis.DuelTest exposing (suite)

import Expect
import Internal.ChangePoints as ChangePoints
import Motorsport.Analysis.Duel as Duel exposing (Trend(..))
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
import Test exposing (Test, describe, test)


suite : Test
suite =
    describe "Motorsport.Analysis.Duel"
        [ describe "two cars as a duel"
            [ test "the car running further up is the one ahead, whichever is handed first" <|
                \_ ->
                    let
                        snapshot =
                            twoCars { elapsed = 850000, gapAt = always 800, alter = identity }
                    in
                    List.map (duelOf snapshot) [ ( "1", "2" ), ( "2", "1" ) ]
                        |> Expect.equal [ Just ( "1", "2", 800 ), Just ( "1", "2", 800 ) ]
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


{-| Hypercar 2 behind Hypercar 1 at `gapAt` each lap's line, read over all eight laps, with `alter` applied to car 2's laps.
-}
trendOver : (Int -> Duration) -> (Lap -> Lap) -> Maybe Trend
trendOver =
    trendOverRange { first = 1, last = 8 }


trendOverRange : { first : Int, last : Int } -> (Int -> Duration) -> (Lap -> Lap) -> Maybe Trend
trendOverRange range gapAt alter =
    let
        snapshot =
            twoCars { elapsed = 850000, gapAt = gapAt, alter = alter }
    in
    Maybe.map2 (\ahead behind -> { ahead = ahead, behind = behind, gap = 0 })
        (Snapshot.get "1" snapshot)
        (Snapshot.get "2" snapshot)
        |> Maybe.andThen (Duel.trend range (Snapshot.lapHistory snapshot))



-- FIXTURE


{-| Hypercars 1 and 2 over eight laps of 100.000, car 2 crossing each lap's line `gapAt` after car 1, with `alter` applied to car 2's laps, read at `elapsed`.
-}
twoCars : { elapsed : Duration, gapAt : Int -> Duration, alter : Lap -> Lap } -> Snapshot
twoCars { elapsed, gapAt, alter } =
    let
        carOf carNumber offsetAt =
            { metadata = metadataOf carNumber (classOf "HYPERCAR")
            , startPosition = 1
            , laps = List.range 1 8 |> List.map (\lapNumber -> lapOf carNumber lapNumber (lapNumber * 100000 + offsetAt lapNumber))
            }
    in
    Race.fromCars { timeLimit = Instant.fromDuration 10000000, index = noIndex }
        [ carOf "1" (always 0)
        , carOf "2" gapAt |> (\car -> { car | laps = List.map alter car.laps })
        ]
        |> Snapshot.at { elapsed = Instant.fromDuration elapsed }


{-| `Duel.between` over the two cars of `twoCars`, handed in the order named, as the car numbers ahead and behind and the gap.
-}
duelOf : Snapshot -> ( String, String ) -> Maybe ( String, String, Duration )
duelOf snapshot ( one, other ) =
    Maybe.map2 (\a b -> Duel.between a b snapshot) (Snapshot.get one snapshot) (Snapshot.get other snapshot)
        |> Maybe.andThen identity
        |> Maybe.map (\duel -> ( duel.ahead.metadata.carNumber, duel.behind.metadata.carNumber, duel.gap ))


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
