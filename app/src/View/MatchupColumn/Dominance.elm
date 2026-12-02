module View.MatchupColumn.Dominance exposing (view)

{-| A matchup's track dominance: where round the lap each of its cars is the quicker, and a line per car saying how much of the lap that comes to.

@docs view

-}

import Html exposing (Html, div, text)
import Html.Attributes exposing (attribute, class, style, title)
import List.Extra
import Motorsport.Analysis.SegmentPace as SegmentPace
import Motorsport.Chart.Common exposing (Pattern(..), dashes)
import Motorsport.Chart.Tracker as TrackerChart
import Motorsport.Chart.Tracker.Circuit as Circuit
import Motorsport.Chart.Tracker.Dominance as Dominance
import Motorsport.Duration as Duration
import Motorsport.Race.LapHistory as LapHistory exposing (LapHistory)
import Motorsport.Race.Snapshot exposing (CarAt)
import Svg
import Svg.Attributes as SvgAttr


{-| The lap painted, stretch by stretch, in the colour of whichever car is the quicker there, against each car's [`SegmentPace`](Motorsport-Analysis-SegmentPace) on its latest run.

On a circuit the app has a map of, the paint is laid on the map; on any other, along a bar the length of the lap.
A car's paint is its maker's colour in the pattern it is handed.

-}
view : TrackerChart.Track -> LapHistory -> List { car : CarAt, pattern : Pattern } -> Html msg
view track history drawn =
    let
        cars =
            List.map .car drawn

        looks =
            List.map (\{ car, pattern } -> { color = car.metadata.manufacturer.color, pattern = pattern }) drawn

        paces =
            List.map (\car -> SegmentPace.ofLatestRun (LapHistory.get car.metadata.carNumber history)) cars

        segments =
            Dominance.segments (TrackerChart.trackConfig track) paces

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
            Just map ->
                div [ class "h-72 w-full" ] [ Circuit.painted map paints ]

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


{-| A stretch of the paint, laid as the circuit lays it, for the legend under the map.
-}
swatch : { color : String, pattern : Pattern } -> Html msg
swatch look =
    Svg.svg [ SvgAttr.width "24", SvgAttr.height "6", SvgAttr.viewBox "0 0 24 6" ]
        [ Svg.line
            ([ SvgAttr.x1 "0"
             , SvgAttr.x2 "24"
             , SvgAttr.y1 "3"
             , SvgAttr.y2 "3"
             , SvgAttr.stroke look.color
             , SvgAttr.strokeWidth (String.fromFloat swatchWidth)
             ]
                ++ dashes swatchWidth look.pattern
            )
            []
        ]


swatchWidth : Float
swatchWidth =
    4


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
                            Solid ->
                                "1"

                            Dashed ->
                                "0.6"

                            Dotted ->
                                "0.35"
                        )
                    , title paint.note
                    ]
                    []
            )
            paints
        )
