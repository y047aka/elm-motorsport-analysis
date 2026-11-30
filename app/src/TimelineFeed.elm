module TimelineFeed exposing (Surface(..), surfaceId, fromMessages, countUpTo)

{-| The round's timeline column as the backend says it: the A2UI messages of the `_timeline.jsonl` file `Round.TimelineFeed` writes, built into a surface through `A2ui` and read by `TimelineFeed.Catalog` into what the column draws.

The race clock reveals the posts by their `elapsed`, so a surface whose posts are out of that order is refused.

@docs Surface, surfaceId, fromMessages, countUpTo

-}

import A2ui
import Array exposing (Array)
import Motorsport.Duration exposing (Duration)
import Motorsport.Instant as Instant exposing (Instant)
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
        |> Result.andThen inOrder


inOrder : Catalog.Feed -> Result String Catalog.Feed
inOrder f =
    let
        ordered p ( previous, ok ) =
            ( p.elapsed, ok && previous <= p.elapsed )
    in
    if Array.foldl ordered ( 0, True ) f.posts |> Tuple.second then
        Ok f

    else
        Err "the posts are not in the order of their elapsed time"


{-| How many posts the race clock has reached.
-}
countUpTo : Instant -> Catalog.Feed -> Int
countUpTo clock f =
    search (Instant.toDuration clock) f.posts 0 (Array.length f.posts)


search : Duration -> Array Catalog.Post -> Int -> Int -> Int
search clock all low high =
    if low >= high then
        low

    else
        let
            mid =
                low + ((high - low) // 2)
        in
        case Array.get mid all of
            Just p ->
                if p.elapsed <= clock then
                    search clock all (mid + 1) high

                else
                    search clock all low mid

            Nothing ->
                low
