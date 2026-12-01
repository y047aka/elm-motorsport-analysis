module Data.Wec.Calendar exposing
    ( Calendar, Season, Round
    , files, decoder, findRound
    )

{-| The rounds there are.

The list of the races, and the only thing the app can consult before it knows which race it wants.

It arrives as `Generated.Calendar.Wec`, written by `app/codegen` from `data/wec/calendar.json`.

@docs Calendar, Season, Round
@docs files, decoder, findRound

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


type alias Round =
    { id : String
    , name : String
    , date : String
    }


{-| Where a round's three files are served from, given the series the URL names.

The names are the HTTP API's: `Server.Api.route` reads them, and `Cli.FileTask` writes the export under the same ones, so a bundle with no server behind it places the files where these resolve.

-}
files : String -> Int -> Round -> { summary : String, laps : String, timeline : String }
files series season round =
    let
        stem =
            "/api/" ++ series ++ "/" ++ String.fromInt season ++ "/" ++ round.id
    in
    { summary = stem ++ ".json"
    , laps = stem ++ "_laps.jsonl"
    , timeline = stem ++ "_timeline.jsonl"
    }


{-| Reading `data/wec/calendar.json`: its series, and its seasons.
-}
decoder : Decoder { series : String, calendar : Calendar }
decoder =
    Decode.map2 (\series calendar -> { series = series, calendar = calendar })
        (field "series" string)
        (field "seasons" (list seasonDecoder))


seasonDecoder : Decoder Season
seasonDecoder =
    Decode.map2 Season
        (field "season" int)
        (field "rounds" (list roundDecoder))


roundDecoder : Decoder Round
roundDecoder =
    Decode.map3 Round
        (field "id" string)
        (field "name" string)
        (field "date" string)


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
