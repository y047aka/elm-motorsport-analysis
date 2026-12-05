module Data.Wec.ClassGridTest exposing (suite)

{-| The class grid every season runs on: `data/wec/classes.json`, written out by
`app/codegen` and resolved by [`gridForSeason`](Motorsport-Class#gridForSeason).

@docs suite

-}

import Expect
import Generated.Calendar.Wec
import Generated.Wec.Class
import List.Extra
import Motorsport.Class as Class exposing (Class)
import Test exposing (Test, describe, test)


suite : Test
suite =
    describe "the class grids"
        [ describe "a season resolves"
            [ test "to the grid the season actually ran" <|
                \_ ->
                    [ 2021, 2022, 2023, 2024, 2025, 2026 ]
                        |> List.map namesOf
                        |> Expect.equalLists
                            [ [ "HYPERCAR", "LMP2", "LMGTE Pro", "LMGTE Am" ]
                            , [ "HYPERCAR", "LMP2", "LMGTE Pro", "LMGTE Am" ]
                            , [ "HYPERCAR", "LMP2", "LMGTE Am" ]
                            , [ "HYPERCAR", "LMP2", "LMGT3" ]
                            , [ "HYPERCAR", "LMP2", "LMGT3" ]
                            , [ "HYPERCAR", "LMP2", "LMGT3" ]
                            ]
            , test "on the newest grid's own, above the year it starts" <|
                \_ ->
                    -- The point of an open end: a new season is not a data change.
                    gridOf 2025
                        |> Expect.equal (gridOf 2030)
            , test "to nothing for a season no grid is authored over" <|
                \_ ->
                    -- 2020 and earlier ran LMP1, which no grid here covers.
                    [ 2020, 0, -1 ]
                        |> List.map gridOf
                        |> Expect.equalLists [ Nothing, Nothing, Nothing ]
            , test "for every season the calendar lists" <|
                \_ ->
                    -- A season registered without a grid covering it draws every
                    -- car classless, and nothing else notices.
                    Generated.Calendar.Wec.calendar
                        |> List.map .season
                        |> List.filter (\season -> gridOf season == Nothing)
                        |> Expect.equalLists []
            ]
        , describe "colors follow the places and not the categories"
            [ test "keep LMGTE Am fourth in 2023, where third stood empty" <|
                \_ ->
                    -- LMGTE Pro was dropped, but Am did not move up.
                    colorOf 2023 "LMGTE Am"
                        |> Expect.equal (Just orange)
            , test "hand fourth to LMGT3 in 2024, then move it up to third" <|
                \_ ->
                    [ colorOf 2024 "LMGT3", colorOf 2025 "LMGT3" ]
                        |> Expect.equalLists [ Just orange, Just green ]
            , test "hand a color on to the category that takes over the place" <|
                \_ ->
                    -- LMGT3 inherited LMGTE Am's color with its place in 2024, and
                    -- LMGTE Pro's in 2025.
                    [ colorOf 2024 "LMGT3" == colorOf 2021 "LMGTE Am"
                    , colorOf 2025 "LMGT3" == colorOf 2021 "LMGTE Pro"
                    ]
                        |> Expect.equalLists [ True, True ]
            , test "leave the categories that never moved alone" <|
                \_ ->
                    [ 2021, 2023, 2024, 2025, 2030 ]
                        |> List.concatMap (\season -> [ colorOf season "HYPERCAR", colorOf season "LMP2" ])
                        |> List.Extra.unique
                        |> List.length
                        |> Expect.equal 2
            ]
        , describe "a grid"
            [ test "lists no class under the name `none` goes by" <|
                \_ ->
                    Generated.Wec.Class.grids
                        |> List.filter (\entry -> List.member (Class.toString Class.none) (List.map .name entry.grid))
                        |> Expect.equalLists []
            , test "gives each class on it a color of its own" <|
                \_ ->
                    Generated.Wec.Class.grids
                        |> List.filter
                            (\entry ->
                                let
                                    colors =
                                        List.map .color entry.grid
                                in
                                List.Extra.unique colors /= colors
                            )
                        |> Expect.equalLists []
            , test "keeps a category's name across the seasons it raced in" <|
                \_ ->
                    -- LMGT3 changed place between 2024 and 2025, not name.
                    [ classOf 2024 "LMGT3", classOf 2025 "LMGT3" ]
                        |> List.map Class.toString
                        |> Expect.equalLists [ "LMGT3", "LMGT3" ]
            ]
        , describe "a season's own grid"
            [ test "reads a class another season ran as `none`" <|
                \_ ->
                    -- An LMGTE Am in a 2025 file is bad data: that grid does not
                    -- list it, so there is nothing to draw it as.
                    classOf 2025 "LMGTE Am"
                        |> Expect.equal Class.none
            , test "reads that same name as a class in the season that ran it" <|
                \_ ->
                    classOf 2021 "LMGTE Am"
                        |> Expect.notEqual Class.none
            , test "settles order and color, so the same name reads differently in two seasons" <|
                \_ ->
                    -- LMGT3 came fourth in 2024 and third in 2025: two distinct values.
                    classOf 2024 "LMGT3"
                        |> Expect.notEqual (classOf 2025 "LMGT3")
            ]
        ]


gridOf : Int -> Maybe Class.Grid
gridOf =
    Class.gridForSeason Generated.Wec.Class.grids


namesOf : Int -> List String
namesOf season =
    season
        |> gridOf
        |> Maybe.map (List.map .name)
        |> Maybe.withDefault []


classOf : Int -> String -> Class
classOf season name =
    Class.fromString (Maybe.withDefault [] (gridOf season)) name


colorOf : Int -> String -> Maybe String
colorOf season name =
    Maybe.map (\grid -> Class.toColor (Class.fromString grid name)) (gridOf season)


green : String
green =
    "oklch(50% 0.25 142)"


orange : String
orange =
    "oklch(70% 0.2 43)"
