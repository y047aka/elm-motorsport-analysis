module Motorsport.Analysis.CarLog exposing (Line, lines)

{-| One car's race, as the list of what has happened to it: the stops it made, the laps that improved its own best, and how its race ended.

All three come off the car's laps, which are handed over whole with the clock beside them rather than cut.
The clock cuts the lines and not the laps.

A line says what happened, which lap it fell on, and how the time it names rates
against the records. How any of that is drawn belongs to the panel reading it.

@docs Line, lines

-}

import List.Extra
import Motorsport.Duration as Duration exposing (Duration)
import Motorsport.Instant as Instant exposing (Instant)
import Motorsport.Lap as Lap exposing (Lap)
import Motorsport.Lap.Performance as Performance exposing (PerformanceLevel)
import Motorsport.Race as Race exposing (Race)
import Motorsport.Race.Car exposing (Car)
import Motorsport.Status as Status


{-| One line of the Log: the moment, the lap the line is about, what to say
about it, and the rating that colours it.

`lap` is the lap the line is about: the one the moment fell on for a stop and for the end of the car's race, and the one that ran to the time for a best or a record.

-}
type alias Line =
    { at : Instant
    , lap : Int
    , label : String
    , level : PerformanceLevel
    }


{-| What has happened to the car by the clock, newest first.

Where two lines share a moment the end of the race is told first: the sort is stable, and it goes in ahead of the stops and the bests.

-}
lines : { elapsed : Instant } -> Race -> Car -> List Line
lines clock race car =
    let
        improvements =
            List.filter improvedOwnBest car.laps

        records =
            classRecords (List.filter (\other -> other.metadata.class == car.metadata.class) race.cars) improvements
    in
    List.sortWith laterFirst
        (List.filterMap (endLine race car) (List.Extra.last car.laps |> Maybe.map List.singleton |> Maybe.withDefault [])
            ++ List.filterMap (stopLine car.laps) car.laps
            ++ List.filterMap (personalBestLine records) improvements
        )
        |> List.filter (\line -> Instant.compare line.at clock.elapsed /= GT)


laterFirst : Line -> Line -> Order
laterFirst a b =
    Instant.compare b.at a.at


{-| The car's last crossing, told as the race's end for it: `Race.statusAt` tells a car that retired from one that took the flag.
-}
endLine : Race -> Car -> Lap -> Maybe Line
endLine race car final =
    let
        ended label =
            Just { at = final.elapsed, lap = final.lap, label = label, level = Performance.Standard }
    in
    case Race.statusAt { elapsed = final.elapsed } car race of
        Status.Retired ->
            ended "Retired"

        Status.Checkered ->
            ended "Finished"

        _ ->
            Nothing


{-| The stop whose out-lap the lap carried: said as the lap the car entered the
lane on.

A stop the car never came out of has no lane time to say, and is the end of the car's race to tell.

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


{-| The feed carries the best running to and including each lap, so a lap whose time is its `best` is one that improved it.
-}
improvedOwnBest : Lap -> Bool
improvedOwnBest lap =
    case ( lap.time, lap.best ) of
        ( Just time, Just best ) ->
            time == best

        _ ->
            False


personalBestLine : List Instant -> Lap -> Maybe Line
personalBestLine records lap =
    lap.time
        |> Maybe.map
            (\time ->
                { at = lap.elapsed
                , lap = lap.lap
                , label = Duration.toString time
                , level =
                    if List.any (\record -> Instant.compare record lap.elapsed == EQ) records then
                        Performance.Fastest

                    else
                        Performance.PersonalBest
                }
            )


{-| The moments one of the candidate laps was faster than any lap its class had completed before it.

A lap is rated as a record at the moment it took one, not at the moment the clock stands on: a line about lap 14 reads as the record lap 14 took, whether or not a later lap beat it.
A record is always the car's own best as well, so only the laps that improved it are candidates.

Lap 1 is no record, as it is none in the summary's `index.bestTimeChanges`: its first sector runs from the grid, a shorter stretch than any later lap's.
A time equal to one already set takes nothing.

The candidates must be in the order the car ran them: each classmate's laps are walked forward once, and a candidate out of order is weighed against laps already passed.

-}
classRecords : List Car -> List Lap -> List Instant
classRecords classmates candidates =
    let
        step candidate ( standings, records ) =
            let
                advanced =
                    List.map (advanceTo candidate.elapsed) standings

                standing =
                    List.filterMap .fastest advanced |> List.minimum
            in
            ( advanced
            , case ( candidate.time, standing ) of
                ( Just _, Nothing ) ->
                    candidate.elapsed :: records

                ( Just time, Just fastest ) ->
                    if time < fastest then
                        candidate.elapsed :: records

                    else
                        records

                ( Nothing, _ ) ->
                    records
            )
    in
    List.foldl step
        ( List.map (\other -> { rest = List.filter counts other.laps, fastest = Nothing }) classmates, [] )
        (List.filter counts candidates)
        |> Tuple.second


counts : Lap -> Bool
counts lap =
    lap.lap > 1 && lap.time /= Nothing


{-| A classmate's fastest lap completed before the instant, carried forward with the laps not yet passed.
-}
advanceTo : Instant -> { rest : List Lap, fastest : Maybe Duration } -> { rest : List Lap, fastest : Maybe Duration }
advanceTo elapsed standing =
    case standing.rest of
        lap :: later ->
            if Instant.compare lap.elapsed elapsed == LT then
                advanceTo elapsed
                    { rest = later
                    , fastest =
                        case ( standing.fastest, lap.time ) of
                            ( Just fastest, Just time ) ->
                                Just (min fastest time)

                            ( Nothing, time ) ->
                                time

                            ( fastest, Nothing ) ->
                                fastest
                    }

            else
                standing

        [] ->
            standing
