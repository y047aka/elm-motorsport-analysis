module Motorsport.Chart.NamedLines exposing (Line, view)

{-| A few cars' lines, lap by lap, at the width a class's column draws its curves, so the lines are as heavy as there: every line drawn whole, in the pattern it is given, and named in the margin at the right.

The names are written at the height each line ends at, held apart where lines end close together -- the cars of one battle end close together by being in one -- and joined to the line's end by a hairline.

@docs Line, view

-}

import Html exposing (Html)
import List.Extra
import Motorsport.Chart.Common exposing (Pattern(..), svg)
import Path exposing (Path)
import Scale exposing (ContinuousScale)
import Shape
import Svg exposing (Svg)
import Svg.Attributes as SvgAttr


{-| One car's line: a value per lap, where `Nothing` breaks the line rather than drawing it through a lap that reads nothing.
-}
type alias Line =
    { color : String
    , label : String
    , pattern : Pattern
    , points : List ( Int, Maybe Float )
    }


{-| The lines over the laps `laps`, from `top`, the value drawn at the top edge, to `bottom`, the one at the bottom, so which way is better is the caller's. `reference` is a value marked across the chart in a dashed rule.
-}
view : { laps : ( Float, Float ), top : Float, bottom : Float, reference : Maybe Float } -> List Line -> Html msg
view { laps, top, bottom, reference } lines =
    let
        xScale =
            Scale.linear ( padding.left, width - padding.right ) laps

        yScale =
            Scale.linear ( padding.top, height - padding.bottom ) ( top, bottom )

        ends =
            List.filterMap (endOf xScale yScale) lines
    in
    svg { width = width, height = height }
        (List.filterMap identity [ Maybe.map (rule yScale) reference ]
            ++ List.map (lineOf xScale yScale) lines
            ++ List.map (endLabel (width - padding.right + 4)) (spread ends)
        )


width : Float
width =
    200


height : Float
height =
    72


padding : { top : Float, right : Float, bottom : Float, left : Float }
padding =
    { top = 4, right = 22, bottom = 4, left = 3 }


rule : ContinuousScale Float -> Float -> Svg msg
rule yScale value =
    let
        y =
            String.fromFloat (Scale.convert yScale value)
    in
    Svg.line
        [ SvgAttr.x1 (String.fromFloat padding.left)
        , SvgAttr.x2 (String.fromFloat (width - padding.right))
        , SvgAttr.y1 y
        , SvgAttr.y2 y
        , SvgAttr.stroke "oklch(0.5 0 0 / 0.7)"
        , SvgAttr.strokeWidth "1"
        , SvgAttr.strokeDasharray "2 2"
        ]
        []


{-| A point with no value either side of it has nothing to be joined to, and is drawn as a dot so the lap is not lost.
-}
lineOf : ContinuousScale Float -> ContinuousScale Float -> Line -> Svg msg
lineOf xScale yScale line =
    let
        projected =
            List.map (\( lap, value ) -> Maybe.map (\v -> ( Scale.convert xScale (toFloat lap), Scale.convert yScale v )) value) line.points

        isolated =
            List.map3
                (\before point after ->
                    case ( before, point, after ) of
                        ( Nothing, Just ( x, y ), Nothing ) ->
                            Just
                                (Svg.circle
                                    [ SvgAttr.cx (String.fromFloat x)
                                    , SvgAttr.cy (String.fromFloat y)
                                    , SvgAttr.r "1.5"
                                    , SvgAttr.fill line.color
                                    ]
                                    []
                                )

                        _ ->
                            Nothing
                )
                (Nothing :: projected)
                projected
                (List.drop 1 projected ++ [ Nothing ])
                |> List.filterMap identity
    in
    Svg.g [] (drawnPath line (Shape.line Shape.linearCurve projected) :: isolated)


drawnPath : Line -> Path -> Svg msg
drawnPath line path =
    Path.element path
        ([ SvgAttr.stroke line.color
         , SvgAttr.strokeWidth "2"
         , SvgAttr.fill "none"
         ]
            ++ (case line.pattern of
                    Solid ->
                        []

                    Dashed ->
                        [ SvgAttr.strokeDasharray "5 3" ]

                    Dotted ->
                        [ SvgAttr.strokeDasharray "0.1 3.5", SvgAttr.strokeLinecap "round" ]
               )
        )


{-| Where a line ends, `x` and `y`, and the height its name is written at, `at`.
-}
type alias EndLabel =
    { color : String
    , label : String
    , x : Float
    , y : Float
    , at : Float
    }


endOf : ContinuousScale Float -> ContinuousScale Float -> Line -> Maybe EndLabel
endOf xScale yScale line =
    line.points
        |> List.filterMap (\( lap, value ) -> Maybe.map (Tuple.pair lap) value)
        |> List.Extra.maximumBy Tuple.first
        |> Maybe.map
            (\( lap, value ) ->
                let
                    y =
                        clamp padding.top (height - padding.bottom) (Scale.convert yScale value)
                in
                { color = line.color
                , label = line.label
                , x = Scale.convert xScale (toFloat lap)
                , y = y
                , at = y
                }
            )


{-| The names moved apart, each by as little as keeps it clear of the one above, the whole column pushed up from the bottom where that runs off it.
-}
spread : List EndLabel -> List EndLabel
spread ends =
    let
        downwards =
            ends
                |> List.sortBy .y
                |> List.foldl
                    (\end placed ->
                        case placed of
                            above :: _ ->
                                { end | at = max end.y (above.at + labelSpacing) } :: placed

                            [] ->
                                [ { end | at = max end.y padding.top } ]
                    )
                    []
    in
    List.foldl
        (\end placed ->
            case placed of
                below :: _ ->
                    { end | at = min end.at (below.at - labelSpacing) } :: placed

                [] ->
                    [ { end | at = min end.at (height - padding.bottom) } ]
        )
        []
        downwards


labelSpacing : Float
labelSpacing =
    8


endLabel : Float -> EndLabel -> Svg msg
endLabel x end =
    Svg.g []
        [ Svg.circle
            [ SvgAttr.cx (String.fromFloat end.x)
            , SvgAttr.cy (String.fromFloat end.y)
            , SvgAttr.r "2.2"
            , SvgAttr.fill end.color
            ]
            []
        , Svg.line
            [ SvgAttr.x1 (String.fromFloat end.x)
            , SvgAttr.y1 (String.fromFloat end.y)
            , SvgAttr.x2 (String.fromFloat (x - 1))
            , SvgAttr.y2 (String.fromFloat end.at)
            , SvgAttr.stroke end.color
            , SvgAttr.strokeWidth "0.5"
            , SvgAttr.strokeOpacity "0.6"
            ]
            []
        , Svg.text_
            [ SvgAttr.x (String.fromFloat x)
            , SvgAttr.y (String.fromFloat end.at)
            , SvgAttr.dominantBaseline "central"
            , SvgAttr.fill end.color
            , SvgAttr.class "text-[7px] font-bold"
            ]
            [ Svg.text end.label ]
        ]
