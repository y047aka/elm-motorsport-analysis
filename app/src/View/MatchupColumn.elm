module View.MatchupColumn exposing (view)

{-| A matchup of cars as a column of the strip: the cars a battle held when it was opened, side by side, however the race has moved them since.

A car's column measures one car against whoever runs beside it at the moment; this keeps to the cars it was given, so a fight can be followed past the lap it broke up on.

Below the cars as they run now: the gap between them lap by lap, the laps they have just run, where on the lap each is quicker, and where each stands on its stint and its energy.
Every stretch is counted back from the last lap the first car finished, which is the car the gaps are measured to.

@docs view

-}

import Dict
import Html exposing (Html, div, text)
import Html.Attributes exposing (attribute, class, style, title)
import Motorsport.Analysis.Battles exposing (Duel)
import Motorsport.Analysis.Energy as Energy
import Motorsport.Analysis.Pace as Pace
import Motorsport.Analysis.Stint as AnalysisStint
import Motorsport.Chart.GapChart as GapChart
import Motorsport.Duration as Duration exposing (Duration)
import Motorsport.Lap as Lap exposing (Lap)
import Motorsport.LapRange as LapRange exposing (LapRange)
import Motorsport.Race.Car exposing (CarNumber)
import Motorsport.Race.LapHistory as LapHistory exposing (LapHistory)
import Motorsport.Race.Snapshot as Snapshot exposing (CarAt, Snapshot)
import Motorsport.Sector as Sector
import UI.Shadcn.Card as Card
import View.BattleRow as BattleRow
import View.CarDetail.Header as Header
import View.CarNumberBadge as CarNumberBadge
import View.EnergyBar as EnergyBar


