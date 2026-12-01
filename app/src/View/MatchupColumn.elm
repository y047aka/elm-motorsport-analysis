module View.MatchupColumn exposing (view)

{-| A matchup of cars as a column of the strip: the cars a battle held when it was opened, side by side, however the race has moved them since.

A car's column measures one car against whoever runs beside it at the moment; this keeps to the cars it was given, so a fight can be followed past the lap it broke up on.

@docs view

-}

import Html exposing (Html, div, text)
import Html.Attributes exposing (attribute, class)
import Motorsport.Analysis.Battles exposing (Duel)
import Motorsport.Race.Car exposing (CarNumber)
import Motorsport.Race.Snapshot as Snapshot exposing (CarAt, Snapshot)
import UI.Shadcn.Card as Card
import View.BattleRow as BattleRow
import View.CarDetail.Header as Header


{-| What the column is given: the messages are held as they are handed over, so pass message constructors.
-}
type alias Config msg =
    { onSelect : CarNumber -> msg
    , onReveal : CarNumber -> msg
    , withColumns : List CarNumber
    , onClose : Maybe msg
    , grip : Maybe (Html msg)
    }


{-| The cars in the order they were opened with, which is the order the matchup is named and measured in; a car the field no longer holds is left out.

The visual tests locate the column by `data-matchup-column`.

-}
view : Config msg -> Snapshot -> List CarNumber -> Html msg
view config snapshot carNumbers =
    let
        cars =
            List.filterMap (\carNumber -> Snapshot.get carNumber snapshot) carNumbers
    in
    Card.card
        [ attribute "data-matchup-column" "" ]
        [ div [ class "flex-1 min-h-0 grid grid-rows-[minmax(0,1fr)]" ]
            [ Card.content []
                [ div [ class "h-full min-h-0 grid grid-rows-[auto_minmax(0,1fr)] gap-y-1.5" ]
                    [ head config cars
                    , div [ class "min-h-0 overflow-y-auto grid auto-rows-min content-start gap-y-3" ]
                        [ section "Now" (now config snapshot cars) ]
                    ]
                ]
            ]
        ]


head : Config msg -> List CarAt -> Html msg
head config cars =
    div [ class "flex items-center gap-x-2" ]
        [ div [ class "min-w-0 truncate text-xs font-semibold tracking-tight" ]
            [ text (String.join " vs " (List.map (\car -> "#" ++ car.metadata.carNumber) cars)) ]
        , div [ class "ms-auto flex items-start gap-x-1" ]
            (List.filterMap identity [ config.grip, Maybe.map Header.closeButton config.onClose ])
        ]


section : String -> Html msg -> Html msg
section title content =
    div [ class "grid gap-y-1" ]
        [ div [ class "text-[9px] uppercase tracking-[0.03em] text-muted-foreground" ] [ text title ]
        , content
        ]


{-| The cars as they run now, the one in front first, each but the first with the gap to the one ahead of it among them.

Two of them can be laps apart by now, or one of them in the lane; such a pair has no gap on the road, and the row behind draws none.

-}
now : Config msg -> Snapshot -> List CarAt -> Html msg
now config snapshot cars =
    let
        running =
            List.sortBy (.standing >> .position) cars

        duelOf ahead behind =
            Snapshot.gapBetween ahead behind snapshot
                |> Maybe.map (\gap -> { ahead = ahead, behind = behind, gap = gap })

        chasing : List (Maybe Duel)
        chasing =
            Nothing :: List.map2 duelOf running (List.drop 1 running)

        picks =
            { onSelect = config.onSelect
            , onReveal = config.onReveal
            , withColumns = config.withColumns
            }
    in
    div [ class "grid gap-y-px" ]
        (List.map2 (BattleRow.view picks (Snapshot.lapHistory snapshot)) running chasing)
