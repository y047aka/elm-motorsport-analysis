module Motorsport.Chart.Tracker.DominanceTest exposing (suite)

import Expect
import Motorsport.Analysis.SegmentPace exposing (SegmentPace)
import Motorsport.Chart.Tracker.Config exposing (MiniSectorShares(..), TrackConfig)
import Motorsport.Chart.Tracker.Dominance as Dominance
import Motorsport.Duration exposing (Duration)
import Motorsport.Sector as Sector exposing (Sector(..))
import Test exposing (Test, describe, test)


suite : Test
suite =
    describe "Motorsport.Chart.Tracker.Dominance"
        [ test "by sector on a circuit with no mini-sectors" <|
            \_ ->
                Dominance.segments (config NoMiniSectors) [ paceOf 30000 Nothing, paceOf 29000 Nothing ]
                    |> List.map (\segment -> ( segment.name, Dominance.quickest segment |> Maybe.map .car ))
                    |> Expect.equal [ ( "S1", Just 1 ), ( "S2", Just 1 ), ( "S3", Just 1 ) ]
        , test "by mini-sector where the circuit and every car have them" <|
            \_ ->
                Dominance.segments (config miniShares)
                    [ paceOf 30000 (Just [ ( "IP1", 10000 ), ( "IP2", 20000 ) ])
                    , paceOf 30000 (Just [ ( "IP1", 9900 ), ( "IP2", 20100 ) ])
                    ]
                    |> List.map (\segment -> ( segment.name, Dominance.quickest segment ))
                    |> Expect.equal [ ( "IP1", Just { car = 1, by = 100 } ), ( "IP2", Just { car = 0, by = 100 } ) ]
        , test "by sector where one car has no mini-sectors" <|
            \_ ->
                Dominance.segments (config miniShares)
                    [ paceOf 30000 (Just [ ( "IP1", 10000 ), ( "IP2", 20000 ) ]), paceOf 30000 Nothing ]
                    |> List.map .name
                    |> Expect.equal [ "S1", "S2", "S3" ]
        , test "a mini-sector a car's feed did not name is nobody's, not dropped" <|
            \_ ->
                Dominance.segments (config miniShares)
                    [ paceOf 30000 (Just [ ( "IP1", 10000 ), ( "IP2", 20000 ) ])
                    , paceOf 30000 (Just [ ( "IP1", 9900 ) ])
                    ]
                    |> List.map (\segment -> ( segment.name, Dominance.quickest segment |> Maybe.map .car ))
                    |> Expect.equal [ ( "IP1", Just 1 ), ( "IP2", Nothing ) ]
        ]


config : MiniSectorShares -> TrackConfig
config miniSectors =
    { sectors =
        Sector.initialize
            (\sector ->
                case sector of
                    S1 ->
                        { start = 0, share = 0.3 }

                    S2 ->
                        { start = 0.3, share = 0.3 }

                    S3 ->
                        { start = 0.6, share = 0.4 }
            )
    , miniSectors = miniSectors
    }


miniShares : MiniSectorShares
miniShares =
    MiniSectorShares [ { name = "IP1", value = { start = 0, share = 0.5 } }, { name = "IP2", value = { start = 0.5, share = 0.5 } } ]


paceOf : Duration -> Maybe (List ( String, Duration )) -> SegmentPace
paceOf sector miniSectors =
    { laps = 3
    , sectors = Sector.initialize (always (Just sector))
    , miniSectors = Maybe.map (List.map (\( name, time ) -> { name = name, value = Just time })) miniSectors
    }
