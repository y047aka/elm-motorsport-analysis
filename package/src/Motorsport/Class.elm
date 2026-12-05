module Motorsport.Class exposing
    ( Class
    , Table
    , classesOf
    , compare
    , fromString, toString
    , tableForSeason
    , none
    , toColor
    )

{-|

@docs Class
@docs Table
@docs classesOf
@docs compare
@docs fromString, toString
@docs tableForSeason
@docs none
@docs toColor

-}

import List.Extra


{-| The class a car races in: the name it goes by, the position a
classification lists it in, and the color it is drawn in.

The position and the color come from the table the class was read against, so a
name placed or colored differently by another table is a different value, and
the same name read against one table twice is one value.

-}
type Class
    = None
    | Racing { name : String, order : Int, color : String }


{-| A series' classes: the names cars race under, in the order a classification
lists them, each with the color it is drawn in.

Which names and colors belong to which season is the series' own knowledge --
`data/wec/classes.json` supplies WEC's, [`tableForSeason`](#tableForSeason)
picks the one a season runs on, and a class is only ever built off a table.

-}
type alias Table =
    List { name : String, color : String }


{-| The class of a car whose class is not known. It is on no table, so it is
drawn black and sorts after every class that is.
-}
none : Class
none =
    None


{-| Which table a season runs on, out of the tables a series has run: each
covers the seasons `from` through `to`, and the newest one's `to` is `Nothing`,
so a season the calendar has not reached yet still resolves.

    tableForSeason [ { from = 2025, to = Nothing, table = [ { name = "HYPERCAR", color = "red" } ] } ] 2030
        --> Just [ { name = "HYPERCAR", color = "red" } ]

A season no table covers is `Nothing`, which is a season whose cars have no
classes to be put in -- not a table of its own to be invented at the read.

    tableForSeason [ { from = 2025, to = Nothing, table = [ { name = "HYPERCAR", color = "red" } ] } ] 2020
        --> Nothing

-}
tableForSeason : List { from : Int, to : Maybe Int, table : Table } -> Int -> Maybe Table
tableForSeason tables season =
    tables
        |> List.filter (\entry -> covers entry.from entry.to season)
        |> List.head
        |> Maybe.map .table


covers : Int -> Maybe Int -> Int -> Bool
covers from to season =
    season >= from && Maybe.withDefault True (Maybe.map (\top -> season <= top) to)


{-| Every class a table lists, in the order it lists them. Never
[`none`](#none), which no series lists a car under.
-}
classesOf : Table -> List Class
classesOf table =
    List.indexedMap (\order { name, color } -> Racing { name = name, order = order, color = color }) table


{-| Read a class name as it appears in the source data, against a table.

A name that table does not list reads as [`none`](#none), rather than a car
given an order and a color it never held.

-}
fromString : Table -> String -> Class
fromString table name =
    classesOf table
        |> List.Extra.find (\class -> toString class == name)
        |> Maybe.withDefault None


{-| The name the series prints for a class, which is the name its table lists.
For display only -- ordering goes through [`compare`](#compare).

    toString none
    --> "None"

-}
toString : Class -> String
toString class =
    case class of
        None ->
            "None"

        Racing { name } ->
            name


{-| Order classes the way a classification does, the head of the table first.

Classes that came in the same position on their own tables -- a class third on
one table and a class third on another -- compare equal, because position is all
this compares.

-}
compare : Class -> Class -> Order
compare a b =
    case ( a, b ) of
        ( Racing x, Racing y ) ->
            Basics.compare x.order y.order

        ( Racing _, None ) ->
            LT

        ( None, Racing _ ) ->
            GT

        ( None, None ) ->
            EQ


{-| The color a class was drawn in, on the table it was read from.
-}
toColor : Class -> String
toColor class =
    case class of
        Racing { color } ->
            color

        None ->
            black


black : String
black =
    "oklch(0% 0 0)"
