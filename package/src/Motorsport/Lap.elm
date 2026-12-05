module Motorsport.Lap exposing
    ( Lap
    , SectorTime, SectorTimes
    , MiniSectorTime
    , recorded
    , Crossing(..), isInLap, isRacingLap, pitEntryAt, laneTimeOf, pitExitAt, pitStopOf
    , Flag(..), atRacePace
    , compareAt
    , completedLapsAt, findLastLapAt, findCurrentLap
    , Segment, segments, sectorStart
    , SectorProgress, progressAt, currentSector
    , MiniSegment, MiniSectorProgress, miniSegments, currentMiniSector, miniSectorProgressAt, miniSectorStart
    , reachedAt, miniSectorReachedAt
    )

{-|

@docs Lap
@docs SectorTime, SectorTimes
@docs MiniSectorTime
@docs recorded
@docs Crossing, isInLap, isRacingLap, pitEntryAt, laneTimeOf, pitExitAt, pitStopOf
@docs Flag, atRacePace
@docs compareAt
@docs completedLapsAt, findLastLapAt, findCurrentLap


## Sectors as segments of the lap

@docs Segment, segments, sectorStart


## Where the car is on the lap

@docs SectorProgress, progressAt, currentSector
@docs MiniSegment, MiniSectorProgress, miniSegments, currentMiniSector, miniSectorProgressAt, miniSectorStart


## How much of the lap is behind the car

@docs reachedAt, miniSectorReachedAt

-}

import Compare exposing (Comparator)
import List.Extra
import Motorsport.Driver exposing (Driver)
import Motorsport.Duration exposing (Duration)
import Motorsport.Instant as Instant exposing (Instant)
import Motorsport.MiniSector exposing (MiniSectors)
import Motorsport.PitStop exposing (PitStop)
import Motorsport.Position exposing (Position)
import Motorsport.Sector as Sector exposing (BySector, Sector(..))


type alias Lap =
    { carNumber : String
    , driver : Driver
    , lap : Int
    , position : Maybe Position
    , time : Maybe Duration
    , best : Maybe Duration
    , sectors : SectorTimes
    , elapsed : Instant
    , crossing : Crossing
    , flag : Flag
    , miniSectors : Maybe (MiniSectors MiniSectorTime)
    }


{-| How long one sector of this lap took, next to the driver's best for that
sector up to and including this lap — the baseline a time is rated against.

Either can be missing: a sector the source data left blank has no time, and a
driver who has yet to complete one has no best for it.

-}
type alias SectorTime =
    { time : Maybe Duration
    , personalBest : Maybe Duration
    }


type alias SectorTimes =
    BySector SectorTime


