module Motorsport.Analysis.Battles exposing
    ( Battle, Duel
    , within
    , cars, tightest
    , Trend(..), trend
    )

{-| Where the field is fighting: the cars of a class running close enough behind a class-mate to be racing it rather than following it.

A battle is a run of class-mates each within the threshold of the one ahead, so three cars nose to tail are one battle and not two.
Only class-mates count: a car of another class close up the road is traffic, not a rival, and a class-mate laps ahead or behind is being lapped, not fought.

@docs Battle, Duel
@docs within
@docs cars, tightest
@docs Trend, trend

-}

import Dict
import Motorsport.Class exposing (Class)
import Motorsport.Duration exposing (Duration)
import Motorsport.Instant as Instant
import Motorsport.Lap as Lap
import Motorsport.LapRange as LapRange exposing (LapRange)
import Motorsport.Race.LapHistory as LapHistory exposing (LapHistory)
import Motorsport.Race.Snapshot as Snapshot exposing (CarAt, Snapshot)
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

A car in the pit lane, or one whose race is over, is out of any battle, and the cars either side of it are not fighting each other through it.
A gap is the road between two cars as [`Snapshot.gapBetween`](Motorsport-Race-Snapshot#gapBetween) adds it up, so where it cannot be added up there is no battle.

-}
within : Duration -> Snapshot -> List Battle
within threshold snapshot =
    Snapshot.toClassList snapshot
        |> List.concatMap (\( class, classCars ) -> battlesIn threshold snapshot class classCars)
        |> List.sortBy tightest


battlesIn : Duration -> Snapshot -> Class -> List CarAt -> List Battle
battlesIn threshold snapshot class classCars =
    List.map2 (duelOf threshold snapshot) classCars (List.drop 1 classCars)
        |> chains
        |> List.map (\duels -> { class = class, duels = duels })


{-| `Nothing` where the two are not fighting, which breaks a run of duels in two.
-}
duelOf : Duration -> Snapshot -> CarAt -> CarAt -> Maybe Duel
duelOf threshold snapshot ahead behind =
    if onTheRoad ahead && onTheRoad behind then
        Snapshot.gapBetween ahead behind snapshot
            |> Maybe.andThen
                (\gap ->
                    if 0 <= gap && gap <= threshold then
                        Just { ahead = ahead, behind = behind, gap = gap }

                    else
                        Nothing
                )

    else
        Nothing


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


{-| The smallest gap in the battle, which is what the battles are ordered by.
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
                        Just ( toFloat lapNumber, toFloat (Instant.since { from = aheadLap.elapsed, to = behindLap.elapsed }) )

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
        |> slope
        |> Maybe.map (round >> trendOf)


takeWhileJust : List (Maybe a) -> List a
takeWhileJust items =
    case items of
        (Just item) :: rest ->
            item :: takeWhileJust rest

        _ ->
            []


trendOf : Duration -> Trend
trendOf perLap =
    if perLap < 0 then
        Closing (negate perLap)

    else if perLap > 0 then
        Opening perLap

    else
        Holding


{-| The least-squares slope of the points.
-}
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
