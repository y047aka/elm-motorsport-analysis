module Shared.Msg exposing (Msg(..))

{-| The Shared messages are defined in their own module so that `Effect` can
refer to them without creating an import cycle with `Shared`.

@docs Msg

-}

import Data.Wec as Wec
import Data.Wec.Calendar as Calendar
import Data.Wec.CarImage exposing (CarImages)
import Data.Wec.Circuits exposing (Drawing)
import Data.Wec.Laps as WecLaps
import EventsFeed.Catalog as Catalog
import Http
import Motorsport.Race.TimelineEvent exposing (TimelineEvent)
import Motorsport.Replay as Replay


{-| The file responses carry the round they were asked for.

Nothing cancels an `Http.get`, so leaving a round mid-load leaves its responses
in flight. Untagged, one of them lands beside the next round's other file and
the two are assembled into a race that never ran.

-}
type Msg
    = CalendarLoaded (Result Http.Error Calendar.Calendar)
    | CarImagesLoaded (Result Http.Error CarImages)
    | FetchJson_Wec { season : String, event : String }
    | JsonLoaded_Wec { season : Int, id : String } (Result Http.Error Wec.Event)
    | LapsLoaded_Wec { season : Int, id : String } (Result Http.Error (List WecLaps.RawLap))
    | TimelineLoaded_Wec { season : Int, id : String } (Result Http.Error (List TimelineEvent))
    | EventsLoaded_Wec { season : Int, id : String } (Result Http.Error Catalog.Feed)
    | DrawingLoaded { season : Int, id : String } String (Result Http.Error Drawing)
    | ReplayMsg Replay.Msg
