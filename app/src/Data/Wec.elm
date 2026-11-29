module Data.Wec exposing
    ( Event, Track, StartingGrid, Basis(..), StartingGridEntry
    , eventDecoder
    )

{-|

@docs Event, Track, StartingGrid, Basis, StartingGridEntry
@docs eventDecoder

-}

import Data.Wec.Laps as WecLaps
import Data.Wec.Manufacturer as Manufacturer exposing (Manufacturers)
import Decode.Driver as Driver
import Json.Decode as Decode exposing (Decoder, field, float, int, list, string)
import Json.Decode.Pipeline exposing (optional, required)
import Motorsport.Chart.Tracker.Config exposing (MiniSectorShares(..), Share, TrackConfig)
import Motorsport.Class as Class
import Motorsport.Driver exposing (Driver)
import Motorsport.Instant as Instant exposing (Instant)
import Motorsport.MiniSector as MiniSector exposing (MiniSectors)
import Motorsport.Race as Race
import Motorsport.Race.Car as Car
import Motorsport.Sector exposing (BySector)
import Motorsport.Wec.Class as WecClass
import Motorsport.Wec.Era exposing (Era)
import Set


{-| Less than the file states, and the omissions are the point.

`finishedAt` is the file's `race.duration`: how long the race ran, which is past
its `timeLimit`, the flag falling on a lap already under way. Playback runs to
the one and the regulations are measured against the other.

The `race` object also states the lap the leader finished on; the app works that
out for itself from the laps it goes on to load, and having it arrive twice would
only give the two answers a chance to disagree. `startedAt` has nothing showing a
time of day to read it yet. `season` is what picks the `Era` this decoder is
built with, so it has to be known before the request goes out.

`name` and `date` say which round this is, which the calendar had already
settled by telling the app which file to fetch. The file still states them, for
a reader who has only the file.

What is left is `track`, the whole of what this app knows about the circuit.

-}
type alias Event =
    { timeLimit : Instant
    , finishedAt : Instant
    , track : Track
    , startingGrid : StartingGrid
    , index : Race.Index
    , announcements : List WecLaps.Announced
    }


