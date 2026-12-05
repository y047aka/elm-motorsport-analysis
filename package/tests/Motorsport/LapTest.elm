module Motorsport.LapTest exposing (tests)

import Expect
import Motorsport.Instant as Instant exposing (Instant)
import Motorsport.Lap as Lap exposing (Lap)
import Motorsport.Sector as Sector exposing (Sector(..))
import Motorsport.TestHelpers.Lap as TestLap
import Test exposing (..)


{-| A lap running from 4.000 to 10.000, split 1.000 / 2.000 / 3.000.
-}
lap : Lap
lap =
    { empty
        | time = Just 6000
        , elapsed = instant 10000
        , sectors =
            { s1 = { time = Just 1000, personalBest = Nothing }
            , s2 = { time = Just 2000, personalBest = Nothing }
            , s3 = { time = Just 3000, personalBest = Nothing }
            }
    }


{-| The fifteen names the fixture's lap is split by, in track order.
-}
names : List String
names =
    [ "SCL2", "Z4", "IP1", "Z12", "SCLC", "A7-1", "IP2", "A8-1", "SCLB", "PORIN", "POROUT", "PITREF", "SCL1", "FORDOUT", "FL" ]


{-| The same lap, with fifteen even mini-sectors of 400 covering its 6.000.

Their running totals are what places them, so the nth in track order ends
`n * 400` into the lap; `time` is filled in to match, and nothing reads it.

-}
lapWithMiniSectors : Lap
lapWithMiniSectors =
    { lap
        | miniSectors =
            Just
                (List.indexedMap
                    (\position name ->
                        { name = name
                        , value =
                            { time = Just 400
                            , elapsedInLap = Just (400 * (position + 1))
                            , personalBest = Nothing
                            }
                        }
                    )
                    names
                )
    }