{-| What the column is given: the messages are held as they are handed over, so pass message constructors.
-}
type alias Config msg =
    { onSelect : CarNumber -> msg
    , onReveal : CarNumber -> msg
    , withColumns : List CarNumber
    , energy : Energy.Table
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
                        , section "Laps" (lapsTable history cars)
                        , section ("Best over the last " ++ String.fromInt sectorLaps ++ " laps") (sectorTable history cars)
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
        (List.map2 (BattleRow.view picks (Snapshot.lapHistory snapshot)) running chasing)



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


gapLaps : Int
gapLaps =
    20


lapsShown : Int
lapsShown =
    6


sectorLaps : Int
sectorLaps =
    10



-- GAP


gapSection : Snapshot -> List CarAt -> Html msg
gapSection snapshot cars =
    let
        reference =
            List.head cars
                |> Maybe.map (\car -> "#" ++ car.metadata.carNumber)
                |> Maybe.withDefault ""
    in
    section ("Gap to " ++ reference ++ ", last " ++ String.fromInt gapLaps ++ " laps")
        (GapChart.gapToCarView (lastLaps gapLaps cars) snapshot cars
            |> Maybe.withDefault (empty "No laps to measure yet.")
        )



-- TABLES


{-| A table with a column per car, headed by its badge, and a row per reading, labelled at the left.

The columns are as many as the cars, which no class string can be written for, so the template is a style.

-}
table : List CarAt -> List ( String, List (Html msg) ) -> Html msg
table cars rows =
    let
        template =
            style "grid-template-columns" ("2.25rem repeat(" ++ String.fromInt (List.length cars) ++ ", minmax(0, 1fr))")

        rowOf ( label, cells ) =
            div [ class "grid items-center gap-x-1 text-[10px] leading-[18px] tabular-nums", template ]
                (div [ class "text-muted-foreground whitespace-nowrap" ] [ text label ]
                    :: List.map (\cell -> div [ class "min-w-0 text-right whitespace-nowrap" ] [ cell ]) cells
                )
    in
    div [ class "grid gap-y-px" ]
        (div [ class "grid items-center gap-x-1", template ]
            (div [] []
                :: List.map (\car -> div [ class "justify-self-end" ] [ CarNumberBadge.viewCompact car.metadata ]) cars
            )
            :: List.map rowOf rows
        )


{-| Times side by side, the quickest of a row picked out. Ties are all picked out.
-}
timesRow : String -> List (Maybe Duration) -> ( String, List (Html msg) )
timesRow label times =
    let
        quickest =
            List.filterMap identity times |> List.minimum
    in
    ( label
    , List.map
        (\time ->
            case time of
                Just t ->
                    div
                        [ class
                            (if Just t == quickest && List.length (List.filterMap identity times) > 1 then
                                "font-semibold text-green-500"

                             else
                                ""
                            )
                        ]
                        [ text (Duration.toString t) ]

                Nothing ->
                    div [ class "text-muted-foreground" ] [ text "-" ]
        )
        times
    )


lapsOf : LapHistory -> LapRange -> CarAt -> List Lap
lapsOf history range car =
    LapHistory.get car.metadata.carNumber history
        |> LapRange.within range


{-| The laps just run, the latest first. A lap run through the lane or under a procedure is not raced, so its time is greyed and never the quickest.
-}
lapsTable : LapHistory -> List CarAt -> Html msg
lapsTable history cars =
    let
        range =
            lastLaps lapsShown cars

        byCar =
            List.map (\car -> lapsOf history range car |> List.map (\lap -> ( lap.lap, lap )) |> Dict.fromList) cars

        rowAt lapNumber =
            let
                laps =
                    List.map (Dict.get lapNumber) byCar

                ( label, cells ) =
                    timesRow ("L" ++ String.fromInt lapNumber)
                        (List.map
                            (Maybe.andThen
                                (\lap ->
                                    if Lap.atRacePace lap then
                                        lap.time

                                    else
                                        Nothing
                                )
                            )
                            laps
                        )
            in
            ( label
            , List.map2
                (\lap cell ->
                    case lap of
                        Just l ->
                            if Lap.atRacePace l then
                                cell

                            else
                                div [ class "text-muted-foreground", title (unraced l) ]
                                    [ text (Maybe.map Duration.toString l.time |> Maybe.withDefault "-") ]

                        Nothing ->
                            cell
                )
                laps
                cells
            )
    in
    if range.last < 1 then
        empty "No lap finished yet."

    else
        table cars (List.map rowAt (List.reverse (List.range range.first range.last)))


unraced : Lap -> String
unraced lap =
    if Lap.isRacingLap lap then
        "Run under a procedure"

    else
        "Run through the pit lane"


{-| Each sector's best and the best lap, over the stretch: where on the lap each car is the quicker.
-}
sectorTable : LapHistory -> List CarAt -> Html msg
sectorTable history cars =
    let
        range =
            lastLaps sectorLaps cars

        laps =
            List.map (\car -> LapHistory.get car.metadata.carNumber history) cars

        sectorRow sector =
            timesRow (Sector.toString sector)
                (List.map (Pace.bestSectors range >> Sector.get sector) laps)
    in
    table cars
        (List.map sectorRow Sector.all
            ++ [ timesRow "Lap" (List.map (Pace.racingTimes range >> List.minimum) laps) ]
        )


{-| How far into its run each car is, how many times it has stopped, and how much of its energy it has left -- the standings' reading of it.
-}
strategyTable : Energy.Table -> LapHistory -> List CarAt -> Html msg
strategyTable energy history cars =
    table cars
        [ ( "Stint"
          , List.map
                (\car ->
                    case (AnalysisStint.summarize (LapHistory.get car.metadata.carNumber history)).current of
                        Just stint ->
                            text (String.fromInt stint.lapCount ++ "L")

                        Nothing ->
                            div [ class "text-muted-foreground" ] [ text "pit" ]
                )
                cars
          )
        , ( "Stops", List.map (\car -> text (String.fromInt car.pitStops)) cars )
        , ( "Energy"
          , List.map
                (\car ->
                    div [ class "w-full" ]
                        [ EnergyBar.bar (Energy.level car.metadata.carNumber car.standing.lapsCompleted energy) ]
                )
                cars
          )
        ]


empty : String -> Html msg
empty words =
    div [ class "text-[11px] text-muted-foreground" ] [ text words ]
