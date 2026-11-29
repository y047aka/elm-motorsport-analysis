module Motorsport.Analysis.CarLog exposing (Line, lines)

{-| One car's race, as the list of what has happened to it: what race control
announced about it, the stops it made, and the laps that improved its own best.

All three come off the car's laps, which are handed over whole with the clock
beside them rather than cut. The clock cuts the lines and not the laps.

A line says what happened, which lap it fell on, and how the time it names rates
against the records. How any of that is drawn belongs to the panel reading it.

@docs Line, lines

-}

import Motorsport.Duration as Duration
import Motorsport.Instant as Instant exposing (Instant)
import Motorsport.Lap as Lap exposing (Lap)
import Motorsport.Lap.Announcement as Announcement exposing (Announcement(..))
import Motorsport.Lap.Performance as Performance exposing (PerformanceLevel)
import Motorsport.Race.Car exposing (Car)


{-| One line of the Log: the moment, the lap the line is about, what to say
about it, and the rating that colours it.

`lap` is the lap the line is about: the one the moment fell on for a stop and for
an announcement, and the one that ran to the time for a best or a record.

-}
type alias Line =
    { at : Instant
    , lap : Int
    , label : String
    , level : PerformanceLevel
    }


{-| What has happened to the car by the clock, newest first.

A driver change tells no line: the runs name their own drivers, through
[`Race.Stint`](Motorsport-Race-Stint). Nor does the leader's stop, which is the
field's to tell: the car's own stop line already says when it stopped.

Where two lines share a moment the announcement is told first: the sort is stable,
and the announcements go in ahead of the stops and the bests.

-}
lines : { elapsed : Instant } -> Car -> List Line
lines clock car =
    let
        announcements =
            announcementsOf clock.elapsed car.laps

        records =
            recordTimes announcements

        bests =
            List.filterMap (personalBestLine records) car.laps

        told =
            List.filter (toldByOwnBest bests >> not) announcements
                |> List.filter (isTold << Tuple.second)
    in
    List.sortWith laterFirst
        (List.map announcementLine told
            ++ List.filterMap (stopLine car.laps) car.laps
            ++ bests
        )
        |> List.filter (\line -> Instant.compare line.at clock.elapsed /= GT)


{-| What was announced on the laps the clock has reached, newest first, each beside the lap it was announced on.
-}
announcementsOf : Instant -> List Lap -> List ( Lap, Announcement )
announcementsOf elapsed laps =
    Lap.completedLapsAt { elapsed = elapsed } laps
        |> List.concatMap (\lap -> List.map (Tuple.pair lap) lap.announced)
        |> List.reverse


isTold : Announcement -> Bool
isTold announcement =
    case announcement of
        DriverChange ->
            False

        LeaderInPit ->
            False

        _ ->
            True


{-| The moments race control announced one of the car's laps as the class's record.

A lap is rated as a record at the moment it took one, not at the moment the clock
stands on: a line about lap 14 reads as the record lap 14 took, whether or not a
later lap beat it.

-}
recordTimes : List ( Lap, Announcement ) -> List Instant
recordTimes =
    List.filter (Tuple.second >> (==) FastestLap) >> List.map (Tuple.first >> .elapsed)


{-| Whether the car's own laps tell the announcement: the lap that took the record
improved the car's best as well, so the announcement and that lap's line name one
instant and one time, and the lap's line is the one kept.
-}
toldByOwnBest : List Line -> ( Lap, Announcement ) -> Bool
toldByOwnBest bests ( lap, announcement ) =
    announcement == FastestLap && List.any (\best -> Instant.compare best.at lap.elapsed == EQ) bests


laterFirst : Line -> Line -> Order
laterFirst a b =
    Instant.compare b.at a.at


announcementLine : ( Lap, Announcement ) -> Line
announcementLine ( lap, announcement ) =
    case ( announcement, lap.time ) of
        ( FastestLap, Just time ) ->
            { at = lap.elapsed
            , lap = lap.lap
            , label = Duration.toString time
            , level = Performance.Fastest
            }

        _ ->
            { at = lap.elapsed
            , lap = lap.lap
            , label = Announcement.describe announcement
            , level = Performance.Standard
            }


{-| The stop whose out-lap the lap carried: said as the lap the car entered the
lane on.

A stop the car never came out of has no lane time to say, and is the `Retired`
event's to tell.

-}
stopLine : List Lap -> Lap -> Maybe Line
stopLine allLaps lap =
    Lap.pitStopOf lap
        |> Maybe.map
            (\stop ->
                { at = stop.enteredAt
                , lap = enteredOn allLaps lap stop.enteredAt
                , label = "Pit"
                , level = Performance.Standard
                }
            )


{-| The lap that ended where the lane was entered: the crossing into the lane is
the previous lap's finish line, which is the lap the crossing itself completes.
Where no lap had been completed yet, the lap number the stop sits behind is the
best the laps can say.
-}
enteredOn : List Lap -> Lap -> Instant -> Int
enteredOn allLaps pitLap crossedIn =
    Lap.findLastLapAt { elapsed = crossedIn } allLaps
        |> Maybe.map .lap
        |> Maybe.withDefault (pitLap.lap - 1)


{-| The laps that improved the car's own best. The feed carries the best running
to and including each lap, so a lap whose time is its `best` is one that improved
it.

A lap that took the race's record makes a line here and no event's line: it
improved the car's best on the way to taking the record, and the record is left to
this line, rated as the record.

-}
personalBestLine : List Instant -> Lap -> Maybe Line
personalBestLine records lap =
    case ( lap.time, lap.best ) of
        ( Just time, Just best ) ->
            if time == best then
                Just
                    { at = lap.elapsed
                    , lap = lap.lap
                    , label = Duration.toString time
                    , level =
                        if List.any (\record -> Instant.compare record lap.elapsed == EQ) records then
                            Performance.Fastest

                        else
                            Performance.PersonalBest
                    }

            else
                Nothing

        _ ->
            Nothing
