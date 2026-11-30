module PerFrameBenchmark exposing (main)

{-| What one frame of playback costs.

Every animation frame the race is read at a new elapsed time and the whole field
re-derived: sampling every car at the clock, putting the field in running order,
measuring the gaps, rating the times. `Snapshot.at` is all of that, and every
view of the frame reads the one result.

`Battles.within` is read off that result on every frame the battle column is open, so it is timed against it.

Half distance is the frame that costs the most -- every car has laps behind it
and a lap in progress.

-}

import Benchmark exposing (Benchmark, describe)
import Benchmark.Runner exposing (BenchmarkProgram, program)
import Fixture.Json as FixtureJson
import Fixture.PerFrame as Raw
import Motorsport.Analysis.Battles as Battles
import Motorsport.Instant as Instant
import Motorsport.Race.Snapshot as Snapshot


main : BenchmarkProgram
main =
    program suite


suite : Benchmark
suite =
    let
        race =
            FixtureJson.decode { summary = Raw.summary, laps = Raw.laps }

        clock =
            { elapsed =
                Instant.toDuration race.timeLimit
                    // 2
                    |> Instant.fromDuration
            }
    in
    describe "one frame of playback"
        [ Benchmark.benchmark "Snapshot.at" (\_ -> Snapshot.at clock race)
        , let
            snapshot =
                Snapshot.at clock race
          in
          Benchmark.benchmark "Battles.within" (\_ -> Battles.within 1000 snapshot)
        ]
