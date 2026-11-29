module TimelineFeed exposing (Surface(..), surfaceId, fromMessages)

{-| The round's timeline column as the backend says it: the A2UI messages of the `_timeline.jsonl` file `Round.TimelineFeed` writes, built into a surface through `A2ui` and read by `TimelineFeed.Catalog` into what the column draws.

@docs Surface, surfaceId, fromMessages

-}

import A2ui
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


{-| All the messages or nothing: a message the surface cannot take and a component the catalog has none of each refuse the surface whole.
-}
fromMessages : List A2ui.Message -> Result String Catalog.Feed
fromMessages messages =
    A2ui.surface surfaceId messages
        |> Result.andThen Catalog.fromSurface
