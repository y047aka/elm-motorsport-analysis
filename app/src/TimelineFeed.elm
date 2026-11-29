module TimelineFeed exposing (Surface(..), surfaceId, fromJsonl)

{-| The round's timeline column as the backend says it: the `_timeline.jsonl` file `Round.TimelineFeed` writes, one A2UI message a line, read back through `A2ui` into what `TimelineFeed.Catalog` draws.

@docs Surface, surfaceId, fromJsonl

-}

import A2ui
import A2ui.Decode
import Internal.Jsonl as Jsonl
import TimelineFeed.Catalog as Catalog


{-| The surface the column draws, whether it has yet to arrive, or why it could not be read.
-}
type Surface
    = Arriving
    | Read Catalog.Feed
    | Unreadable String


{-| The surface the file builds; its messages for any other are passed over.
-}
surfaceId : String
surfaceId =
    "timeline"


{-| The whole file or nothing: a line that is no message, a message the surface cannot take and a component the catalog has none of each refuse it.
-}
fromJsonl : String -> Result String Catalog.Feed
fromJsonl body =
    Jsonl.decode A2ui.Decode.decoder body
        |> Result.andThen (A2ui.surface surfaceId)
        |> Result.andThen Catalog.fromSurface
