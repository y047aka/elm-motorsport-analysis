module Motorsport.Simulation.Pace.CatchTest exposing (suite)

import Expect
import Motorsport.Simulation.Pace.Catch as Catch
import Test exposing (Test, describe, test)


suite : Test
suite =
    describe "Motorsport.Simulation.Pace.Catch"
        [ test "a car level at the line is on the one ahead by the next" <|
            \_ ->
                Catch.laps { gap = 0, closingPerLap = 100 }
                    |> Expect.equal (Just 1)
        , test "a catch ten laps off is foretold, and one eleven laps off is not" <|
            \_ ->
                [ 1000, 1001 ]
                    |> List.map (\gap -> Catch.laps { gap = gap, closingPerLap = 100 })
                    |> Expect.equal [ Just 10, Nothing ]
        , test "a gap that is opening is never closed" <|
            \_ ->
                Catch.laps { gap = 300, closingPerLap = -150 }
                    |> Expect.equal Nothing
        ]