{-| [`SectorTime`](#SectorTime) at the finer grain, with one addition:
`elapsedInLap` is how far into the lap this mini-sector ended, counted from the
line.

The sectors get by without it because [`segments`](#segments) adds their times
up, treating a blank as no time at all -- a liberty that is affordable across
three sectors and not across fifteen mini-sectors. Taking the running total from
the source instead places a mini-sector after a blank one exactly.

-}
type alias MiniSectorTime =
    { time : Maybe Duration
    , elapsedInLap : Maybe Duration
    , personalBest : Maybe Duration
    }


{-| A time as the source data spells it, where a zero stands for a time that was
not recorded rather than a very quick one.

For the loader to call on the way in, so that the zero stops at the boundary and
a `Lap` never carries one. Sector times arrive spelled as a blank cell and are
`Nothing` before they get here; a lap time is the one the CLI writes out as
`0.000` whether it was recorded or not.

    recorded 95365
    --> Just 95365

    recorded 0
    --> Nothing

-}
recorded : Duration -> Maybe Duration
recorded time =
    if time == 0 then
        Nothing

    else
        Just time


{-| Which end of the lap the car crossed the pit lane at.

The feed states the two ends of a stop on two different laps, and neither is a
lap the car drove. The lap that finished in the pit lane carries
`crossing_finish_line_in_pit` and has the pit entry in its final sector; the lap
the car came back out on carries `pit_time` and has the stop and the pit exit in
its first.

A car that came out and went straight back in finishes that lap in the pit lane
as well, which is `ExitAndEntry`.

This says where the feed left a stop's two ends, not what the stop was;
[`pitStopOf`](#pitStopOf) reads the stop itself -- a
[`PitStop`](Motorsport-PitStop) -- off the lap that timed it.

-}
type Crossing
    = NoCrossing
    | EntryAtEnd
    | ExitAtStart Duration
    | ExitAndEntry Duration


isInLap : Lap -> Bool
isInLap lap =
    case lap.crossing of
        EntryAtEnd ->
            True

        ExitAndEntry _ ->
            True

        ExitAtStart _ ->
            False

        NoCrossing ->
            False


{-| Whether the lap touched the pit lane at neither end -- not that it is a
representative one. A lap behind a safety car and a lap spent in traffic both
pass.

A reading of a car's pace wants [`atRacePace`](#atRacePace), which asks this too
and then asks the flag.

-}
isRacingLap : Lap -> Bool
isRacingLap lap =
    lap.crossing == NoCrossing


{-| Which flag the field was under as the lap crossed the line.

The five codes are the feed's -- `GF`, `FCY`, `SF`, `FF`, `RF` -- named as the
backend's `Motorsport.Wec.Flag` names them, and kept as the feed wrote them. The
timeline's own enum, [`Flag`](Motorsport-Flag#Flag), reads `SF` as `SafetyCar` and
has no state for `FF`; a lap needs all five, since it is the code at its own
line crossing that says what its time measured.

-}
type Flag
    = Green
    | FullCourseYellow
    | SlowZone
    | Finish
    | Red


{-| Whether this lap is a reading of how fast the car goes: driven the length of
the lap, and with nobody holding the field down.

A held lap is not one, and in some races there are a lot of them -- a third of the
laps of the 2025 Circuit of the Americas round crossed the line under a procedure
-- so a distribution that took them would describe the cautions and not the field.

`Finish` counts as pace. The residual is the race that comes home behind a
procedure, which leaves one held lap per car here: the flag at the line is all
this can see, and the fence of
[`LapTimeDistribution`](Motorsport-Chart-LapTimeDistribution) is what rules such a
lap out. It rules out the other thing this reading cannot see either -- a lap
begun behind a procedure and finished after the restart, which is flagged by
whichever flag was out at the line.

-}
atRacePace : Lap -> Bool
atRacePace lap =
    isRacingLap lap
        && (lap.flag == Green || lap.flag == Finish)


{-| When the car crossed the finish line in the pit lane, on its way into the
lane.

The feed splits a stop across two laps, and this is the crossing both halves of
the split name: the end of the lap that finished in the lane, and the start of
the lap that carries the lane's time. On an `ExitAndEntry` lap the entry is its
own stop's at the head; the crossing that ends the lap is the next stop's entry,
which that lap carries.

The car leaves the road some seconds before this and is timed back on it some
seconds after: the crossing is the lane timing the stop at its own end, the
earliest instant a stop has.

-}
pitEntryAt : Lap -> Maybe Instant
pitEntryAt lap =
    case lap.crossing of
        EntryAtEnd ->
            Just lap.elapsed

        ExitAtStart _ ->
            Just (lapStart lap)

        ExitAndEntry _ ->
            Just (lapStart lap)

        NoCrossing ->
            Nothing


{-| How long the car spent in the pit lane: from [`pitEntryAt`](#pitEntryAt) to
[`pitExitAt`](#pitExitAt).

The feed's `pit_time` is this lane time and not the time stood still in a box:
a car is timed crossing the two ends of the lane and nothing times the box, so
the stationary span sits inside this one and cannot be read out of it.

`Nothing` on the lap the car came in on: the lane is not timed until the car is
back out.

-}
laneTimeOf : Lap -> Maybe Duration
laneTimeOf lap =
    case lap.crossing of
        ExitAtStart duration ->
            Just duration

        ExitAndEntry duration ->
            Just duration

        EntryAtEnd ->
            Nothing

        NoCrossing ->
            Nothing


{-| When the car's lane time ended: back on the road and away down it.

Not when it drove away from its box -- the lane was still ahead of it there.
That is when the lap it drove away on has begun, rather than when that lap was
completed: the rest of it is a lap out on the road.

-}
pitExitAt : Lap -> Maybe Instant
pitExitAt lap =
    pitStopOf lap |> Maybe.map .exitedAt


{-| The stop this lap timed: the two crossings of the lane, and the lane's time
between them.

`Nothing` on the lap the car came in on and on every lap between stops -- only
the lap the car came back out on times a stop.

    import Motorsport.TestHelpers.Lap as TestLap

    pitStopOf TestLap.empty
    --> Nothing

-}
pitStopOf : Lap -> Maybe PitStop
pitStopOf lap =
    Maybe.map2
        (\enteredAt laneTime ->
            { enteredAt = enteredAt
            , exitedAt = Instant.add laneTime enteredAt
            , laneTime = laneTime
            }
        )
        (pitEntryAt lap)
        (laneTimeOf lap)


type alias Clock =
    { elapsed : Instant }


{-| Which of two laps is ahead on track, read at a moment of the race.

Every step runs backwards from the plain comparison: the car on the higher lap,
in the later sector, in the later mini-sector is the one in front. Where a
blank leaves one of the laps unplaceable, both laps fall back to the moment
each started the lap, which on the same lap number is the whole of the order:
the car that started earlier is the further round it.

-}
compareAt : Clock -> Comparator Lap
compareAt clock =
    Compare.concat
        [ Compare.reverse (Compare.by .lap)
        , compareLapsInSameLap clock
        ]


{-| The sector the car is driving at the given moment, where the lap's own
times say which: a sector is placed when both its boundaries are known, each
read from whichever end of the lap can say it -- the times ahead of it added
up from where the lap started, or the times behind it counted back from the
line the lap ends at. A blank therefore erases the boundaries it borders and
moves nothing else, which is what [`currentSegment`](#currentSegment), reading
only from the start, gets wrong.
-}
placedSector : Clock -> Lap -> Maybe ( Sector, Segment )
placedSector clock lap =
    let
        first =
            lapStart lap

        last =
            lap.elapsed

        s1 =
            (Sector.get S1 lap.sectors).time

        s2 =
            (Sector.get S2 lap.sectors).time

        s3 =
            (Sector.get S3 lap.sectors).time

        firstBoundary =
            case Maybe.map (\one -> Instant.add one first) s1 of
                Just one ->
                    Just one

                Nothing ->
                    Maybe.map3 (\time two three -> Instant.subtract (two + three) last) lap.time s2 s3

        secondBoundary =
            case Maybe.map2 (\one two -> Instant.add (one + two) first) s1 s2 of
                Just two ->
                    Just two

                Nothing ->
                    Maybe.map (\three -> Instant.subtract three last) s3
    in
    case ( firstBoundary, secondBoundary ) of
        ( Just one, Just two ) ->
            if Instant.compare clock.elapsed two /= LT then
                Just ( S3, { start = two, time = Instant.since { from = two, to = last } } )

            else if Instant.compare clock.elapsed one /= LT then
                Just ( S2, { start = one, time = Instant.since { from = one, to = two } } )

            else
                Just ( S1, { start = first, time = Instant.since { from = first, to = one } } )

        ( Nothing, Just two ) ->
            if Instant.compare clock.elapsed two /= LT then
                Just ( S3, { start = two, time = Instant.since { from = two, to = last } } )

            else
                Nothing

        ( Just one, Nothing ) ->
            if Instant.compare clock.elapsed one == LT then
                Just ( S1, { start = first, time = Instant.since { from = first, to = one } } )

            else
                Nothing

        ( Nothing, Nothing ) ->
            Nothing


compareLapsInSameLap : Clock -> Comparator Lap
compareLapsInSameLap clock a b =
    case ( placedSector clock a, placedSector clock b ) of
        ( Just ( sector_a, segment_a ), Just ( sector_b, segment_b ) ) ->
            case Compare.reverse Sector.compare sector_a sector_b of
                EQ ->
                    compareLapsInSameSector clock a b segment_a segment_b

                order ->
                    order

        _ ->
            Instant.compare (lapStart a) (lapStart b)


compareLapsInSameSector : Clock -> Lap -> Lap -> Segment -> Segment -> Order
compareLapsInSameSector clock a b segment_a segment_b =
    case ( a.miniSectors, b.miniSectors ) of
        ( Just _, Just _ ) ->
            case ( currentMiniSegment clock a, currentMiniSegment clock b ) of
                ( Just ms_a, Just ms_b ) ->
                    case Basics.compare ms_b.position ms_a.position of
                        EQ ->
                            Instant.compare (miniSectorStart ms_a.miniSector a) (miniSectorStart ms_b.miniSector b)

                        order ->
                            order

                ( Just _, Nothing ) ->
                    Instant.compare (lapStart a) (lapStart b)

                ( Nothing, Just _ ) ->
                    Instant.compare (lapStart a) (lapStart b)

                ( Nothing, Nothing ) ->
                    compareBySegmentStart segment_a segment_b

        _ ->
            compareBySegmentStart segment_a segment_b


{-| Same sector of the same lap, so whichever entered it first is ahead.
-}
compareBySegmentStart : Segment -> Segment -> Order
compareBySegmentStart segment_a segment_b =
    Instant.compare segment_a.start segment_b.start


completedLapsAt : Clock -> List { a | elapsed : Instant } -> List { a | elapsed : Instant }
completedLapsAt clock =
    List.filter (\lap -> Instant.compare lap.elapsed clock.elapsed /= GT)


imcompletedLapsAt : Clock -> List { a | elapsed : Instant } -> List { a | elapsed : Instant }
imcompletedLapsAt clock laps =
    let
        incompletedLaps =
            List.filter (\lap -> Instant.compare lap.elapsed clock.elapsed == GT) laps
    in
    case incompletedLaps of
        [] ->
            List.filterMap identity [ List.Extra.last laps ]

        _ ->
            incompletedLaps


findLastLapAt : Clock -> List { a | elapsed : Instant } -> Maybe { a | elapsed : Instant }
findLastLapAt clock =
    completedLapsAt clock >> List.Extra.last


findCurrentLap : Clock -> List { a | elapsed : Instant } -> Maybe { a | elapsed : Instant }
findCurrentLap clock =
    imcompletedLapsAt clock >> List.head



-- SECTOR


{-| One sector of one lap, as the stretch of race time the car spends in it.

Which sector it is belongs to the position in a
[`BySector`](Motorsport-Sector#BySector), not to the value.

-}
type alias Segment =
    { start : Instant
    , time : Duration
    }


{-| When the lap began.

Read off the lap's own end and duration, never the previous lap's, which may be
missing or not adjacent. A lap with no recorded time begins where it ends.

-}
lapStart : Lap -> Instant
lapStart lap =
    Instant.subtract (Maybe.withDefault 0 lap.time) lap.elapsed


{-| Cut a lap into its three sectors.

A sector with no recorded time is empty rather than absent, so the ones after it
still start where they should.

-}
segments : Lap -> BySector Segment
segments lap =
    let
        start =
            lapStart lap

        took sector =
            Maybe.withDefault 0 sector.time

        ( s1, s2, s3 ) =
            ( took lap.sectors.s1, took lap.sectors.s2, took lap.sectors.s3 )
    in
    { s1 = { start = start, time = s1 }
    , s2 = { start = Instant.add s1 start, time = s2 }
    , s3 = { start = Instant.add (s1 + s2) start, time = s3 }
    }


{-| Whether a moment of race time falls inside a segment. Half-open: the
instant a sector ends belongs to the next one.
-}
contains : Instant -> Segment -> Bool
contains raceElapsed segment =
    (Instant.compare raceElapsed segment.start /= LT)
        && (Instant.compare raceElapsed (Instant.add segment.time segment.start) == LT)


{-| The segment the car is driving at the given moment. Moments outside the lap
fall through to the final sector, which is what callers want for a lap that is
already over.
-}
currentSegment : Clock -> Lap -> ( Sector, Segment )
currentSegment clock lap =
    let
        lapSegments =
            segments lap
    in
    lapSegments
        |> Sector.toList
        |> List.Extra.find (\( _, segment ) -> contains clock.elapsed segment)
        |> Maybe.withDefault ( S3, lapSegments.s3 )


currentSector : Clock -> Lap -> Sector
currentSector clock lap =
    Tuple.first (currentSegment clock lap)


{-| How far around the lap the car is: which sector, and how far through it.

Not clamped: past the end of the lap gives more than 1 and before its start
gives a negative.
`time` is how long this lap takes over the whole sector.

-}
type alias SectorProgress =
    { sector : Sector
    , progress : Float
    , time : Duration
    }


{-| `Nothing` where the sector the car falls in has no recorded time: there is
nothing to measure how far through it the clock is.
-}
progressAt : Clock -> Lap -> Maybe SectorProgress
progressAt clock lap =
    let
        ( sector, segment ) =
            currentSegment clock lap
    in
    if segment.time <= 0 then
        Nothing

    else
        Just
            { sector = sector
            , progress = progressThrough clock segment
            , time = segment.time
            }


{-| How far through a segment a moment of race time is, as a fraction of it.

Bounded only by the segment it is given: between 0 and 1 for one the clock falls
inside, and whatever the arithmetic says for any other.

-}
progressThrough : Clock -> Segment -> Float
progressThrough clock segment =
    toFloat (Instant.since { from = segment.start, to = clock.elapsed }) / toFloat segment.time


{-| When a given sector of a given lap began — for asking about a sector the
car is not in, or a lap it is not on.
-}
sectorStart : Sector -> Lap -> Instant
sectorStart sector lap =
    (Sector.get sector (segments lap)).start


{-| One mini-sector of one lap the source data can place: its name, where it
stands among the lap's own mini-sectors, and the stretch of race time the car
spends in it. `position` is the list place, not a place on the circuit.
-}
type alias MiniSegment =
    { miniSector : String
    , position : Int
    , segment : Segment
    }


{-| Cut a lap into the mini-sectors the source data can place, in track order.

The counterpart of [`segments`](#segments), but built from the running totals
rather than by adding the times up -- see
[`MiniSectorTime`](#MiniSectorTime) for why.

The price is that a mini-sector whose running total is missing cannot be placed,
and neither can the one after it, whose start that total is. Such a mini-sector
is absent from the list rather than present and unplaceable.

-}
miniSegments : Lap -> List MiniSegment
miniSegments lap =
    case lap.miniSectors of
        Nothing ->
            []

        Just miniSectors ->
            let
                start =
                    lapStart lap

                step ( position, { name, value } ) ( placed, previousEnd ) =
                    let
                        end =
                            value.elapsedInLap
                    in
                    ( case ( previousEnd, end ) of
                        ( Just from, Just to ) ->
                            { miniSector = name, position = position, segment = { start = Instant.add from start, time = to - from } } :: placed

                        _ ->
                            placed
                    , end
                    )
            in
            List.foldl step ( [], Just 0 ) (List.indexedMap Tuple.pair miniSectors)
                |> Tuple.first
                |> List.reverse


{-| The mini-sector the car is driving at the given moment.

Unlike [`currentSegment`](#currentSegment) there is no falling through to the
last one: a clock past the end of the lap is in no mini-sector, and so is a
clock anywhere the source data could not place.

-}
currentMiniSegment : Clock -> Lap -> Maybe MiniSegment
currentMiniSegment clock lap =
    miniSegments lap
        |> List.Extra.find (\miniSegment -> contains clock.elapsed miniSegment.segment)


currentMiniSector : Clock -> Lap -> Maybe String
currentMiniSector clock lap =
    currentMiniSegment clock lap |> Maybe.map .miniSector


{-| The mini-sector counterpart of [`SectorProgress`](#SectorProgress), except
that the progress is between 0 and 1 by construction: there is only a
mini-sector here because the clock falls inside it.
-}
type alias MiniSectorProgress =
    { miniSector : String
    , position : Int
    , progress : Float
    , time : Duration
    }


miniSectorProgressAt : Clock -> Lap -> Maybe MiniSectorProgress
miniSectorProgressAt clock lap =
    currentMiniSegment clock lap
        |> Maybe.map
            (\miniSegment ->
                { miniSector = miniSegment.miniSector
                , position = miniSegment.position
                , progress = progressThrough clock miniSegment.segment
                , time = miniSegment.segment.time
                }
            )


{-| The counterpart of [`sectorStart`](#sectorStart).

A mini-sector the source data cannot place begins where the lap does, which is
what the running-order tie-break wants: two cars it cannot tell apart are left
to whatever the comparison behind it says.

-}
miniSectorStart : String -> Lap -> Instant
miniSectorStart mini lap =
    miniSegments lap
        |> List.Extra.find (\candidate -> candidate.miniSector == mini)
        |> Maybe.map (.segment >> .start)
        |> Maybe.withDefault (lapStart lap)



-- HOW MUCH OF THE LAP IS BEHIND THE CAR


{-| The last sector the clock has entered: the one it falls inside, or the one
before a stretch the lap cannot place it in.

Capped at 1, unlike [`progressAt`](#progressAt): a sector the car has left reads
as behind it rather than as a progress past the end of it. `Nothing` where the
lap places no sector behind the clock at all.

-}
reachedAt : Clock -> Lap -> Maybe SectorProgress
reachedAt clock lap =
    segments lap
        |> Sector.toList
        |> List.filter (\( _, segment ) -> entered clock segment)
        |> List.Extra.last
        |> Maybe.map
            (\( sector, segment ) ->
                { sector = sector, progress = min 1 (progressThrough clock segment), time = segment.time }
            )


{-| The mini-sector counterpart of [`reachedAt`](#reachedAt).
-}
miniSectorReachedAt : Clock -> Lap -> Maybe MiniSectorProgress
miniSectorReachedAt clock lap =
    miniSegments lap
        |> List.filter (\miniSegment -> entered clock miniSegment.segment)
        |> List.Extra.last
        |> Maybe.map
            (\miniSegment ->
                { miniSector = miniSegment.miniSector
                , position = miniSegment.position
                , progress = min 1 (progressThrough clock miniSegment.segment)
                , time = miniSegment.segment.time
                }
            )


{-| Whether the clock has reached the start of a stretch the lap can place. A
stretch with no time is not one the lap can put the car behind:
[`segments`](#segments) gives an untimed sector no length, so it would otherwise
read as entered and left at the instant the one before it ended.
-}
entered : Clock -> Segment -> Bool
entered clock segment =
    segment.time > 0 && Instant.compare segment.start clock.elapsed /= GT
