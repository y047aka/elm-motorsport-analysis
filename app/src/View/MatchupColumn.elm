module View.MatchupColumn exposing (view)

{-| A matchup of cars as a column of the strip: the cars a battle held when it was opened, side by side, however the race has moved them since.

A car's column measures one car against whoever runs beside it at the moment; this keeps to the cars it was given, so a fight can be followed past the lap it broke up on.

Below the cars as they run now: the gap between them lap by lap, the laps they have just run, where on the lap each is quicker on its latest run, and where each stands on its stint and its energy.
The gap and the laps are counted back from the last lap the first car finished, which is the car the gaps are measured to.

@docs view

-}

import Dict
import Html exposing (Html, div, text)
import Html.Attributes exposing (attribute, class, style, title)
import List.Extra
import Motorsport.Analysis.Battles exposing (Duel)
import Motorsport.Analysis.Energy as Energy
import Motorsport.Analysis.SegmentPace as SegmentPace
import Motorsport.Analysis.Stint as AnalysisStint
import Motorsport.Chart.Common as ChartCommon
import Motorsport.Chart.GapChart as GapChart
import Motorsport.Chart.Tracker as TrackerChart
import Motorsport.Chart.Tracker.Circuit as Circuit
import Motorsport.Chart.Tracker.Dominance as Dominance
import Motorsport.Duration as Duration exposing (Duration)
import Motorsport.Lap as Lap exposing (Lap)
import Motorsport.LapRange as LapRange exposing (LapRange)
import Motorsport.Race.Car exposing (CarNumber)
import Motorsport.Race.LapHistory as LapHistory exposing (LapHistory)
import Motorsport.Race.Snapshot as Snapshot exposing (CarAt, Snapshot)
import Svg
import Svg.Attributes as SvgAttr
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
                        , section "Laps" (lapsTable history cars)
                        , section "Track dominance, this run's clean laps" (dominance config.track history cars)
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
        (List.map2 (BattleRow.view BattleRow.WithPortrait picks (Snapshot.lapHistory snapshot)) running chasing)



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



-- GAP


gapSection : Snapshot -> List CarAt -> Html msg
gapSection snapshot cars =
    section ("Gap to the cars around them, last " ++ String.fromInt gapLaps ++ " laps")
        (GapChart.gapAmongView (lastLaps gapLaps cars) snapshot { drawn = List.map2 (\car look -> { car = car, pattern = look.pattern }) cars (looksOf cars), among = around snapshot cars }
            |> Maybe.withDefault (empty "No laps to measure yet.")
        )


