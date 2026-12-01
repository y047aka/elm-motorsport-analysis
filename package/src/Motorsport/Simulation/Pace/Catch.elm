module Motorsport.Simulation.Pace.Catch exposing (laps, reaches)

{-| How soon a car closing on the one ahead is on it, were it to keep closing as it has been.

The rate a gap comes down is read off the laps; that it holds is the assumption.
At Le Mans 2025 and at Circuit of the Americas, a car closing within a second of a class-mate was on it by the lap foretold, or the one after, between two times in five and three in four whatever the rate it closed at, so no rate is too slow to be believed and none fast enough to be sure of.

@docs laps, reaches

-}

import Motorsport.Duration exposing (Duration)


{-| The laps until `gap` is gone at `closingPerLap`.
`Nothing` where the gap is not closing, or would take longer than `horizon`.

    laps { gap = 800, closingPerLap = 200 }
    --> Just 4

    laps { gap = 900, closingPerLap = 200 }
    --> Just 5

    laps { gap = 900, closingPerLap = 50 }
    --> Nothing

    laps { gap = 500, closingPerLap = 0 }
    --> Nothing

-}
laps : { gap : Duration, closingPerLap : Duration } -> Maybe Int
laps { gap, closingPerLap } =
    if closingPerLap <= 0 then
        Nothing

    else
        let
            needed =
                max 1 (ceiling (toFloat gap / toFloat closingPerLap))
        in
        if needed > horizon then
            Nothing

        else
            Just needed


{-| How far ahead a catch is foretold.

A forecast past the car's next stop is a forecast across a pit cycle, which the rate it was read off knows nothing of.
Chosen against Le Mans 2025, whose shortest run between stops is the LMGT3 cars' 10 laps at the median, against 11 for LMP2 and 12 for the Hypercars.

-}
horizon : Int
horizon =
    10


{-| Whether `gap` would be down to `to` inside `laps`, closing at `closingPerLap` -- or past it, which a car that would be ahead by then is. A gap already that close is.

    reaches { to = 1000, laps = 3 } { gap = 2500, closingPerLap = 600 }
    --> True

    reaches { to = 1000, laps = 3 } { gap = 2500, closingPerLap = 300 }
    --> False

-}
reaches : { to : Duration, laps : Int } -> { gap : Duration, closingPerLap : Duration } -> Bool
reaches target car =
    car.gap <= target.to || car.gap - car.closingPerLap * target.laps <= target.to
