module Legacy.WecLaps exposing (RawLap, assignPositions, fromJsonl)

{-| `Data.Wec.Laps` without the position the file carries. `PositionBenchmark` is
the only reader.

The decoder reads the same fields as that module's, less `position`.
[`assignPositions`](#assignPositions) is the work the exporter's `position` key took into SQL: it counts every lap's position out of the laps' elapsed times.

-}

import Decode.Driver as Driver
import Dict exposing (Dict)
import Internal.Jsonl as Jsonl
import Json.Decode as Decode exposing (Decoder, int, string)
import Json.Decode.Extra
import Json.Decode.Pipeline exposing (optional, required)
import List.Extra
import Motorsport.Driver exposing (Driver)
import Motorsport.Duration as Duration exposing (Duration)
import Motorsport.Instant as Instant exposing (Instant)
import Motorsport.Lap as Lap
import Motorsport.Race.Car exposing (Car)
import Motorsport.Sector exposing (BySector)


type alias RawLap =
    { carNumber : String
    , driver : Driver
    , lapNumber : Int
    , lapTime : Duration
    , sectors : BySector (Maybe Duration)
    , miniSectors : Maybe (Dict String RawMiniSector)
    , elapsed : Instant
    , crossingFinishLineInPit : Bool
    , pitTime : Maybe Duration
    , flagAtFl : Lap.Flag
    }


{-| One mini-sector of one lap as the file spells it:
[`Lap.MiniSectorTime`](Motorsport-Lap#MiniSectorTime) without the baseline.
-}
type alias RawMiniSector =
    { time : Maybe Duration
    , elapsedInLap : Maybe Duration
    }



-- DECODE


{-| Reads the laps file, which holds one lap per line rather than one array.
-}
fromJsonl : String -> Result String (List RawLap)
fromJsonl =
    Jsonl.decode rawLapDecoder


rawLapDecoder : Decoder RawLap
rawLapDecoder =
    Decode.succeed RawLap
        |> required "carNumber" string
        |> required "driverName" Driver.decoder
        |> required "lapNumber" int
        |> required "lap" (Decode.field "time" durationDecoder)
        |> required "sectors" sectorsDecoder
        |> optional "miniSectors" (Decode.map Just miniSectorsDecoder) Nothing
        |> required "elapsed" Instant.decoder
        |> required "crossingFinishLineInPit" flagDecoder
        |> required "pitTime" optionalDurationDecoder
        |> required "flagAtFl" flagAtFlDecoder


flagDecoder : Decoder Bool
flagDecoder =
    Decode.map (String.isEmpty >> not) string


flagAtFlDecoder : Decoder Lap.Flag
flagAtFlDecoder =
    Decode.string
        |> Decode.andThen
            (\code ->
                case code of
                    "GF" ->
                        Decode.succeed Lap.Green

                    "FCY" ->
                        Decode.succeed Lap.FullCourseYellow

                    "SF" ->
                        Decode.succeed Lap.SlowZone

                    "FF" ->
                        Decode.succeed Lap.Finish

                    "RF" ->
                        Decode.succeed Lap.Red

                    _ ->
                        Decode.fail ("unknown flag at the finish line: " ++ code)
            )


sectorsDecoder : Decoder (BySector (Maybe Duration))
sectorsDecoder =
    Decode.succeed BySector
        |> required "s1" sectorTimeDecoder
        |> required "s2" sectorTimeDecoder
        |> required "s3" sectorTimeDecoder


sectorTimeDecoder : Decoder (Maybe Duration)
sectorTimeDecoder =
    Decode.field "time" optionalDurationDecoder


{-| The mini-sector counterpart, on the rounds whose feed splits the lap that
far, keyed by the name the file spells the mini-sector with. A key the CLI
leaves out is a mini-sector the feed says nothing about rather than a file of
the wrong shape.
-}
miniSectorsDecoder : Decoder (Dict String RawMiniSector)
miniSectorsDecoder =
    Decode.dict miniSectorDecoder


{-| `elapsed` on the wire is what a [`Lap`](Motorsport-Lap) calls
`elapsedInLap`: the running total from the line, not the race clock
`Lap.elapsed` carries.
-}
miniSectorDecoder : Decoder RawMiniSector
miniSectorDecoder =
    Decode.succeed RawMiniSector
        |> required "time" optionalDurationDecoder
        |> required "elapsed" optionalDurationDecoder


durationDecoder : Decoder Duration
durationDecoder =
    string |> Decode.andThen (Duration.fromString >> Json.Decode.Extra.fromMaybe "Expected a Duration")


optionalDurationDecoder : Decoder (Maybe Duration)
optionalDurationDecoder =
    string
        |> Decode.map
            (\s ->
                if String.isEmpty s then
                    Nothing

                else
                    Duration.fromString s
            )



-- POSITIONS


assignPositions : List Car -> List Car
assignPositions cars =
    let
        maxLap =
            cars
                |> List.concatMap .laps
                |> List.map .lap
                |> List.maximum
                |> Maybe.withDefault 0
    in
    List.foldl assignPositionsForLap cars (List.range 1 maxLap)


assignPositionsForLap : Int -> List Car -> List Car
assignPositionsForLap lapNum cars =
    let
        positionByIdx : Dict Int Int
        positionByIdx =
            cars
                |> List.indexedMap
                    (\idx car ->
                        List.Extra.find (\l -> l.lap == lapNum) car.laps
                            |> Maybe.map (\lap -> ( idx, Instant.toDuration lap.elapsed ))
                    )
                |> List.filterMap identity
                |> List.sortBy Tuple.second
                |> List.indexedMap (\pos ( idx, _ ) -> ( idx, pos ))
                |> Dict.fromList
    in
    cars
        |> List.indexedMap
            (\idx car ->
                case Dict.get idx positionByIdx of
                    Just position ->
                        { car
                            | laps =
                                car.laps
                                    |> List.map
                                        (\lap ->
                                            if lap.lap == lapNum then
                                                { lap | position = Just position }

                                            else
                                                lap
                                        )
                        }

                    Nothing ->
                        car
            )
