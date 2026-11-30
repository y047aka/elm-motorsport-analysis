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

They are read without the root they were rendered under, which [`url`](#url) puts back.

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


{-| Reading a calendar the export wrote, with every path taken off the root it was rendered under.

The file spells its paths in full because which root they were written for is the run's answer -- `/static/wec` beside the files, `/api/wec` from the server.
A path outside the root it claims is a calendar pointing at files nothing serves from where it says, so it fails the read rather than becoming a round that will not load.

-}
decoder : String -> Decoder Calendar
decoder root =
    field "seasons" (list (seasonDecoder root))


seasonDecoder : String -> Decoder Season
seasonDecoder root =
    Decode.map2 Season
        (field "season" int)
        (field "rounds" (list (roundDecoder root)))


roundDecoder : String -> Decoder Round
roundDecoder root =
    Decode.map6 Round
        (field "id" string)
        (field "name" string)
        (field "date" string)
        (underRoot root "summary")
        (underRoot root "laps")
        (underRoot root "timeline")


underRoot : String -> String -> Decoder String
underRoot root name =
    let
        prefix =
            root ++ "/"
    in
    field name string
        |> Decode.andThen
            (\path ->
                if String.startsWith prefix path then
                    Decode.succeed (String.dropLeft (String.length prefix) path)

                else
                    Decode.fail (path ++ " is not under " ++ root)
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
