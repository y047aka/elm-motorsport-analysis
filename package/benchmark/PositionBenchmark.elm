module PositionBenchmark exposing (main)

{-| What reading a lap's position off the file costs, against counting it in Elm.

`Legacy.WecLaps` is `Data.Wec.Laps` without the position, which its
`assignPositions` counts out of the laps instead. Decoding is per line, so it is
asked of one lap; a round is that times the laps.

The fixture is 2025's Le Mans bounded by lap number, with the whole field of sixty-two cars, since a smaller field would be a different race.
`assignPositions` is quadratic in the bound: for every lap number it searches each car's laps for that lap and maps over them again to set it, so with `n` lap numbers and `c` cars it costs `c · n²`.
Finding the round's last lap walks every lap once, which is `c · n` and lost under the rest.
It is asked at the bound and at the eighth, quarter and half of it, so each step doubles `n` and should roughly quadruple the time; a step that only doubles says the linear term still dominates at that size.
`nix/codegen.nix` names the bound, and moving it moves all four.

-}

import Benchmark exposing (Benchmark, describe)
import Benchmark.Runner exposing (BenchmarkProgram, program)
import Data.Wec as Wec
import Data.Wec.Laps as Laps
import Fixture.Json as FixtureJson
import Fixture.Positions as Fixture
import Legacy.WecLaps as Legacy
import Motorsport.Race.Car as Car exposing (Car)


main : BenchmarkProgram
main =
    program suite


suite : Benchmark
suite =
    describe "where the car stood as it crossed the line"
        [ Benchmark.compare "decoding one lap"
            "without a position"
            (\_ -> Legacy.fromJsonl Fixture.oneLapWithoutPosition)
            "with one"
            (\_ -> Laps.fromJsonl Fixture.oneLap)
        , Benchmark.scale "assignPositions, which the file's position replaced"
            (scaled |> List.map (\( name, cars ) -> ( name, \_ -> Legacy.assignPositions cars )))
        ]


{-| The laps of the round attached to their cars, at the fixture's bound and at
the eighth, quarter and half of it. Built here rather than inside the
benchmark, since attaching is not what is being timed.

`assignPositions` counts the field out of the laps' elapsed times and reads no
position, so the one these already carry is overwritten with itself and the
work is what it was.

-}
scaled : List ( String, List Car )
scaled =
    [ Fixture.lapCap // 8, Fixture.lapCap // 4, Fixture.lapCap // 2, Fixture.lapCap ]
        |> List.map (\bound -> ( String.fromInt bound ++ " laps", attachedTo bound ))


attachedTo : Int -> List Car
attachedTo bound =
    Laps.attach miniSectorNames (currentLaps |> List.filter (\lap -> lap.lapNumber <= bound)) grid


summary : Wec.Event
summary =
    FixtureJson.event Fixture.summary


grid : List Car
grid =
    summary.startingGrid.entries |> List.map Car.fromStartingGrid


miniSectorNames : List String
miniSectorNames =
    FixtureJson.miniSectorNames summary


currentLaps : List Laps.RawLap
currentLaps =
    Laps.fromJsonl Fixture.laps |> Result.withDefault []
