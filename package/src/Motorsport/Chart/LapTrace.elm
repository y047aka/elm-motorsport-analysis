module Motorsport.Chart.LapTrace exposing (view)

{-| A few cars' lap times lap by lap, as [`NamedLines`](Motorsport-Chart-NamedLines), quicker up.

Every lap with a time is drawn and joined to the next, a stop's and a procedure's included. The axis is read off the laps at pace alone ([`Lap.atRacePace`](Motorsport-Lap#atRacePace)): a stop's time is no reading of pace, and an axis long enough to hold one would leave the laps that are a line.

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

The axis runs only as slow as the cars' laps at pace together allow (the upper IQR fence of them all), so one lap held up in traffic does not flatten every other lap into a line at the top. A lap slower than that -- held up, through the lane, under a procedure -- runs off the bottom of the drawing and is clipped there.

`Nothing` where none of the cars has a lap at pace in the range, which leaves nothing to set the axis by.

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
                            , points = List.map (\lap -> ( lap.lap, Maybe.map toFloat lap.time )) (lapsOf car)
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
