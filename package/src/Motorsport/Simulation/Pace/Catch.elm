module Motorsport.Simulation.Pace.Catch exposing (laps)

{-| How soon a car closing on the one ahead is on it, were it to keep closing as it has been.

The rate a gap comes down is read off the laps; that it holds is the assumption.
At Le Mans 2025 and at Circuit of the Americas, a car closing within a second of a class-mate was on it by the lap foretold, or the one after, between two times in five and three in four whatever the rate it closed at, so no rate is too slow to be believed and none fast enough to be sure of.

@docs laps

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
The timeline posts a battle only where the chasing car is foretold within a second inside the same number of laps, `horizon()` in `backend/src/Round/Timeline.flix`: move the two together.

-}
horizon : Int
horizon =
    10
