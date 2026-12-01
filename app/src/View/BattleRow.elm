module View.BattleRow exposing (Picks, view)

{-| A car of a battle as a row: its class place, its badge, the driver over the team, the gap to the car it chases with which way it has been going, and, where it has been closing, how soon it would be on that car were it to keep closing so.

The battle column and a matchup's column both draw their cars this way.

@docs Picks, view

-}

import Html exposing (Html, button, div, text)
import Html.Attributes exposing (attribute, class, style, title)
import Html.Events exposing (onClick)
import Motorsport.Analysis.Battles as Battles exposing (Duel, Trend(..))
import Motorsport.Class as Class
import Motorsport.Driver as Driver
import Motorsport.Duration as Duration
import Motorsport.Gap as Gap
import Motorsport.LapRange exposing (LapRange)
import Motorsport.Race.Car exposing (CarNumber)
import Motorsport.Race.LapHistory exposing (LapHistory)
import Motorsport.Race.Snapshot exposing (CarAt)
import Motorsport.Simulation.Pace.Catch as Catch
import View.CarNumberBadge as CarNumberBadge


{-| What a press on a row does, as a row of a class's column answers it: `onSelect` and `onReveal` are held as they are handed over, so pass message constructors.
-}
type alias Picks msg =
    { onSelect : CarNumber -> msg
    , onReveal : CarNumber -> msg
    , withColumns : List CarNumber
    }


{-| The laps a trend is read over: the last five the car behind has finished, which is the stretch `Simulation.Pace.Catch`'s figures were measured on.
-}
recentLaps : CarAt -> LapRange
recentLaps behind =
    { first = max 1 (behind.standing.lapsCompleted - 4)
    , last = behind.standing.lapsCompleted
    }


{-| One car of a battle; `chasing` is the duel it is the car behind in, which the car at the head of a battle has none of.
-}
view : Picks msg -> LapHistory -> CarAt -> Maybe Duel -> Html msg
view config history item chasing =
    row config item (Maybe.map (\duel -> ( duel, Battles.trend (recentLaps duel.behind) history duel )) chasing)


row : Picks msg -> CarAt -> Maybe ( Duel, Maybe Trend ) -> Html msg
row config item chasing =
    button
        (rowButton config item ++ [ class rowClass ])
        [ div [ class "col-start-1 row-span-2 self-center text-[10px] tabular-nums text-right text-muted-foreground" ]
            [ text (String.fromInt item.standing.positionInClass) ]
        , div [ class "col-start-2 row-span-2 self-center" ] [ CarNumberBadge.viewCompact item.metadata ]
        , div [ class "col-start-3 min-w-0 truncate ps-1.5 text-[11px] font-semibold leading-[18px] tracking-tight" ]
            [ text (Driver.initialsAndSurname item.currentDriver) ]
        , div [ class "col-start-4 justify-self-end text-[10px] leading-[18px] tabular-nums whitespace-nowrap" ]
            [ text (chasing |> Maybe.map (Tuple.first >> .gap >> Gap.seconds >> Gap.toString) |> Maybe.withDefault "") ]
        , div [ class "col-start-3 row-start-2 min-w-0 truncate ps-1.5 text-[11px] leading-[18px] text-muted-foreground" ]
            [ text item.metadata.team ]
        , trendView (Maybe.andThen Tuple.second chasing)
        , catchView chasing
        ]


{-| Which way the gap has been going, in the colours a lap's change wears: green where it came down.
-}
trendView : Maybe Trend -> Html msg
trendView trend =
    let
        drawn word colour note =
            div
                [ class ("col-start-4 row-start-2 justify-self-end text-[10px] leading-[18px] tabular-nums whitespace-nowrap " ++ colour)
                , title note
                , attribute "data-battle-trend" ""
                ]
                [ text word ]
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


catchView : Maybe ( Duel, Maybe Trend ) -> Html msg
catchView chasing =
    let
        laps =
            case chasing of
                Just ( duel, Just (Closing perLap) ) ->
                    Catch.laps { gap = duel.gap, closingPerLap = perLap }

                _ ->
                    Nothing
    in
    div [ class "col-start-5 row-span-2 self-center justify-self-end text-[10px] leading-none tabular-nums whitespace-nowrap text-muted-foreground" ]
        (case laps of
            Just count ->
                [ div [ title ("On the car ahead in " ++ lapsText count ++ " at this rate") ] [ text (lapsText count) ] ]

            Nothing ->
                []
        )


lapsText : Int -> String
lapsText count =
    if count == 1 then
        "1 lap"

    else
        String.fromInt count ++ " laps"


{-| The tracks: the class place and the compact badge, each held two lines; the driver over the team; the gap over its trend; and the laps to a catch.
-}
rowClass : String
rowClass =
    "w-full grid grid-cols-[0.875rem_1.625rem_minmax(0,1fr)_3.375rem_2.75rem] items-start gap-x-[3px] gap-y-[2px] px-0.5 py-[2px] rounded text-left transition-colors cursor-pointer"


{-| A row of a class's column answers a press the same way: a car with no column is picked, and one with a column already is revealed.
-}
rowButton : Picks msg -> CarAt -> List (Html.Attribute msg)
rowButton config item =
    let
        carNumber =
            item.metadata.carNumber

        picked =
            List.member carNumber config.withColumns
    in
    [ attribute "aria-label" ("Car #" ++ carNumber ++ " in " ++ Class.toString item.metadata.class)
    , attribute "aria-pressed"
        (if picked then
            "true"

         else
            "false"
        )
    , title (item.metadata.team ++ " · " ++ Driver.initialsAndSurname item.currentDriver)
    ]
        ++ (if picked then
                [ style "background-color"
                    ("color-mix(in oklch, " ++ item.metadata.manufacturer.color ++ " 25%, transparent)")
                , onClick (config.onReveal carNumber)
                ]

            else
                [ onClick (config.onSelect carNumber)
                , class "hover:bg-accent/40"
                ]
           )
