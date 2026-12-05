module Motorsport.Analysis.ClassStandings exposing
    ( field, lead
    , interval, divisionWords, laneWord, group, reference
    )

{-| One class read down its own column: the running order with each car beside the
class-mate ahead of it, what separates the groups the class splits into, and what
the lane says about a car standing in it.

The field's standings count everybody; this counts one class, which is what the
field hides while a race is still sorting itself out.

@docs field, lead
@docs interval, divisionWords, laneWord, group, reference

-}

import Motorsport.Duration exposing (Duration)
import Motorsport.Gap as Gap exposing (Gap)
import Motorsport.Race.Car exposing (CarNumber)
import Motorsport.Race.Snapshot as Snapshot exposing (CarAt, Snapshot)
import Motorsport.Status as Status


{-| The laps the class leader has completed, which is what every other car's
distance is measured against. The class's cars come in running order, so the
first has the most.
-}
lead : List CarAt -> Int
lead cars =
    case cars of
        first :: _ ->
            first.standing.lapsCompleted

        [] ->
            0


{-| Each car with the class-mate ahead of it. The head of the class is ahead of
nobody, and until the class has completed a lap nobody is measured against
anybody: the column is the starting grid.
-}
field : List CarAt -> List ( Maybe CarAt, CarAt )
field cars =
    let
        ahead =
            if lead cars > 0 then
                List.map Just cars

            else
                List.repeat (List.length cars) Nothing
    in
    List.map2 Tuple.pair (Nothing :: ahead) cars


{-| What the class-mate ahead is by, in the words the row draws it in -- the
empty string where there is no reading at all.

A Hypercar standing between two LMP2 cars is on the road between them and is
timed with them, so `Snapshot.gapBetween` adds the intervals along that road
rather than counting the cars on it. Where it cannot be added up -- a car in the
pit lane is timed at no line -- the laps between them stand instead, and two cars
on the same lap give neither, which is the dash a timing tower leaves a car
standing in the lane.

Nothing is measured between two cars that are not both on the road; the rule above
the ones that stopped is what says as much.

-}
interval : Snapshot -> Maybe CarAt -> CarAt -> String
interval snapshot ahead chasing =
    case ahead of
        Nothing ->
            ""

        Just inFront ->
            if Status.hasRetired chasing.status || Status.hasRetired inFront.status then
                ""

            else
                Gap.toString (gapTo inFront chasing snapshot)


gapTo : CarAt -> CarAt -> Snapshot -> Gap
gapTo inFront chasing snapshot =
    Snapshot.gapBetween inFront chasing snapshot
        |> Maybe.map Gap.seconds
        |> Maybe.withDefault (Gap.laps (inFront.standing.lapsCompleted - chasing.standing.lapsCompleted))


{-| How far back a car sits: the laps between it and the class leader while it is
running, and nothing at all for a car that has stopped -- which is not lapped so
much as out, and is classified among the others rather than distanced by them.
-}
group : Int -> CarAt -> Maybe Int
group leadLaps item =
    if Status.hasRetired item.status then
        Nothing

    else
        Just (leadLaps - item.standing.lapsCompleted)


{-| The rule between two groups of a class, naming what separates them.
-}
divisionWords : Maybe Int -> String
divisionWords back =
    case back of
        Nothing ->
            "Retired"

        Just laps ->
            lapsText laps ++ " down"


{-| How many laps, in the words the rest of the app uses for a gap of laps.
-}
lapsText : Int -> String
lapsText laps =
    Gap.toString (Gap.laps laps)
        |> String.dropLeft 2


{-| What the car is doing rather than where it stands: standing in its box,
driving out of the lane, stopped for good -- marked under the interval, where a
move arrow would have stood. A car on the road is marked nowhere.
-}
laneWord : CarAt -> String
laneWord item =
    case item.status of
        Status.InPit ->
            "PIT"

        Status.OutLap ->
            "OUT"

        Status.Retired ->
            "Retired"

        _ ->
            ""


{-| The fastest lap the class has run so far and the number of the car that ran
it -- nothing where the class has finished no timed lap yet, which is every class
for the first minutes of a race.
-}
reference : List CarAt -> Maybe ( Duration, CarNumber )
reference cars =
    cars
        |> List.filterMap (\car -> Maybe.map (\rated -> ( rated.time, car.metadata.carNumber )) car.bestLap)
        |> List.sortBy Tuple.first
        |> List.head