{-| The class-mates from two ahead of the matchup's leading car to two behind its last, the cars between them included: the group its gaps are measured against, as a car's own column measures its fight against a ring wider than it.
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


{-| Times side by side: the quickest of a row whole and picked out, the others as how far behind it they are, which is what is compared and what fits a column of six cars.
-}
timesRow : String -> List (Maybe Duration) -> ( String, List (Html msg) )
timesRow label times =
    let
        timed =
            List.filterMap identity times

        quickest =
            List.minimum timed
    in
    ( label
    , List.map
        (\time ->
            case ( time, quickest ) of
                ( Just t, Just best ) ->
                    if List.length timed < 2 then
                        text (Duration.toString t)

                    else if t == best then
                        div [ class "font-semibold text-green-500" ] [ text (Duration.toString t) ]

                    else
                        div [ title (Duration.toString t) ] [ text ("+" ++ Duration.toString (t - best)) ]

                _ ->
                    div [ class "text-muted-foreground" ] [ text "-" ]
        )
        times
    )


lapsOf : LapHistory -> LapRange -> CarAt -> List Lap
lapsOf history range car =
    LapHistory.get car.metadata.carNumber history
        |> LapRange.within range


{-| The laps just run, the latest first. A lap run through the lane or under a procedure is not raced, so it is marked for what it was and is never the quickest.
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
                                div [ class "text-muted-foreground", title (unraced l ++ (Maybe.map (\time -> ", " ++ Duration.toString time) l.time |> Maybe.withDefault "")) ]
                                    [ text (unracedMark l) ]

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


unracedMark : Lap -> String
unracedMark lap =
    if not (Lap.isRacingLap lap) then
        "PIT"

    else
        case lap.flag of
            Lap.FullCourseYellow ->
                "FCY"

            Lap.SlowZone ->
                "SZ"

            Lap.Red ->
                "RED"

            _ ->
                "-"


unraced : Lap -> String
unraced lap =
    if Lap.isRacingLap lap then
        "Run under a procedure"

    else
        "Run through the pit lane"


{-| Track dominance: the lap painted, stretch by stretch, in the colour of whichever car is the quicker there, against each car's [`SegmentPace`](Motorsport-Analysis-SegmentPace) on its latest run.

On a circuit the app has a map of, the paint is laid on the map; on any other, along a bar the length of the lap.

-}
dominance : TrackerChart.Track -> LapHistory -> List CarAt -> Html msg
dominance track history cars =
    let
        paces =
            List.map (\car -> SegmentPace.ofLatestRun (LapHistory.get car.metadata.carNumber history)) cars

        segments =
            Dominance.segments (TrackerChart.trackConfig track) paces

        looks =
            looksOf cars

        paints =
            List.filterMap
                (\segment ->
                    Dominance.quickest segment
                        |> Maybe.andThen
                            (\{ car, by } ->
                                Maybe.map2
                                    (\look item ->
                                        { start = segment.start
                                        , share = segment.share
                                        , color = look.color
                                        , pattern = look.pattern
                                        , note = segment.name ++ ": #" ++ item.metadata.carNumber ++ " by " ++ Duration.toString by ++ "s"
                                        }
                                    )
                                    (List.Extra.getAt car looks)
                                    (List.Extra.getAt car cars)
                            )
                )
                segments

        owned car =
            List.length (List.filter (\segment -> Maybe.map .car (Dominance.quickest segment) == Just car) segments)
    in
    div [ class "grid gap-y-1.5", attribute "data-dominance" "" ]
        [ case TrackerChart.circuit track of
            Just drawn ->
                div [ class "h-72 w-full" ] [ Circuit.painted drawn paints ]

            Nothing ->
                bar paints
        , div [ class "grid gap-y-px" ]
            (List.map3
                (\index car ( look, pace ) ->
                    div [ class "flex items-center gap-x-1.5 text-[10px] leading-[18px] tabular-nums" ]
                        [ swatch look
                        , div [ class "font-semibold" ] [ text ("#" ++ car.metadata.carNumber) ]
                        , div [ class "text-muted-foreground" ]
                            [ text
                                ("quicker in "
                                    ++ String.fromInt (owned index)
                                    ++ " of "
                                    ++ String.fromInt (List.length segments)
                                    ++ " · "
                                    ++ String.fromInt pace.laps
                                    ++ " clean laps"
                                )
                            ]
                        ]
                )
                (List.range 0 (List.length cars - 1))
                cars
                (List.map2 Tuple.pair looks paces)
            )
        ]


{-| How a car's paint looks: the colour its maker races in, and, where a car before it in the matchup already wears that colour, a broken line, as two cars of one team are told apart.
-}
looksOf : List CarAt -> List { color : String, pattern : ChartCommon.Pattern }
looksOf cars =
    List.indexedMap
        (\index car ->
            let
                color =
                    car.metadata.manufacturer.color

                before =
                    List.take index cars
                        |> List.filter (\earlier -> earlier.metadata.manufacturer.color == color)
                        |> List.length
            in
            { color = color
            , pattern =
                case modBy 3 before of
                    0 ->
                        ChartCommon.Solid

                    1 ->
                        ChartCommon.Dashed

                    _ ->
                        ChartCommon.Dotted
            }
        )
        cars


swatch : { color : String, pattern : ChartCommon.Pattern } -> Html msg
swatch look =
    Svg.svg [ SvgAttr.width "24", SvgAttr.height "6", SvgAttr.viewBox "0 0 24 6" ]
        [ Svg.line
            ([ SvgAttr.x1 "0"
             , SvgAttr.x2 "24"
             , SvgAttr.y1 "3"
             , SvgAttr.y2 "3"
             , SvgAttr.stroke look.color
             , SvgAttr.strokeWidth "4"
             ]
                ++ (case look.pattern of
                        ChartCommon.Solid ->
                            []

                        ChartCommon.Dashed ->
                            [ SvgAttr.strokeDasharray "6 3" ]

                        ChartCommon.Dotted ->
                            [ SvgAttr.strokeDasharray "2 2" ]
                   )
            )
            []
        ]


{-| The lap as a bar, the paints laid along it, for a circuit with no map. A stretch nobody owns is the bar's own grey.
-}
bar : List Circuit.Paint -> Html msg
bar paints =
    div [ class "relative h-3 w-full overflow-hidden rounded-[2px] bg-muted" ]
        (List.map
            (\paint ->
                div
                    [ class "absolute top-0 h-full"
                    , style "left" (String.fromFloat (100 * paint.start) ++ "%")
                    , style "width" (String.fromFloat (100 * paint.share) ++ "%")
                    , style "background-color" paint.color
                    , style "opacity"
                        (case paint.pattern of
                            ChartCommon.Solid ->
                                "1"

                            ChartCommon.Dashed ->
                                "0.6"

                            ChartCommon.Dotted ->
                                "0.35"
                        )
                    , title paint.note
                    ]
                    []
            )
            paints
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
