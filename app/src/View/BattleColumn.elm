module View.BattleColumn exposing (view)

{-| The battles of the whole field as a column of the strip: every run of class-mates within `threshold` of the one ahead, the closest first.

A class's column says how its cars stand; this says where, across the classes, a place is being fought for now.
Each car is a [`BattleRow`](View-BattleRow), and each battle's head opens a matchup of its cars, to be followed in a column of their own.

@docs view

-}

import Html exposing (Html, button, div, text)
import Html.Attributes exposing (attribute, class)
import Html.Events exposing (onClick)
import Html.Keyed as Keyed
import Motorsport.Analysis.Battles as Battles exposing (Battle)
import Motorsport.Duration as Duration exposing (Duration)
import Motorsport.Race.Car exposing (CarNumber)
import Motorsport.Race.LapHistory exposing (LapHistory)
import Motorsport.Race.Snapshot as Snapshot exposing (Snapshot)
import NonEmpty exposing (NonEmpty(..))
import UI.Shadcn.Card as Card
import View.BattleRow as BattleRow
import View.CarDetail.Header as Header
import View.ClassMark as ClassMark


{-| What the column is given, as a class's column is: the messages are held as they are handed over, so pass message constructors.
-}
type alias Config msg =
    { onSelect : CarNumber -> msg
    , onReveal : CarNumber -> msg
    , onCompare : List CarNumber -> msg
    , withColumns : List CarNumber
    , onClose : Maybe msg
    , grip : Maybe (Html msg)
    }


{-| The visual tests locate the column by `data-battle-column`.
-}
view : Config msg -> Snapshot -> Html msg
view config snapshot =
    let
        battles =
            Battles.within threshold snapshot

        history =
            Snapshot.lapHistory snapshot
    in
    Card.card
        [ attribute "data-battle-column" "" ]
        [ div [ class "flex-1 min-h-0 grid grid-rows-[minmax(0,1fr)]" ]
            [ Card.content []
                [ div [ class "h-full min-h-0 grid grid-rows-[auto_minmax(0,1fr)] gap-y-1.5" ]
                    [ head config battles
                    , case battles of
                        [] ->
                            div [ class "text-[11px] text-muted-foreground" ]
                                [ text ("No class-mates within " ++ Duration.toStringToTenths threshold ++ "s of each other.") ]

                        _ ->
                            Keyed.node "div"
                                [ class "min-h-0 overflow-y-auto grid auto-rows-min content-start gap-y-2"
                                , attribute "data-battle-rows" ""
                                ]
                                (List.map (battleView config history) battles)
                    ]
                ]
            ]
        ]


head : Config msg -> List Battle -> Html msg
head config battles =
    div [ class "flex items-center gap-x-2" ]
        [ div [ class "text-xs font-semibold tracking-tight" ] [ text "Battles" ]
        , div [ class "ms-auto text-[10px] text-muted-foreground tabular-nums whitespace-nowrap" ]
            [ text (String.fromInt (List.length battles) ++ " within " ++ Duration.toStringToTenths threshold ++ "s") ]
        , div [ class "flex items-start gap-x-1" ]
            (List.filterMap identity [ config.grip, Maybe.map Header.closeButton config.onClose ])
        ]


{-| What counts as a battle, and the only figure the column offers.

Chosen against the two 2025 rounds a checkout keeps: at 2.0s about half of the laps a pair spent as a battle belonged to fights that lasted three laps or more, against under a third at 1.0s, where seven pairs in ten were gone by the next line.

-}
threshold : Duration
threshold =
    2000


{-| One battle: its class and the press that opens a matchup of its cars, then its cars from the front, each but the first with the gap to the one ahead of it.

Keyed by the car at its head, which no other battle can hold.

-}
battleView : Config msg -> LapHistory -> Battle -> ( String, Html msg )
battleView config history battle =
    let
        (NonEmpty first rest) =
            battle.duels
    in
    ( first.ahead.metadata.carNumber
    , div [ class "grid gap-y-px rounded-md border border-border p-1" ]
        (div [ class "flex items-center justify-between" ]
            [ ClassMark.name battle.class
            , compareButton config battle
            ]
            :: BattleRow.view BattleRow.Compact (picks config) history first.ahead Nothing
            :: List.map (\duel -> BattleRow.view BattleRow.Compact (picks config) history duel.behind (Just duel)) (first :: rest)
        )
    )


picks : Config msg -> BattleRow.Picks msg
picks config =
    { onSelect = config.onSelect
    , onReveal = config.onReveal
    , withColumns = config.withColumns
    }


compareButton : Config msg -> Battle -> Html msg
compareButton config battle =
    let
        carNumbers =
            List.map (.metadata >> .carNumber) (Battles.cars battle)
    in
    button
        [ class "rounded border border-border px-1.5 text-[10px] leading-4 text-muted-foreground cursor-pointer transition-colors hover:bg-accent/40"
        , attribute "aria-label" ("Compare cars " ++ String.join ", " (List.map (\carNumber -> "#" ++ carNumber) carNumbers))
        , onClick (config.onCompare carNumbers)
        ]
        [ text "Compare" ]
