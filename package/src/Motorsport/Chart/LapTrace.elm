module Motorsport.Chart.LapTrace exposing (view)

{-| A few cars' lap times lap by lap, as [`NamedLines`](Motorsport-Chart-NamedLines), quicker up.

A lap run through the pit lane or under a procedure is no reading of pace ([`Lap.atRacePace`](Motorsport-Lap#atRacePace)), and breaks the car's line rather than drawing it up to a stop's time and back.

@docs view

-}

import Html exposing (Html)
import Internal.Statistics as Statistics
import Motorsport.Chart.Common exposing (Pattern)
import Motorsport.Chart.NamedLines as NamedLines
import Motorsport.Lap as Lap exposing (Lap)
import Motorsport.LapRange as LapRange exposing (LapRange)
import Motorsport.Race.LapHistory as LapHistory exposing (LapHistory)
import Motorsport.Race.Snapshot exposing (CarAt)


{-| The cars' lap times over the range.

A lap slower than the cars' laps together allow (the upper IQR fence of them all) breaks the line too: one lap held up in traffic would otherwise flatten every other lap into a line at the top.

`Nothing` where none of the cars has a lap at pace in the range.

-}
view : LapRange -> LapHistory -> List { car : CarAt, pattern : Pattern } -> Maybe (Html msg)
view range history cars =
    let
        lapsOf car =
            LapHistory.get car.metadata.carNumber history
                |> LapRange.within range
                |> List.sortBy .lap

        times =
            List.concatMap (.car >> lapsOf >> List.filterMap paceOf) cars
                |> List.sort
    in
    case times of
        quickest :: _ ->
            let
                fence =
                    Statistics.upperFence times

                slowest =
                    times |> List.filter (\time -> time <= fence) |> List.maximum |> Maybe.withDefault quickest

                margin =
                    toFloat (slowest - quickest) * 0.1 + 100

                within time =
                    if time <= fence then
                        Just (toFloat time)

                    else
                        Nothing
            in
            Just
                (NamedLines.view
                    { laps = ( toFloat range.first, toFloat (max range.last (range.first + 1)) )
                    , top = toFloat quickest - margin
                    , bottom = toFloat slowest + margin
                    , reference = Nothing
                    }
                    (List.map
                        (\{ car, pattern } ->
                            { color = car.metadata.manufacturer.color
                            , label = car.metadata.carNumber
                            , pattern = pattern
                            , points = List.map (\lap -> ( lap.lap, paceOf lap |> Maybe.andThen within )) (lapsOf car)
                            }
                        )
                        cars
                    )
                )

        [] ->
            Nothing


paceOf : Lap -> Maybe Int
paceOf lap =
    if Lap.atRacePace lap then
        lap.time

    else
        Nothing
