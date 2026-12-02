module Motorsport.Analysis.Duel exposing
    ( Duel, between
    , Trend(..), trend, trendLaps
    )

{-| Two class-mates fighting, one behind the other, and which way the gap between them has been going.

@docs Duel, between
@docs Trend, trend, trendLaps

-}

import Dict
import Motorsport.Duration exposing (Duration)
import Motorsport.Instant as Instant
import Motorsport.Lap as Lap
import Motorsport.LapRange as LapRange exposing (LapRange)
import Motorsport.Race.LapHistory as LapHistory exposing (LapHistory)
import Motorsport.Race.Snapshot as Snapshot exposing (CarAt, Snapshot)


{-| Two class-mates running one behind the other, and the time between them on the road.
-}
type alias Duel =
    { ahead : CarAt
    , behind : CarAt
    , gap : Duration
    }


{-| The two cars as a duel, whichever order they are handed in: the one running further up is `ahead`.
`Nothing` where they have no time between them on the road, as [`Snapshot.gapBetween`](Motorsport-Race-Snapshot#gapBetween) reads it.
-}
between : CarAt -> CarAt -> Snapshot -> Maybe Duel
between one other snapshot =
    let
        ( ahead, behind ) =
            if one.standing.position <= other.standing.position then
                ( one, other )

            else
                ( other, one )
    in
    Snapshot.gapBetween ahead behind snapshot
        |> Maybe.map (\gap -> { ahead = ahead, behind = behind, gap = gap })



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

The timeline's battles are fitted through the same five crossings, `over()` in `backend/src/Round/Timeline.flix`, so a battle's post and the matchup it opens read one rate: move the two together.

-}
trendLaps : CarAt -> LapRange
trendLaps behind =
    { first = max 1 (behind.standing.lapsCompleted - 4)
    , last = behind.standing.lapsCompleted
    }


{-| The gaps [`trend`](#trend) reads, latest first.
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