{-| The same lap with one mini-sector's running total missing, as the source
data occasionally leaves it.
-}
withoutRunningTotalFor : String -> Lap
withoutRunningTotalFor missing =
    { lapWithMiniSectors
        | miniSectors =
            lapWithMiniSectors.miniSectors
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


empty : Lap
empty =
    TestLap.empty


{-| The fixtures are written in plain milliseconds and lifted to
[`Instant`](Motorsport-Instant) here, so the numbers stay readable.
-}
instant : Int -> Instant
instant =
    Instant.fromDuration


tests : Test
tests =
    describe "Motorsport.Lap"
        [ describe "the pit lane"
            [ test "a lap that touched it at either end is not a lap the car drove" <|
                \_ ->
                    [ Lap.NoCrossing, Lap.EntryAtEnd, Lap.ExitAtStart 63000, Lap.ExitAndEntry 63000 ]
                        |> List.map (\crossing -> Lap.isRacingLap { empty | crossing = crossing })
                        |> Expect.equal [ True, False, False, False ]
            , test "a run ends on the lap the car came in on, whichever way it got there" <|
                \_ ->
                    [ Lap.NoCrossing, Lap.EntryAtEnd, Lap.ExitAtStart 63000, Lap.ExitAndEntry 63000 ]
                        |> List.map (\crossing -> Lap.isInLap { empty | crossing = crossing })
                        |> Expect.equal [ False, True, False, True ]
            , test "the lane is timed on the lap the car came back out on, never the one it came in on" <|
                \_ ->
                    [ Lap.NoCrossing, Lap.EntryAtEnd, Lap.ExitAtStart 63000, Lap.ExitAndEntry 63000 ]
                        |> List.map (\crossing -> Lap.laneTimeOf { empty | crossing = crossing })
                        |> Expect.equal [ Nothing, Nothing, Just 63000, Just 63000 ]
            , test "both halves of the split name the same crossing as the entry" <|
                \_ ->
                    let
                        cameIn =
                            { lap | crossing = Lap.EntryAtEnd }

                        cameOut =
                            { lap | lap = 2, elapsed = instant 16000, crossing = Lap.ExitAtStart 63000 }
                    in
                    Expect.equal (Lap.pitEntryAt cameOut) (Lap.pitEntryAt cameIn)
            , test "the lap carrying the lane time enters at its own head" <|
                \_ ->
                    [ Lap.NoCrossing, Lap.EntryAtEnd, Lap.ExitAtStart 63000, Lap.ExitAndEntry 63000 ]
                        |> List.map (\crossing -> Lap.pitEntryAt { lap | crossing = crossing })
                        |> Expect.equal [ Nothing, Just (instant 10000), Just (instant 4000), Just (instant 4000) ]
            , test "the lane time runs from the entry crossing to back on the road" <|
                \_ ->
                    Lap.pitExitAt { lap | crossing = Lap.ExitAtStart 46857 }
                        |> Expect.equal (Just (instant 50857))
            , test "the stop is the two crossings of the lane read together" <|
                \_ ->
                    Lap.pitStopOf { lap | crossing = Lap.ExitAndEntry 46857 }
                        |> Expect.equal
                            (Just
                                { enteredAt = instant 4000
                                , exitedAt = instant 50857
                                , laneTime = 46857
                                }
                            )
            ]
        , describe "the flag a lap is read under"
            [ test "only a flag that lets the field go leaves a reading of pace" <|
                -- The chequered flag is the odd one of the five: a procedure
                -- holds the field to a posted time, a finish does not.
                \_ ->
                    [ Lap.Green, Lap.FullCourseYellow, Lap.SlowZone, Lap.Finish, Lap.Red ]
                        |> List.map (\flag -> Lap.atRacePace { empty | flag = flag })
                        |> Expect.equal [ True, False, False, True, False ]
            , test "a lap the pit lane took is no one's pace whatever the flag was" <|
                \_ ->
                    Lap.atRacePace { empty | crossing = Lap.EntryAtEnd }
                        |> Expect.equal False
            ]
        , describe "segments"
            [ test "starts each sector where the one before it ended" <|
                \_ ->
                    Lap.segments lap
                        |> Sector.values
                        |> List.map .start
                        |> Expect.equal [ instant 4000, instant 5000, instant 7000 ]
            , test "measures the first sector from the start of the lap, not the previous lap record" <|
                \_ ->
                    (Lap.segments lap).s1.start
                        |> Expect.equal (Instant.subtract 6000 lap.elapsed)
            , test "ends the last sector where the lap ended" <|
                \_ ->
                    (Lap.segments lap).s3
                        |> (\segment -> Instant.add segment.time segment.start)
                        |> Expect.equal lap.elapsed
            ]
        , describe "progressAt"
            [ test "measures how far through the current sector the moment is" <|
                \_ ->
                    [ 4000, 4500, 5000, 8500 ]
                        |> List.map (\elapsed -> Lap.progressAt { elapsed = instant elapsed } lap)
                        |> Expect.equal
                            [ Just { sector = S1, progress = 0, time = 1000 }
                            , Just { sector = S1, progress = 0.5, time = 1000 }
                            , Just { sector = S2, progress = 0, time = 2000 }
                            , Just { sector = S3, progress = 0.5, time = 3000 }
                            ]
            , test "reports past the end of a lap that is already over, rather than capping" <|
                \_ ->
                    Lap.progressAt { elapsed = instant 11500 } lap
                        |> Maybe.map .progress
                        |> Maybe.withDefault 0
                        |> Expect.greaterThan 1
            , test "places no car on a lap whose sectors the source data left without times" <|
                \_ ->
                    Lap.progressAt { elapsed = instant 5000 } { lap | sectors = empty.sectors }
                        |> Expect.equal Nothing
            ]
        , describe "currentSector"
            [ test "picks the sector holding the moment, and hands over on the boundary" <|
                \_ ->
                    [ 4000, 4999, 5000, 6999, 7000, 9999 ]
                        |> List.map (\elapsed -> Lap.currentSector { elapsed = instant elapsed } lap)
                        |> Expect.equal [ S1, S1, S2, S2, S3, S3 ]
            , test "falls through to the last sector once the lap is over" <|
                \_ ->
                    Lap.currentSector { elapsed = instant 10000 } lap
                        |> Expect.equal S3
            , test "falls through to the last sector before the lap has begun" <|
                \_ ->
                    Lap.currentSector { elapsed = instant 3999 } lap
                        |> Expect.equal S3
            , test "agrees with sectorStart, where progress is zero" <|
                \_ ->
                    Sector.all
                        |> List.map (\sector -> Lap.sectorStart sector lap)
                        |> List.map (\start -> Lap.progressAt { elapsed = start } lap)
                        |> Expect.equal
                            [ Just { sector = S1, progress = 0, time = 1000 }
                            , Just { sector = S2, progress = 0, time = 2000 }
                            , Just { sector = S3, progress = 0, time = 3000 }
                            ]
            ]
        , describe "miniSegments"
            [ test "starts the first at the line and each of the rest where the one before ended" <|
                \_ ->
                    Lap.miniSegments lapWithMiniSectors
                        |> List.map (.segment >> .start)
                        |> List.take 4
                        |> Expect.equal [ instant 4000, instant 4400, instant 4800, instant 5200 ]
            , test "takes each one's length from the running totals, not from its own time" <|
                \_ ->
                    -- Every mini-sector of the fixture ends 400 after the one
                    -- before it, so each is 400 long.
                    Lap.miniSegments lapWithMiniSectors
                        |> List.map (.segment >> .time)
                        |> Expect.equal (List.repeat 15 400)
            , test "ends the last one where the lap ended" <|
                \_ ->
                    Lap.miniSegments lapWithMiniSectors
                        |> List.reverse
                        |> List.head
                        |> Maybe.map (\mini -> Instant.add mini.segment.time mini.segment.start)
                        |> Expect.equal (Just lapWithMiniSectors.elapsed)
            , test "drops the one whose running total is missing, and the one after it" <|
                \_ ->
                    -- IP1's total is what places IP1 and starts Z12, so losing
                    -- it loses both. The rest are placed as before.
                    Lap.miniSegments (withoutRunningTotalFor "IP1")
                        |> List.map .miniSector
                        |> Expect.equal (List.filter (\name -> name /= "IP1" && name /= "Z12") names)
            , test "places the ones after a gap exactly where they were" <|
                \_ ->
                    Lap.miniSegments (withoutRunningTotalFor "IP1")
                        |> List.filter (\mini -> mini.miniSector == "SCLC")
                        |> Expect.equal
                            (List.filter (\mini -> mini.miniSector == "SCLC")
                                (Lap.miniSegments lapWithMiniSectors)
                            )
            , test "a lap from a circuit that records none has none" <|
                \_ ->
                    Lap.miniSegments lap
                        |> Expect.equal []
            ]
        , describe "miniSectorProgressAt"
            [ test "measures how far through the current mini-sector the moment is" <|
                \_ ->
                    -- Z4 runs 4.400 to 4.800.
                    Lap.miniSectorProgressAt { elapsed = instant 4600 } lapWithMiniSectors
                        |> Expect.equal (Just { miniSector = "Z4", position = 1, progress = 0.5, time = 400 })
            , test "reports no mini-sector at all once the lap is over, rather than the last one" <|
                \_ ->
                    Lap.miniSectorProgressAt { elapsed = instant 10000 } lapWithMiniSectors
                        |> Expect.equal Nothing
            , test "reports none inside a stretch the running totals could not place" <|
                \_ ->
                    -- 5.000 falls in IP1, which `withoutRunningTotalFor` loses.
                    Lap.miniSectorProgressAt { elapsed = instant 5000 } (withoutRunningTotalFor "IP1")
                        |> Expect.equal Nothing
            , test "agrees with miniSectorStart, where progress is zero" <|
                \_ ->
                    names
                        |> List.map (\mini -> Lap.miniSectorStart mini lapWithMiniSectors)
                        |> List.map
                            (\start ->
                                Lap.miniSectorProgressAt { elapsed = start } lapWithMiniSectors
                                    |> Maybe.map .progress
                            )
                        |> Expect.equal (List.repeat 15 (Just 0))
            ]
        , describe "compareAt"
            -- LT is "ahead", so that sorting with it puts the leader first.
            [ test "the car on the higher lap is ahead, even when it is behind on track" <|
                \_ ->
                    -- The car a lap up is the further back of the two around
                    -- the lap at this moment, and still ahead.
                    Lap.compareAt { elapsed = instant 6500 }
                        { lapStartingLate | lap = 5 }
                        { lap | lap = 4 }
                        |> Expect.equal LT
            , test "on the same lap, the car in the later sector is ahead" <|
                \_ ->
                    -- At 6.500 `lap` is in S2 (5.000-7.000) and
                    -- `lapStartingLate` is still in S1 (6.000-7.000).
                    Lap.compareAt { elapsed = instant 6500 } lap lapStartingLate
                        |> Expect.equal LT
            , test "in the same sector, the car that entered it first is ahead" <|
                \_ ->
                    -- At 4.800 both are in S1: `lap` entered at 4.000,
                    -- `lapStartingHalfLate` at 4.500.
                    Lap.compareAt { elapsed = instant 4800 } lap lapStartingHalfLate
                        |> Expect.equal LT
            , test "a car blanking the sectors ahead of it does not outrank the car ahead" <|
                \_ ->
                    -- At 6.500 `lap` is 2.500 into its lap and the blanked
                    -- `lapStartingHalfLate` 2.000 into the same lap, so `lap`
                    -- is ahead. The blanks would slide the blanked lap's S3
                    -- back to its start, which would read that car as being in
                    -- the last sector of the lap.
                    Lap.compareAt { elapsed = instant 6500 } lap (blankingS1AndS2 lapStartingHalfLate)
                        |> Expect.equal LT
            , test "a car blanking its sectors still keeps the place it started the lap in" <|
                \_ ->
                    -- The blanked `lap` started its lap at 4.000 and
                    -- `lapStartingHalfLate` at 4.500, so at 6.500 the blanked
                    -- car is the further round the lap and ahead.
                    Lap.compareAt { elapsed = instant 6500 } (blankingS1AndS2 lap) lapStartingHalfLate
                        |> Expect.equal LT
            , test "two cars blanking their sectors are ordered by when they started the lap" <|
                \_ ->
                    Lap.compareAt { elapsed = instant 6500 }
                        (blankingS1AndS2 lap)
                        (blankingS1AndS2 lapStartingLate)
                        |> Expect.equal LT
            , test "the last sector is placed against the line the lap ends at, blanked sectors and all" <|
                \_ ->
                    -- `blankedLate` ends its lap at 12.100 and its S3 of 4.000
                    -- occupies the last 4.000 of it, so it is in S3 from 8.100
                    -- however blank its S1 and S2 are. `lapStartingLate` entered
                    -- its S2 at 7.000 and is still in it at 8.500, so the
                    -- blanked car is the one ahead -- and it started its lap
                    -- later besides.
                    Lap.compareAt { elapsed = instant 8500 } blankedLate lapStartingLate
                        |> Expect.equal LT
            , test "a blanked car before the line its last sector starts at is placed by the lap it started" <|
                \_ ->
                    -- The blanked `lapStartingHalfLate` turns into its S3 at
                    -- 7.500, so at 6.500 nothing places it and the moments the
                    -- laps started decide: `lap` is in its S2 and ahead, the
                    -- blanked car behind -- where reading its S3 from the lap
                    -- start would have put it in front of everything.
                    Lap.compareAt { elapsed = instant 6500 } (blankingS1AndS2 lapStartingHalfLate) lap
                        |> Expect.equal GT
            , test "two cars running the same lap identically are level" <|
                \_ ->
                    Lap.compareAt { elapsed = instant 6500 } lap lap
                        |> Expect.equal EQ
            ]
        ]


{-| The same lap, run two seconds later: S1 runs 6.000 to 7.000.
-}
lapStartingLate : Lap
lapStartingLate =
    { lap | elapsed = instant 12000 }


{-| The same lap, run half a second later: S1 runs 4.500 to 5.500.
-}
lapStartingHalfLate : Lap
lapStartingHalfLate =
    { lap | elapsed = instant 10500 }


{-| The same lap with the S1 and S2 times blanked, as the source data
occasionally leaves them.
-}
blankingS1AndS2 : Lap -> Lap
blankingS1AndS2 blanked =
    { blanked
        | sectors =
            { s1 = { time = Nothing, personalBest = Nothing }
            , s2 = { time = Nothing, personalBest = Nothing }
            , s3 = blanked.sectors.s3
            }
    }


{-| The lap of a car that blanked S1 and S2 and started its lap at 6.100,
keeping an S3 of 4.000: that S3 occupies 8.100 to 12.100, which is where the
line the lap ends at puts it whatever the blanks say.
-}
blankedLate : Lap
blankedLate =
    { lap
        | elapsed = instant 12100
        , sectors =
            { s1 = { time = Nothing, personalBest = Nothing }
            , s2 = { time = Nothing, personalBest = Nothing }
            , s3 = { time = Just 4000, personalBest = Nothing }
            }
    }
