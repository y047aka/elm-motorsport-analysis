module ServedRace exposing (Round, leMans24h, snapshotAtLap)

{-| The race the app's tests read at a lap, built the way `Shared.roundFrom`
builds the round the page draws: the served summary and the served laps through
the served decoders, into a `Race`.

The bytes come from `TestHelpers.ServedRound.*`, which the flake's
`generateRaceFixture` writes out of `app/static/wec/`, so what a test reads is
the round the app serves rather than a summary of it.

-}

import Data.Wec as Wec
import Data.Wec.Laps as WecLaps
import Generated.Manufacturer.Wec
import Internal.ChangePoints as ChangePoints
import Json.Decode as Decode
import Motorsport.Chart.Tracker.Config exposing (MiniSectorShares(..))
import Motorsport.Instant as Instant exposing (Instant)
import Motorsport.MiniSector as MiniSector
import Motorsport.Race as Race
import Motorsport.Race.Car as Car
import Motorsport.Race.Snapshot as Snapshot exposing (Snapshot)
import Motorsport.Replay as Replay
import Motorsport.Wec.Era as Era
import TestHelpers.ServedRound.LeMans24h as LeMans24h


type alias Round =
    { event : Wec.Event
    , race : Race.Race
    }


{-| The 2025 Le Mans round, at the lap the tests read.

The summary's `track.circuit` and `track.config` decide the mini-sectors the laps
are attached with, so the round is decoded whole rather than field by field.

-}
leMans24h : Round
leMans24h =
    let
        era =
            case Era.fromSeason 2025 of
                Just one ->
                    one

                Nothing ->
                    Debug.todo "2025 is no era the grids are authored over"

        event =
            case Decode.decodeString (Wec.eventDecoder era Generated.Manufacturer.Wec.table (always Nothing)) LeMans24h.summary of
                Ok one ->
                    one

                Err problem ->
                    Debug.todo ("the served summary will not decode: " ++ Decode.errorToString problem)

        rawLaps =
            case WecLaps.fromJsonl LeMans24h.laps of
                Ok laps ->
                    laps

                Err problem ->
                    Debug.todo ("the served laps will not decode: " ++ problem)

        miniSectorNames =
            case event.track.config.miniSectors of
                NoMiniSectors ->
                    []

                MiniSectorShares shares ->
                    MiniSector.names shares

        race =
            event.startingGrid.entries
                |> List.map Car.fromStartingGrid
                |> WecLaps.attach miniSectorNames rawLaps
                |> Replay.fromCars { timeLimit = event.timeLimit, finishedAt = event.finishedAt, index = event.index }
                |> .race
    in
    { event = event, race = race }


{-| The field at the last whole second at which the lap counter still reads `lap`.

`lapCompletions` says when each lap was finished, so the moment is the lap after
it, one millisecond earlier, floored to the second. The floor is what
`helpers.ts`'s `setLapCount` does to the time slider, whose step is a second: a
moment taken to the millisecond instead puts a car mid-lap a little further along
its lap, and the interval to the class-mate ahead reads differently.

-}
snapshotAtLap : Int -> Round -> Snapshot
snapshotAtLap lap { event, race } =
    let
        next =
            event.index.lapCompletions
                |> ChangePoints.toList
                |> List.filter (\( _, completed ) -> completed == lap + 1)
                |> List.head
    in
    case next of
        Just ( completed, _ ) ->
            let
                wholeSeconds =
                    (Instant.toDuration completed - 1) // 1000
            in
            Snapshot.at { elapsed = Instant.fromDuration (wholeSeconds * 1000) } race

        Nothing ->
            Debug.todo ("the round has no lap " ++ String.fromInt (lap + 1) ++ " to stop before")
