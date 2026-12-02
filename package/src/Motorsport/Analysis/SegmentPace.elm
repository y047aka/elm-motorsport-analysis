module Motorsport.Analysis.SegmentPace exposing (SegmentPace, ofLatestRun)

{-| How long a car typically takes over each stretch of the lap -- each sector, and each mini-sector where the feed splits the lap that far -- on the run it is on.

Typical is the median of the run's clean laps: a lap with neither end in the pit lane, run with nobody holding the field ([`Lap.atRacePace`](Motorsport-Lap#atRacePace)).
The median rather than the mean, because a clean lap can still be one spent behind a slower car or off the road for a moment, and one such lap would move a mean of five by a second.
Not the best either: a best is one lap, and a car can find a quick sector once in a run it is otherwise losing.

@docs SegmentPace, ofLatestRun

-}

import Internal.Statistics as Statistics
import List.Extra
import Motorsport.Duration exposing (Duration)
import Motorsport.Lap as Lap exposing (Lap)
import Motorsport.MiniSector as MiniSector exposing (MiniSectors)
import Motorsport.Race.Stint as RaceStint
import Motorsport.Sector as Sector exposing (BySector)


{-| `laps` is how many clean laps the reading was taken over. `miniSectors` is `Nothing` where none of them recorded any, and named in the order the first of them drove them.
-}
type alias SegmentPace =
    { laps : Int
    , sectors : BySector (Maybe Duration)
    , miniSectors : Maybe (MiniSectors (Maybe Duration))
    }


{-| The car's latest run that has a clean lap in it.

That is the run it is on, except just out of the pits, when the run it is on has no clean lap yet and the one before it is the latest reading of the car there is.

-}
ofLatestRun : List Lap -> SegmentPace
ofLatestRun laps =
    let
        cleanIn stint =
            List.filter (\lap -> stint.startLap <= lap.lap && lap.lap <= stint.endLap && Lap.atRacePace lap) laps

        clean =
            RaceStint.fromLaps laps
                |> List.reverse
                |> List.map cleanIn
                |> List.Extra.find (not << List.isEmpty)
                |> Maybe.withDefault []
    in
    { laps = List.length clean
    , sectors =
        Sector.initialize
            (\sector -> Statistics.median (List.filterMap (\lap -> (Sector.get sector lap.sectors).time) clean))
    , miniSectors = miniSectorsOf clean
    }


miniSectorsOf : List Lap -> Maybe (MiniSectors (Maybe Duration))
miniSectorsOf clean =
    let
        recorded =
            List.filterMap .miniSectors clean
    in
    List.head recorded
        |> Maybe.map
            (MiniSector.names
                >> List.map
                    (\name ->
                        { name = name
                        , value =
                            recorded
                                |> List.filterMap (MiniSector.get name >> Maybe.andThen .time)
                                |> Statistics.median
                        }
                    )
            )
