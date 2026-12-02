module View.MatchupColumn exposing (view)

{-| A matchup of cars as a column of the strip: the cars a battle held when it was opened, side by side, however the race has moved them since.

A car's column measures one car against whoever runs beside it at the moment; this keeps to the cars it was given, so a fight can be followed past the lap it broke up on.

The gap and the lap times are counted back from the last lap the first car finished.

@docs view

-}

import Html exposing (Html, div, span, text)
import Html.Attributes exposing (attribute, class)
import List.Extra
import Motorsport.Analysis.Duel exposing (Duel)
import Motorsport.Analysis.Energy as Energy
import Motorsport.Analysis.Stint as AnalysisStint
import Motorsport.Chart.Common as ChartCommon
import Motorsport.Chart.GapChart as GapChart
import Motorsport.Chart.LapTrace as LapTrace
import Motorsport.Chart.Tracker as TrackerChart
import Motorsport.LapRange exposing (LapRange)
import Motorsport.Race.Car exposing (CarNumber)
import Motorsport.Race.LapHistory as LapHistory exposing (LapHistory)
import Motorsport.Race.Snapshot as Snapshot exposing (CarAt, Snapshot)
import UI.Shadcn.Card as Card
import View.CarDetail.Header as Header
import View.CarNumberBadge as CarNumberBadge
import View.EnergyBar as EnergyBar
import View.MatchupColumn.Dominance as Dominance
import View.MatchupColumn.Row as Row


{-| What the column is given: the messages are held as they are handed over, so pass message constructors.
-}
type alias Config msg =
    { onSelect : CarNumber -> msg
    , onReveal : CarNumber -> msg
    , withColumns : List CarNumber
    , energy : Energy.Table
    , track : TrackerChart.Track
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

        history =
            Snapshot.lapHistory snapshot
    in
    Card.card
        [ attribute "data-matchup-column" "" ]
        [ div [ class "flex-1 min-h-0 grid grid-rows-[minmax(0,1fr)]" ]
            [ Card.content []
                [ div [ class "h-full min-h-0 grid grid-rows-[auto_minmax(0,1fr)] gap-y-1.5" ]
                    [ head config cars
                    , div [ class "min-h-0 overflow-y-auto grid auto-rows-min content-start gap-y-3" ]
                        [ section "Now" (now config snapshot cars)
                        , gapSection snapshot cars
                        , lapsSection history cars
                        , section "Track dominance, this run's clean laps" (Dominance.view config.track history (patterned cars))
                        , section "Strategy" (strategyTable config.energy history cars)
                        ]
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
        (List.map2 (Row.view picks (Snapshot.lapHistory snapshot)) running chasing)



-- STRETCHES


{-| The last `count` laps the first car has finished.
-}
lastLaps : Int -> List CarAt -> LapRange
lastLaps count cars =
    let
        last =
            List.head cars
                |> Maybe.map (.standing >> .lapsCompleted)
                |> Maybe.withDefault 0
    in
    { first = max 1 (last - count + 1), last = last }


chartLaps : Int
chartLaps =
    20



-- GAP


lapsSection : LapHistory -> List CarAt -> Html msg
lapsSection history cars =
    section ("Lap times, last " ++ String.fromInt chartLaps ++ " laps, quicker up")
        (LapTrace.view (lastLaps chartLaps cars) history (patterned cars)
            |> Maybe.withDefault (empty "No lap run at pace yet.")
        )


{-| Each car with the pattern its line and its paint are drawn in: its maker's colour, broken where a car before it in the matchup already wears that colour.
-}
patterned : List CarAt -> List { car : CarAt, pattern : ChartCommon.Pattern }
patterned cars =
    List.map2 (\car pattern -> { car = car, pattern = pattern })
        cars
        (ChartCommon.patterns (List.map (.metadata >> .manufacturer >> .color) cars))


gapSection : Snapshot -> List CarAt -> Html msg
gapSection snapshot cars =
    section ("Gap to the cars around them, last " ++ String.fromInt chartLaps ++ " laps")
        (GapChart.gapAmongView (lastLaps chartLaps cars) snapshot { drawn = patterned cars, among = around snapshot cars }
            |> Maybe.withDefault (empty "No laps to measure yet.")
        )


{-| The class-mates from two ahead of the matchup's leading car to two behind its last, the cars between them included: the group its gaps are measured against.
-}
around : Snapshot -> List CarAt -> List CarAt
around snapshot cars =
    let
        classCars =
            List.head cars
                |> Maybe.map (\car -> Snapshot.inClass car.metadata.class snapshot)
                |> Maybe.withDefault []

        places =
            List.filterMap
                (\car -> List.Extra.findIndex (\other -> other.metadata.carNumber == car.metadata.carNumber) classCars)
                cars
    in
    case ( List.minimum places, List.maximum places ) of
        ( Just front, Just back ) ->
            classCars
                |> List.drop (max 0 (front - aroundReach))
                |> List.take (back - max 0 (front - aroundReach) + aroundReach + 1)

        _ ->
            cars


aroundReach : Int
aroundReach =
    2


{-| How far into its run each car is, how many times it has stopped, and how much of its energy it has left -- the standings' reading of it -- a car to a row.
-}
strategyTable : Energy.Table -> LapHistory -> List CarAt -> Html msg
strategyTable energy history cars =
    let
        rowClass =
            "grid grid-cols-[3.125rem_2.5rem_2.5rem_minmax(0,1fr)] items-center gap-x-2 text-[10px] leading-[18px] tabular-nums"

        heading word =
            div [ class "text-right text-muted-foreground" ] [ text word ]

        stintOf car =
            case (AnalysisStint.summarize (LapHistory.get car.metadata.carNumber history)).current of
                Just stint ->
                    text (String.fromInt stint.lapCount ++ "L")

                Nothing ->
                    span [ class "text-muted-foreground" ] [ text "pit" ]
    in
    div [ class "grid gap-y-px" ]
        (div [ class rowClass ]
            [ div [] []
            , heading "Stint"
            , heading "Stops"
            , div [ class "text-muted-foreground" ] [ text "Energy" ]
            ]
            :: List.map
                (\car ->
                    div [ class rowClass ]
                        [ CarNumberBadge.viewRow car.metadata
                        , div [ class "text-right" ] [ stintOf car ]
                        , div [ class "text-right" ] [ text (String.fromInt car.pitStops) ]
                        , EnergyBar.bar (Energy.level car.metadata.carNumber car.standing.lapsCompleted energy)
                        ]
                )
                cars
        )


empty : String -> Html msg
empty words =
    div [ class "text-[11px] text-muted-foreground" ] [ text words ]
