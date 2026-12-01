module Motorsport.Analysis.Battles exposing
    ( Battle, Duel
    , among
    , cars, tightest
    , Trend(..), trend, trendLaps
    )

{-| Where the field is fighting: the cars of a class running close enough behind a class-mate to be racing it rather than following it.

A pair of class-mates is fighting where the one behind has been close for two laps, or is close and coming closer: see [`among`](#among).
A battle is a run of class-mates each fighting the one ahead, so three cars nose to tail are one battle and not two.
Only class-mates count: a car of another class close up the road is traffic, not a rival, and a class-mate laps ahead or behind is being lapped, not fought.

@docs Battle, Duel
@docs among
@docs cars, tightest
@docs Trend, trend, trendLaps

-}

import Dict
import Motorsport.Class exposing (Class)
import Motorsport.Duration exposing (Duration)
import Motorsport.Instant as Instant
import Motorsport.Lap as Lap
import Motorsport.LapRange as LapRange exposing (LapRange)
import Motorsport.Race.LapHistory as LapHistory exposing (LapHistory)
import Motorsport.Race.Snapshot as Snapshot exposing (CarAt, Snapshot)
import Motorsport.Simulation.Pace.Catch as Catch
import Motorsport.Status as Status
import NonEmpty exposing (NonEmpty(..))


{-| Two class-mates running one behind the other, and the time between them on the road.
-}
type alias Duel =
    { ahead : CarAt
    , behind : CarAt
    , gap : Duration
    }


{-| The cars of one battle, as the duels between each and the one behind it, from the front.
-}
type alias Battle =
    { class : Class
    , duels : NonEmpty Duel
    }


{-| Every battle the field holds at this moment, the closest first.

The car behind is fighting the car ahead where it is within `reach` of it on the road now, and either it has crossed the line within `held.within` of it on each of the last `held.laps` laps it finished, or it is within `approach.to` now or, closing as it has been over [`trendLaps`](#trendLaps), would be inside `approach.laps` ([`Catch.reaches`](Motorsport-Simulation-Pace-Catch#reaches)) -- which takes in a car that would be past.

A car in the pit lane, or one whose race is over, is out of any battle, and the cars either side of it are not fighting each other through it.
A gap is the road between two cars as [`Snapshot.gapBetween`](Motorsport-Race-Snapshot#gapBetween) adds it up, so where it cannot be added up there is no battle.

-}
among : Snapshot -> List Battle
among snapshot =
    Snapshot.toClassList snapshot
        |> List.concatMap (\( class, classCars ) -> battlesIn snapshot class classCars)
        |> List.sortBy tightest


{-| The figures `among` is read with, chosen against the two 2025 rounds a checkout keeps, at the line.

Two ways in: close for laps, and coming closer. Either alone loses what the other holds. Two laps within 1.5s alone caught a third of the passes on the road one to three laps before they were made, since most passes are made by a car that arrives from further back; the approach alone caught nine in ten, but held a fight for three laps or more less often than a plain 2.0s does. Together, at Le Mans, they listed 3.96 pairs a lap against 4.70 for a plain 2.0s, caught 92% of the passes as it did, held as many fights as it (49% of the laps listed were in fights of three laps or more, against 51%), and 31% of the pairs listed passed within five laps, against 25%.

-}
reach : Duration
reach =
    3000


held : { laps : Int, within : Duration }
held =
    { laps = 2, within = 1500 }


approach : { to : Duration, laps : Int }
approach =
    { to = 1000, laps = 3 }


battlesIn : Snapshot -> Class -> List CarAt -> List Battle
battlesIn snapshot class classCars =
    List.map2 (duelOf snapshot) classCars (List.drop 1 classCars)
        |> chains
        |> List.map (\duels -> { class = class, duels = duels })


{-| `Nothing` where the two are not fighting, which breaks a run of duels in two.
-}
duelOf : Snapshot -> CarAt -> CarAt -> Maybe Duel
duelOf snapshot ahead behind =
    if onTheRoad ahead && onTheRoad behind then
        Snapshot.gapBetween ahead behind snapshot
            |> Maybe.andThen
                (\gap ->
                    let
                        duel =
                            { ahead = ahead, behind = behind, gap = gap }

                        history =
                            Snapshot.lapHistory snapshot
                    in
                    if 0 <= gap && gap <= reach && fighting history duel then
                        Just duel

                    else
                        Nothing
                )

    else
        Nothing


{-| A pair within `approach.to` is fighting on the road alone. Any other is read off the gaps at the line over [`trendLaps`](#trendLaps), once: both ways in read the same laps, and reading a car's laps is the cost of the whole reading.
-}
fighting : LapHistory -> Duel -> Bool
fighting history duel =
    if duel.gap <= approach.to then
        True

    else
        let
            gaps =
                lineGaps (trendLaps duel.behind) history duel

            lastLaps =
                List.take held.laps gaps

            heldClose =
                List.length lastLaps == held.laps && List.all (\( _, gap ) -> 0 <= gap && gap <= held.within) lastLaps
        in
        heldClose
            || (case trendOf gaps of
                    Just (Closing perLap) ->
                        Catch.reaches { to = approach.to, laps = approach.laps } { gap = duel.gap, closingPerLap = perLap }

                    _ ->
                        False
               )


onTheRoad : CarAt -> Bool
onTheRoad car =
    not (Status.inPitLane car.status || Status.hasStopped car.status)


{-| The unbroken runs of duels, in the order the class runs.
-}
chains : List (Maybe Duel) -> List (NonEmpty Duel)
chains =
    List.foldr
        (\maybeDuel ( current, done ) ->
            case maybeDuel of
                Just duel ->
                    ( duel :: current, done )

                Nothing ->
                    ( [], close current done )
        )
        ( [], [] )
        >> (\( current, done ) -> close current done)


close : List Duel -> List (NonEmpty Duel) -> List (NonEmpty Duel)
close current done =
    case NonEmpty.fromList current of
        Just chain ->
            chain :: done

        Nothing ->
            done


{-| The cars of the battle in running order, the leader of it first.
-}
cars : Battle -> List CarAt
cars battle =
    let
        (NonEmpty first rest) =
            battle.duels
    in
    first.ahead :: List.map .behind (first :: rest)


{-| The smallest gap in the battle.
-}
tightest : Battle -> Duration
tightest battle =
    let
        (NonEmpty first rest) =
            battle.duels
    in
    List.foldl (\duel closest -> min duel.gap closest) first.gap rest



-- TREND


{-| Which way the gap of a duel has been going, by how much a lap.
-}
type Trend
    = Closing Duration
    | Opening Duration
    | Holding


{-| The gap of a duel as the two crossed the line, lap by lap over the range, and the straight line through it.

Only the laps since either car last ran one through the pit lane or under a procedure are read: a stop moves every gap after it by the time the stop took, and a caution closes the field up whoever is quicker.
`Nothing` where fewer than two such laps are left: one gap has no direction.

-}
trend : LapRange -> LapHistory -> Duel -> Maybe Trend
trend range history duel =
    trendOf (lineGaps range history duel)


trendOf : List ( Int, Duration ) -> Maybe Trend
trendOf gaps =
    gaps
        |> List.map (\( lap, gap ) -> ( toFloat lap, toFloat gap ))
        |> slope
        |> Maybe.map (round >> direction)


{-| The last five laps the car behind has finished: the stretch a trend is read over, and the one [`Catch`](Motorsport-Simulation-Pace-Catch)'s figures were measured on.
-}
trendLaps : CarAt -> LapRange
trendLaps behind =
    { first = max 1 (behind.standing.lapsCompleted - 4)
    , last = behind.standing.lapsCompleted
    }


{-| The gaps [`trend`](#trend) reads and two laps held close are counted on, latest first.
-}
lineGaps : LapRange -> LapHistory -> Duel -> List ( Int, Duration )
lineGaps range history duel =
    let
        lapsOf car =
            LapHistory.get car.metadata.carNumber history
                |> LapRange.within range
                |> List.map (\lap -> ( lap.lap, lap ))
                |> Dict.fromList

        ahead =
            lapsOf duel.ahead

        behind =
            lapsOf duel.behind

        gapAt lapNumber =
            Maybe.map2
                (\aheadLap behindLap ->
                    if Lap.atRacePace aheadLap && Lap.atRacePace behindLap then
                        Just ( lapNumber, Instant.since { from = aheadLap.elapsed, to = behindLap.elapsed } )

                    else
                        Nothing
                )
                (Dict.get lapNumber ahead)
                (Dict.get lapNumber behind)
                |> Maybe.andThen identity
    in
    List.range range.first range.last
        |> List.reverse
        |> List.map gapAt
        |> takeWhileJust


takeWhileJust : List (Maybe a) -> List a
takeWhileJust items =
    case items of
        (Just item) :: rest ->
            item :: takeWhileJust rest

        _ ->
            []


direction : Duration -> Trend
direction perLap =
    if perLap < 0 then
        Closing (negate perLap)

    else if perLap > 0 then
        Opening perLap

    else
        Holding


slope : List ( Float, Float ) -> Maybe Float
slope points =
    let
        n =
            toFloat (List.length points)

        sumX =
            List.sum (List.map Tuple.first points)

        sumY =
            List.sum (List.map Tuple.second points)

        sumXY =
            List.sum (List.map (\( x, y ) -> x * y) points)

        sumXX =
            List.sum (List.map (\( x, _ ) -> x * x) points)

        spread =
            n * sumXX - sumX * sumX
    in
    if n < 2 || spread == 0 then
        Nothing

    else
        Just ((n * sumXY - sumX * sumY) / spread)