{-| The circuit as the summary describes it: which circuit it is, and how the
lap divides -- what a drawing is told, and which drawing it is told to.
[`Tracker.onCircuit`](Motorsport-Chart-Tracker#onCircuit) draws a circuit the app
has a map of, with the direction that map's survey carries;
[`Tracker.fromConfig`](Motorsport-Chart-Tracker#fromConfig) draws every other as
the ring.

`circuit` is the calendar file's word for the ground the round was run on, carried
through to the summary as `track.circuit`. What the app asks it is only "is there a
drawing of this", and a name it has never had one for is the ring, which is the answer
`Nothing` gives too.

-}
type alias Track =
    { circuit : Maybe String
    , config : TrackConfig
    }


type alias StartingGrid =
    { basis : Basis
    , entries : List StartingGridEntry
    }


{-| What the order in `entries` came from, and so how much of it to believe. The
timing feed carries no qualifying result, so the CLI's readings are estimates.

`Unrecognized` is a basis written by a CLI newer than this app, carried through
as it was read. Collapsing it into `Unknown` would be a lie in the one direction
that matters, since the basis most likely to arrive next is a published grid —
the exact answer, read as the least trustworthy one.

-}
type Basis
    = Lap1S1
    | Lap1Elapsed
    | Unknown
    | Unrecognized String


{-| `position` runs 1..n over the entries, which are in that order.
-}
type alias StartingGridEntry =
    { position : Int
    , car : Car.Metadata
    }



-- DECODER


eventDecoder : Era -> Manufacturers -> (Car.CarNumber -> Maybe String) -> Decoder Event
eventDecoder era manufacturers carImageUrl =
    Decode.map6 Event
        (field "race" (field "timeLimit" Instant.decoder))
        (field "race" (field "duration" Instant.decoder))
        (field "track" trackDecoder)
        (field "startingGrid" (startingGridDecoder era manufacturers carImageUrl))
        (field "index" Race.indexDecoder)
        (field "index" (field "announcements" (list WecLaps.announcedDecoder)))


{-| Two keys the CLI leaves out when it has nothing to say, and `optional`
rather than `oneOf` is what tells that apart from a key it wrote wrong. `oneOf`
cannot: a `miniSectors` array one entry short of the circuit's lines would fall
through to the same branch a missing one does, and Le Mans would quietly draw as
a circuit that is not split that far.

Left out, the two mean different things. A round with no `miniSectors`
genuinely has none to draw. A round with no `circuit` ran at a circuit the CLI
has no name for, which is the same answer as a name this app has no drawing of:
the ring.

Written wrong, both mean the same thing: this app and the CLI that wrote the
file disagree about the shape of it, which is not a thing to carry on from
-- `sectors` beside them has always failed the event for it.

-}
trackDecoder : Decoder Track
trackDecoder =
    Decode.succeed
        (\circuit sectors rawMiniSectors ->
            ( circuit, sectors, rawMiniSectors )
        )
        |> optional "circuit" (Decode.map Just Decode.string) Nothing
        |> required "sectors" bySectorDecoder
        |> optional "miniSectors" (Decode.map Just Decode.value) Nothing
        |> Decode.andThen readTrack


{-| The shares are read off a `Decode.value`, which cannot fail, so the
`optional` above only ever stands in for a key that is not there at all: shares
a round cannot be drawn from fail the event.

An ordered array has no totality to catch a line that is not there, so the two
shapes a fifteen-key object could not express are refused here instead: no
entries at all, and a name twice, which would place two stretches of the lap
under one name.

-}
readTrack : ( Maybe String, BySector Share, Maybe Decode.Value ) -> Decoder Track
readTrack ( circuit, sectors, rawMiniSectors ) =
    let
        shares =
            case rawMiniSectors of
                Nothing ->
                    Ok NoMiniSectors

                Just value ->
                    Decode.decodeValue miniSectorsDecoder value
                        |> Result.map MiniSectorShares
                        |> Result.mapError Decode.errorToString
    in
    case shares of
        Ok miniSectors ->
            Decode.succeed
                { circuit = circuit
                , config = { sectors = sectors, miniSectors = miniSectors }
                }

        Err problem ->
            Decode.fail problem


shareDecoder : Decoder Share
shareDecoder =
    Decode.map2 Share
        (field "start" float)
        (field "share" float)


bySectorDecoder : Decoder (BySector Share)
bySectorDecoder =
    Decode.succeed BySector
        |> required "s1" shareDecoder
        |> required "s2" shareDecoder
        |> required "s3" shareDecoder


miniSectorsDecoder : Decoder (MiniSectors Share)
miniSectorsDecoder =
    Decode.list namedShareDecoder
        |> Decode.andThen
            (\entries ->
                let
                    named =
                        MiniSector.names entries
                in
                if List.isEmpty entries then
                    Decode.fail "track.miniSectors has no entries"

                else if List.length named /= Set.size (Set.fromList named) then
                    Decode.fail "track.miniSectors names a mini-sector twice"

                else
                    Decode.succeed entries
            )


namedShareDecoder : Decoder { name : String, value : Share }
namedShareDecoder =
    Decode.map2 (\name share -> { name = name, value = share })
        (field "name" string)
        shareDecoder


startingGridDecoder : Era -> Manufacturers -> (Car.CarNumber -> Maybe String) -> Decoder StartingGrid
startingGridDecoder era manufacturers carImageUrl =
    Decode.map2 StartingGrid
        (field "basis" basisDecoder)
        (field "entries" (list (startingGridEntryDecoder era manufacturers carImageUrl)))


basisDecoder : Decoder Basis
basisDecoder =
    string
        |> Decode.map
            (\raw ->
                case raw of
                    "lap1_s1" ->
                        Lap1S1

                    "lap1_elapsed" ->
                        Lap1Elapsed

                    "unknown" ->
                        Unknown

                    other ->
                        Unrecognized other
            )


startingGridEntryDecoder : Era -> Manufacturers -> (Car.CarNumber -> Maybe String) -> Decoder StartingGridEntry
startingGridEntryDecoder era manufacturers carImageUrl =
    Decode.map2 StartingGridEntry
        (field "position" int)
        (field "car" (carMetadataDecoder era manufacturers carImageUrl))


carMetadataDecoder : Era -> Manufacturers -> (Car.CarNumber -> Maybe String) -> Decoder Car.Metadata
carMetadataDecoder era manufacturers carImageUrl =
    Decode.succeed
        (\carNumber drivers class group team manufacturer ->
            { carNumber = carNumber
            , drivers = drivers
            , class = class
            , group = group
            , team = team
            , manufacturer = Manufacturer.fromName manufacturers { name = manufacturer, carNumber = carNumber }
            , imageUrl = carImageUrl carNumber
            }
        )
        |> required "carNumber" string
        |> required "drivers" (Decode.list (field "name" Driver.decoder))
        |> required "class" (string |> Decode.map (Class.fromString (WecClass.grid era)))
        |> required "group" string
        |> required "team" string
        |> required "manufacturer" string
