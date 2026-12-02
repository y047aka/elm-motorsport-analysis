module View.MatchupColumn.Row exposing (Picks, view)

{-| A car of a matchup as a row, laid out as a class's column lays one: its class place, its badge, the driver over the team, the gap to the car it chases with which way it has been going, and, where it has been closing, how soon it would be on that car were it to keep closing so.

@docs Picks, view

-}

import Html exposing (Html, button, div, span, text)
import Html.Attributes exposing (class, title)
import Motorsport.Analysis.Battles as Battles exposing (Duel, Trend(..))
import Motorsport.Driver as Driver
import Motorsport.Duration as Duration
import Motorsport.Gap as Gap
import Motorsport.Race.Car exposing (CarNumber)
import Motorsport.Race.LapHistory exposing (LapHistory)
import Motorsport.Race.Snapshot exposing (CarAt)
import Motorsport.Simulation.Pace.Catch as Catch
import View.CarNumberBadge as CarNumberBadge
import View.CarRow as CarRow


{-| What a press on a row does, as [`View.CarRow.press`](View-CarRow#press) takes it, and which cars have columns already.
-}
type alias Picks msg =
    { onSelect : CarNumber -> msg
    , onReveal : CarNumber -> msg
    , withColumns : List CarNumber
    }


view : Picks msg -> LapHistory -> CarAt -> Maybe Duel -> Html msg
view config history item chasing =
    row config item (Maybe.map (\duel -> ( duel, Battles.trend (Battles.trendLaps duel.behind) history duel )) chasing)


{-| The car's photograph down the right edge, and the laps to a catch beside the trend.
-}
row : Picks msg -> CarAt -> Maybe ( Duel, Maybe Trend ) -> Html msg
row config item chasing =
    button
        (CarRow.press config (List.member item.metadata.carNumber config.withColumns) item
            ++ [ class "w-full grid grid-cols-[0.875rem_1.625rem_minmax(0,1fr)_4.25rem_5.25rem] items-start gap-x-[3px] gap-y-[2px] px-0.5 py-[2px] rounded text-left transition-colors cursor-pointer" ]
        )
        [ div [ class "col-start-1 row-span-2 self-center text-[10px] tabular-nums text-right text-muted-foreground" ]
            [ text (String.fromInt item.standing.positionInClass) ]
        , div [ class "col-start-2 row-span-2 self-center" ] [ CarNumberBadge.viewCompact item.metadata ]
        , div [ class "col-start-3 min-w-0 truncate ps-1.5 text-[11px] font-semibold leading-[18px] tracking-tight" ]
            [ text (Driver.initialsAndSurname item.currentDriver) ]
        , div [ class "col-start-4 justify-self-end text-[10px] leading-[18px] tabular-nums whitespace-nowrap" ]
            [ text (chasing |> Maybe.map (Tuple.first >> .gap >> Gap.seconds >> Gap.toString) |> Maybe.withDefault "") ]
        , div [ class "col-start-3 row-start-2 min-w-0 truncate ps-1.5 text-[11px] leading-[18px] text-muted-foreground" ]
            [ text item.metadata.team ]
        , trendView (catchOf chasing) (Maybe.andThen Tuple.second chasing)
        , CarRow.portrait item
        ]


{-| Which way the gap has been going, in the colours a lap's change wears: green where it came down, and the laps to a catch after it where they are written beside it.
-}
trendView : Maybe Int -> Maybe Trend -> Html msg
trendView catch trend =
    let
        drawn word colour note =
            div
                [ class ("col-start-4 row-start-2 justify-self-end text-[10px] leading-[18px] tabular-nums whitespace-nowrap " ++ colour)
                , title (note ++ (catch |> Maybe.map (\count -> " · on the car ahead in " ++ lapsText count ++ " at this rate") |> Maybe.withDefault ""))
                ]
                (text word
                    :: (case catch of
                            Just count ->
                                [ span [ class "ms-1 text-muted-foreground" ] [ text (String.fromInt count ++ "L") ] ]

                            Nothing ->
                                []
                       )
                )
    in
    case trend of
        Just (Closing perLap) ->
            drawn ("▼" ++ Duration.toString perLap) "text-green-500" ("Closing by " ++ Duration.toString perLap ++ "s a lap")

        Just (Opening perLap) ->
            drawn ("▲" ++ Duration.toString perLap) "text-red-500" ("Opening by " ++ Duration.toString perLap ++ "s a lap")

        Just Holding ->
            drawn "=" "text-muted-foreground" "Holding"

        Nothing ->
            text ""


catchOf : Maybe ( Duel, Maybe Trend ) -> Maybe Int
catchOf chasing =
    case chasing of
        Just ( duel, Just (Closing perLap) ) ->
            Catch.laps { gap = duel.gap, closingPerLap = perLap }

        _ ->
            Nothing


lapsText : Int -> String
lapsText count =
    if count == 1 then
        "1 lap"

    else
        String.fromInt count ++ " laps"
