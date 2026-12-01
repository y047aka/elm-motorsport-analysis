module Data.Wec.Calendar exposing
    ( Calendar, Season, Round
    , decoder, findRound, url
    )

{-| The rounds there are.

Every other file the CLI writes is one race. This is the list of them, and the
only thing the app can consult before it knows which race it wants.

It arrives as `Generated.Calendar.Wec`, written by `app/codegen` from the export's `index.json`.

@docs Calendar, Season, Round
@docs decoder, findRound, url

-}

import Json.Decode as Decode exposing (Decoder, field, int, list, string)


{-| The seasons, newest first. The order is the file's, not this app's to sort:
being the latest season is what being first here means.
-}
type alias Calendar =
    List Season


{-| The rounds are in the order the season ran them.
-}
type alias Season =
    { season : Int
    , rounds : List Round
    }


{-| The file names are read, not built. The app could work them out from the
season and the id, but that rule would then be written down twice -- here and in
the CLI that writes the files -- with nothing to notice when the two stop
agreeing.

They are relative to the calendar itself, and [`url`](#url) says where that is served from.

-}
type alias Round =
    { id : String
    , name : String
    , date : String
    , summary : String
    , laps : String
    , timeline : String
    }


{-| Where a round's file is served from, given the series the URL names.

One root serves every deployment: the dev server answers `/api/<series>` from its own files when no server is up, and a build with no server behind it puts the same files where `/api/<series>` reaches them.

-}
url : String -> String -> String
url series path =
    "/api/" ++ series ++ "/" ++ path


{-| A path that starts at a root fails the read: it is a calendar written before the paths became relative, and `url` would put a second root in front of it.
-}
decoder : Decoder Calendar
decoder =
    field "seasons" (list seasonDecoder)


seasonDecoder : Decoder Season
seasonDecoder =
    Decode.map2 Season
        (field "season" int)
        (field "rounds" (list roundDecoder))


roundDecoder : Decoder Round
roundDecoder =
    Decode.map6 Round
        (field "id" string)
        (field "name" string)
        (field "date" string)
        (relative "summary")
        (relative "laps")
        (relative "timeline")


relative : String -> Decoder String
relative name =
    field name string
        |> Decode.andThen
            (\path ->
                if String.startsWith "/" path then
                    Decode.fail (path ++ " is not relative to the calendar")

                else
                    Decode.succeed path
            )


{-| The round a URL is asking for, if there is one. `Nothing` has one meaning: no round of that season answers to that id.

The season is matched as the string the URL carried, so `/wec/02025/spa_6h` is
not this round.

-}
findRound : { season : String, event : String } -> Calendar -> Maybe ( Season, Round )
findRound params calendar =
    calendar
        |> List.filter (\season -> String.fromInt season.season == params.season)
        |> List.concatMap (\season -> List.map (Tuple.pair season) season.rounds)
        |> List.filter (\( _, round ) -> round.id == params.event)
        |> List.head
