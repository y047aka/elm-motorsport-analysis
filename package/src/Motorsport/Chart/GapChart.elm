module Motorsport.Chart.GapChart exposing (gapChartView, gapSparkline, gapAmongView, gapAmongLaps, around)

{-| The relative-gap chart: [`RelativeGap`](Motorsport-Analysis-RelativeGap)
drawn full-width with axes ([`gapChartView`](#gapChartView)) or at card size
without them ([`gapSparkline`](#gapSparkline)).

Both are given the cars as [`Rivals`](Motorsport-Analysis-Rivals) and take a
wider ring of it to baseline on than they draw; how much wider, and why, is
[`drawnRivals`](#drawnRivals).

[`gapAmongView`](#gapAmongView) draws a set of cars the caller names, measured against a group the caller names too; [`gapAmongLaps`](#gapAmongLaps) draws the same off laps the caller hands over.

@docs gapChartView, gapSparkline, gapAmongView, gapAmongLaps, around

-}

import Axis exposing (tickCount, tickFormat, tickPadding, tickSizeInner, tickSizeOuter)
import Html exposing (Html, text)
import Internal.Statistics exposing (iqrFences)
import List.Extra
import Motorsport.Analysis.RelativeGap as RelativeGap exposing (Baseline)
import Motorsport.Analysis.Rivals as Rivals exposing (Rivals)
import Motorsport.Chart.Common exposing (Dimensions, Emphasis(..), Pattern, Scales, consolidated, lapAxis, lapGridLines, renderLine, sortForDrawing, svg, xContinuousScale, yAxis)
import Motorsport.Chart.NamedLines as NamedLines
import Motorsport.Lap exposing (Lap)
import Motorsport.LapRange as LapRange exposing (LapRange)
import Motorsport.Race.LapHistory as LapHistory exposing (LapHistory)
import Motorsport.Race.Snapshot as Snapshot exposing (CarAt, Snapshot)
import Scale
import Svg exposing (Svg, line)
import Svg.Attributes as SvgAttr


type alias CarLine =
    { color : String
    , emphasis : Emphasis
    , carNumber : String
    , laps : List Lap
    }


{-| One drawing unit: a series paired with its points on the vertical axis.
-}
type alias PlottedCar =
    { car : CarLine
    , points : List RelativeGap.Point
    }


historyOf : LapHistory -> CarAt -> List Lap
historyOf lapHistory entry =
    LapHistory.get entry.metadata.carNumber lapHistory


lapsOf : LapRange -> LapHistory -> CarAt -> List Lap
lapsOf range lapHistory entry =
    historyOf lapHistory entry
        |> LapRange.within range


carLine : LapRange -> LapHistory -> Emphasis -> CarAt -> CarLine
carLine range lapHistory emphasis entry =
    { color = entry.metadata.manufacturer.color
    , emphasis = emphasis
    , carNumber = entry.metadata.carNumber
    , laps = lapsOf range lapHistory entry
    }


{-| The full chart, with a lap axis and a gap axis.

Ahead of the baseline goes up and behind it goes down, so a line's vertical
motion reads as relative pace.

The rival either side is drawn in full and labelled, the pair beyond them grey
and faint with no end label.

`Nothing` where the range holds none of the laps the chart would draw.

-}
gapChartView : LapRange -> Snapshot -> Rivals -> Maybe (Html msg)
gapChartView range snapshot rivals =
    let
        lapHistory =
            Snapshot.lapHistory snapshot

        fighting =
            Rivals.fight rivals
                |> List.map (.metadata >> .carNumber)

        lineOf entry =
            carLine range
                lapHistory
                (if List.member entry.metadata.carNumber fighting then
                    Focused

                 else
                    Muted
                )
                entry

        drawn =
            Rivals.nearest baselineRivals rivals
                |> List.concatMap (historyOf lapHistory)
                |> RelativeGap.baseline range
                |> Maybe.map
                    (\baseline ->
                        plotGaps
                            { baseline = baseline
                            , display = Rivals.nearest drawnRivals rivals |> List.map lineOf
                            }
                    )
                |> Maybe.withDefault []

        fight =
            drawn |> List.filter (\plotted -> plotted.car.emphasis == Focused)
    in
    -- The cars drawn, not the wider group they are baselined on: a car that
    -- retired before the range began has nothing in it, and neither do the
    -- rivals it is ranked among, while the ring beyond them is still running
    -- and would carry a guard that only asked whether a baseline exists.
    if List.all (.points >> List.isEmpty) drawn then
        Nothing

    else
        Just
            (gapChartViewWith { dimensions = consolidated, showAxes = True }
                ( toFloat range.first, toFloat (max range.last (range.first + 1)) )
                { scaleOn =
                    -- The fight owns the frame, unless the range has left none
                    -- of it to draw and the context is all there is.
                    if List.all (.points >> List.isEmpty) fight then
                        drawn

                    else
                        fight
                , draw = drawn
                }
            )


{-| The gaps of the cars `drawn`, measured against the mean of `among`, as [`NamedLines`](Motorsport-Chart-NamedLines): ahead goes up, and the mean is the dashed rule.

`among` is the caller's: the cars around and between the ones drawn, so that no line is measured against a mean of itself and its rival, which would draw the two as each other's mirror.

`Nothing` where the range holds none of the laps the chart would draw.

-}
gapAmongView : LapRange -> Snapshot -> { drawn : List { car : CarAt, pattern : Pattern }, among : List CarAt } -> Maybe (Html msg)
gapAmongView range snapshot { drawn, among } =
    let
        lapHistory =
            Snapshot.lapHistory snapshot
    in
    gapAmongLaps range
        { drawn =
            List.map
                (\{ car, pattern } ->
                    { carNumber = car.metadata.carNumber
                    , color = car.metadata.manufacturer.color
                    , laps = historyOf lapHistory car
                    , pattern = pattern
                    }
                )
                drawn
        , among = List.map (historyOf lapHistory) among
        }


{-| The group a set of cars' gaps are measured against: of `order`, the cars from `reach`
places ahead of the front one of `cars` to `reach` places behind the last, the cars between
them included. `Nothing` where `order` holds none of `cars`.

    around 2 identity [ "a", "b", "c", "d", "e", "f", "g" ] [ "d", "e" ]
    --> Just [ "b", "c", "d", "e", "f", "g" ]

    around 2 identity [ "a", "b", "c" ] [ "a" ]
    --> Just [ "a", "b", "c" ]

    around 2 identity [ "a", "b", "c" ] [ "x" ]
    --> Nothing

-}
around : Int -> (a -> String) -> List a -> List a -> Maybe (List a)
around reach carNumberOf order cars =
    let
        places =
            List.filterMap
                (\car -> List.Extra.findIndex (\other -> carNumberOf other == carNumberOf car) order)
                cars
    in
    Maybe.map2
        (\front back ->
            order
                |> List.drop (max 0 (front - reach))
                |> List.take (back - max 0 (front - reach) + reach + 1)
        )
        (List.minimum places)
        (List.maximum places)


{-| [`gapAmongView`](#gapAmongView) read off each car's laps rather than a snapshot: each car drawn as its number, its colour, its laps and its pattern, and `among` as the laps of each car of the group.

The laps are taken as they are given, so a chart of a moment past is drawn from laps cut off at it, or from a range that ends there.

-}
gapAmongLaps : LapRange -> { drawn : List { carNumber : String, color : String, laps : List Lap, pattern : Pattern }, among : List (List Lap) } -> Maybe (Html msg)
gapAmongLaps range { drawn, among } =
    let
        plotted =
            among
                |> List.concat
                |> RelativeGap.baseline range
                |> Maybe.map
                    (\baseline ->
                        plotGaps
                            { baseline = baseline
                            , display =
                                List.map
                                    (\car ->
                                        { color = car.color
                                        , emphasis = Focused
                                        , carNumber = car.carNumber
                                        , laps = LapRange.within range car.laps
                                        }
                                    )
                                    drawn
                            }
                    )
                |> Maybe.withDefault []

        ( top, bottom ) =
            gapDomain plotted
    in
    if List.all (.points >> List.isEmpty) plotted then
        Nothing

    else
        Just
            (NamedLines.view
                { laps = ( toFloat range.first, toFloat (max range.last (range.first + 1)) )
                , top = top
                , bottom = bottom
                , reference = Just 0
                }
                (List.map2
                    (\{ car, points } pattern ->
                        { color = car.color
                        , label = car.carNumber
                        , pattern = pattern
                        , points = List.map (\point -> ( point.lap, Just (toFloat point.gap) )) points
                        }
                    )
                    plotted
                    (List.map .pattern drawn)
                )
            )


{-| How far out the full chart reaches, in rivals a side, past
[`Rivals.fight`](Motorsport-Analysis-Rivals#fight).

`drawnRivals` is one ring past the fight and no further. That ring is drawn
muted, and the vertical band is taken off the fight alone so that it costs the
fight no frame.

`baselineRivals` goes two further again, because a baseline averaged from
exactly the cars drawn against it locks them into a mirror image of one another
-- the gaps sum to zero, so the outer lines can only move against each other.

-}
drawnRivals : Int
drawnRivals =
    2


{-| See [`drawnRivals`](#drawnRivals).
-}
baselineRivals : Int
baselineRivals =
    4


{-| Each car of `display` against the baseline. How much wider the group behind
that baseline is, and why, is [`drawnRivals`](#drawnRivals).
-}
plotGaps : { baseline : Baseline, display : List CarLine } -> List PlottedCar
plotGaps { baseline, display } =
    display |> List.map (\car -> { car = car, points = RelativeGap.against baseline car.laps })


{-| The same series at card size and without axes: only the polylines and the
zero baseline, and only `focused` drawn emphasised, the rivals beside it held
back.

The horizontal extent is the laps the focused car actually has inside `range`
rather than the range itself, so a card of a car that has just come out is the
laps it has run and not mostly blank. A card with no rival to compare against,
or with too little of the focused car to draw a line from, is not drawn at all.

-}
gapSparkline : LapRange -> LapHistory -> Rivals -> Html msg
gapSparkline range lapHistory rivals =
    let
        focused =
            Rivals.focused rivals

        -- A card has room for the fight and no more, and baselines a ring
        -- wider for the reason `drawnRivals` gives.
        display =
            Rivals.fight rivals

        lineOf entry =
            carLine range
                lapHistory
                (if entry.metadata.carNumber == focused.metadata.carNumber then
                    Focused

                 else
                    Related
                )
                entry

        group =
            Rivals.nearest 2 rivals
                |> List.concatMap (historyOf lapHistory)
                |> RelativeGap.baseline range

        -- Blank carNumber to omit the end-of-line label on these narrow cards
        -- (renderLine skips empty strings).
        displayLines =
            display
                |> List.map lineOf
                |> List.map (\line -> { line | carNumber = "" })

        focusedLapNumbers =
            lapsOf range lapHistory focused
                |> List.map (.lap >> toFloat)
    in
    case ( focusedLapNumbers, display, group ) of
        ( _ :: _ :: _, _ :: _ :: _, Just baseline ) ->
            gapChartViewWith { dimensions = rivalStrip, showAxes = False }
                ( List.minimum focusedLapNumbers |> Maybe.withDefault 0
                , List.maximum focusedLapNumbers |> Maybe.withDefault 1
                )
                (let
                    drawn =
                        plotGaps { baseline = baseline, display = displayLines }
                 in
                 { scaleOn = drawn, draw = drawn }
                )

        _ ->
            text ""


{-| What [`gapChartView`](#gapChartView) and [`gapSparkline`](#gapSparkline)
share; they differ only in their dimensions and in `showAxes`.
-}
gapChartViewWith :
    { dimensions : Dimensions, showAxes : Bool }
    -> ( Float, Float )
    -> { scaleOn : List PlottedCar, draw : List PlottedCar }
    -> Html msg
gapChartViewWith { dimensions, showAxes } ( minX, maxX ) { scaleOn, draw } =
    let
        { width, height, padding } =
            dimensions

        scales =
            { xScale = xContinuousScale dimensions ( minX, maxX )
            , yScale = gapYScale dimensions scaleOn
            }

        orderedCars =
            sortForDrawing
                (.car >> .emphasis)
                (.car >> .laps >> List.Extra.last >> Maybe.andThen .position)
                draw
    in
    svg { width = width, height = height }
        (gapDecorations { showAxes = showAxes } dimensions scales ( minX, maxX )
            ++ zeroReferenceLine { x1 = padding.left, x2 = width - padding.right, y = Scale.convert scales.yScale 0 }
            :: List.map (gapLine scales) orderedCars
        )


{-| The vertical scale, over [`gapDomain`](#gapDomain).

It is taken from `scaleOn` rather than from everything drawn, so that a car kept
in the picture for context cannot cost the cars being compared the frame. A
rival two places away can be a pit stop or a lap adrift, which on a cumulative
scale is far enough to flatten the fight to a line.

-}
gapYScale : Dimensions -> List PlottedCar -> Scale.ContinuousScale Float
gapYScale { height, padding } carsWithGaps =
    Scale.linear ( padding.top, height - padding.bottom ) (gapDomain carsWithGaps)


{-| The gaps the vertical scale runs between, ahead at the first. Always includes 0, and bounds the range on the IQR band so that the outliers -- pit laps, mostly -- are clipped rather than drawn to.
-}
gapDomain : List PlottedCar -> ( Float, Float )
gapDomain carsWithGaps =
    let
        allGaps =
            carsWithGaps |> List.concatMap (.points >> List.map .gap)

        fences =
            iqrFences (List.sort allGaps)

        inBand gap =
            case fences of
                Just { lower, upper } ->
                    lower <= gap && gap <= upper

                Nothing ->
                    True

        bandGaps =
            allGaps |> List.filter inBand

        minGap =
            List.minimum (0 :: List.map toFloat bandGaps) |> Maybe.withDefault 0

        maxGap =
            List.maximum (0 :: List.map toFloat bandGaps) |> Maybe.withDefault 1 |> (\m -> max m (minGap + 1))

        yPad =
            (maxGap - minGap) * 0.15 + 50
    in
    ( minGap - yPad, maxGap + yPad )


{-| The axis decorations, back to front. Empty for the sparkline.
-}
gapDecorations : { showAxes : Bool } -> Dimensions -> Scales -> ( Float, Float ) -> List (Svg msg)
gapDecorations { showAxes } dimensions scales ( minX, maxX ) =
    if showAxes then
        let
            axisLaps =
                { first = ceiling minX, last = floor maxX }
        in
        [ lapGridLines dimensions scales.xScale axisLaps
        , lapAxis dimensions scales.xScale axisLaps
        , gapAxis dimensions scales.yScale
        ]

    else
        []


gapAxis : Dimensions -> Scale.ContinuousScale Float -> Svg msg
gapAxis dimensions yScale =
    yAxis dimensions
        [ tickCount 4
        , tickSizeOuter 0
        , tickSizeInner -3
        , tickPadding 6
        , tickFormat formatGapTick
        ]
        yScale


formatGapTick : Float -> String
formatGapTick ms =
    let
        seconds =
            toFloat (round (ms / 100)) / 10
    in
    if seconds == 0 then
        "0"

    else if seconds > 0 then
        "+" ++ String.fromFloat seconds

    else
        String.fromFloat seconds


gapLine : Scales -> PlottedCar -> Svg msg
gapLine scales { car, points } =
    renderLine scales
        { color = car.color
        , emphasis = car.emphasis
        , label = car.carNumber
        , points = points |> List.map (\p -> ( p.lap, p.gap ))
        }


{-| The dashed line marking the group average.
-}
zeroReferenceLine : { x1 : Float, x2 : Float, y : Float } -> Svg msg
zeroReferenceLine { x1, x2, y } =
    line
        [ SvgAttr.x1 (String.fromFloat x1)
        , SvgAttr.x2 (String.fromFloat x2)
        , SvgAttr.y1 (String.fromFloat y)
        , SvgAttr.y2 (String.fromFloat y)
        , SvgAttr.stroke "oklch(0.5 0 0 / 0.7)"
        , SvgAttr.strokeWidth "1"
        , SvgAttr.strokeDasharray "2 2"
        ]
        []


{-| The in-card rival comparison.
-}
rivalStrip : Dimensions
rivalStrip =
    { width = 200, height = 36, padding = { top = 4, right = 3, bottom = 4, left = 3 } }
