module View.BattleRow exposing (Picks, Layout(..), view)

{-| A car of a battle as a row: its class place, its badge, the driver over the team, the gap to the car it chases with which way it has been going, and, where it has been closing, how soon it would be on that car were it to keep closing so.

The battle column and a matchup's column both draw their cars this way.

@docs Picks, Layout, view

-}

import Html exposing (Html, button, div, img, span, text)
import Html.Attributes exposing (alt, attribute, class, src, style, title)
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
view : Layout -> Picks msg -> LapHistory -> CarAt -> Maybe Duel -> Html msg
view layout config history item chasing =
    row layout config item (Maybe.map (\duel -> ( duel, Battles.trend (recentLaps duel.behind) history duel )) chasing)


{-| How much of the row the car gets. `WithPortrait` is the row a class's column draws, the car's photograph down the right edge, and the laps to a catch beside the trend rather than in a track of their own.
-}
type Layout
    = Compact
    | WithPortrait


row : Layout -> Picks msg -> CarAt -> Maybe ( Duel, Maybe Trend ) -> Html msg
row layout config item chasing =
    let
        catch =
            catchOf chasing

        trend =
            Maybe.andThen Tuple.second chasing
    in
    button
        (rowButton config item
            ++ [ class
                    (case layout of
                        Compact ->
                            "w-full grid grid-cols-[0.875rem_1.625rem_minmax(0,1fr)_3.375rem_2.75rem] items-start gap-x-[3px] gap-y-[2px] px-0.5 py-[2px] rounded text-left transition-colors cursor-pointer"

                        WithPortrait ->
                            "w-full grid grid-cols-[0.875rem_1.625rem_minmax(0,1fr)_4.25rem_5.25rem] items-start gap-x-[3px] gap-y-[2px] px-0.5 py-[2px] rounded text-left transition-colors cursor-pointer"
                    )
               ]
        )
        ([ div [ class "col-start-1 row-span-2 self-center text-[10px] tabular-nums text-right text-muted-foreground" ]
            [ text (String.fromInt item.standing.positionInClass) ]
         , div [ class "col-start-2 row-span-2 self-center" ] [ CarNumberBadge.viewCompact item.metadata ]
         , div [ class "col-start-3 min-w-0 truncate ps-1.5 text-[11px] font-semibold leading-[18px] tracking-tight" ]
            [ text (Driver.initialsAndSurname item.currentDriver) ]
         , div [ class "col-start-4 justify-self-end text-[10px] leading-[18px] tabular-nums whitespace-nowrap" ]
            [ text (chasing |> Maybe.map (Tuple.first >> .gap >> Gap.seconds >> Gap.toString) |> Maybe.withDefault "") ]
         , div [ class "col-start-3 row-start-2 min-w-0 truncate ps-1.5 text-[11px] leading-[18px] text-muted-foreground" ]
            [ text item.metadata.team ]
         ]
            ++ (case layout of
                    Compact ->
                        [ trendView Nothing trend, catchView catch ]

                    WithPortrait ->
                        [ trendView catch trend, portrait item ]
               )
        )


{-| The car side on, as a class's column draws it, and nothing where the round has no photograph for it.
-}
portrait : CarAt -> Html msg
portrait item =
    case item.metadata.imageUrl of
        Just url ->
            img
                [ src url
                , alt (item.metadata.carNumber ++ " " ++ item.metadata.team)
                , class "col-start-5 row-span-2 self-center justify-self-end h-7 w-[5.25rem] object-contain"
                ]
                []

        Nothing ->
            text ""


{-| Which way the gap has been going, in the colours a lap's change wears: green where it came down, and the laps to a catch after it where they are written beside it.
-}
trendView : Maybe Int -> Maybe Trend -> Html msg
trendView catch trend =
    let
        drawn word colour note =
            div
                [ class ("col-start-4 row-start-2 justify-self-end text-[10px] leading-[18px] tabular-nums whitespace-nowrap " ++ colour)
                , title (note ++ (catch |> Maybe.map (\count -> " · on the car ahead in " ++ lapsText count ++ " at this rate") |> Maybe.withDefault ""))
                , attribute "data-battle-trend" ""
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


catchView : Maybe Int -> Html msg
catchView catch =
    div [ class "col-start-5 row-span-2 self-center justify-self-end text-[10px] leading-none tabular-nums whitespace-nowrap text-muted-foreground" ]
        (case catch of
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
