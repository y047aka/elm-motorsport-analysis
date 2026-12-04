module View.TimelineColumn.Battle exposing (view)

{-| A battle's post: the train of cars, and its gap chart.
-}

import Dict
import Html exposing (Html, button, div, span, text)
import Html.Attributes as Attributes exposing (attribute)
import Html.Events exposing (onClick)
import List.Extra
import Motorsport.Chart.Common as ChartCommon
import Motorsport.Chart.GapChart as GapChart
import Motorsport.Class exposing (Class)
import Motorsport.Driver as Driver exposing (Driver)
import Motorsport.Duration exposing (Duration)
import Motorsport.Instant as Instant
import Motorsport.Lap exposing (Lap)
import Motorsport.Position as Position
import Motorsport.Race.Car exposing (Car)
import TimelineFeed.Catalog as Catalog
import View.TimelineColumn.Common exposing (badge, byNumber)


{-| A battle's post: the train of cars the clock has reached, front first, each with its
place in the class, who drove it on the lap and the rate it is closing on the car above it,
and the press that opens them in a column of their own. Under the train, its gap chart.

The train as it stood at the latest of the first `reached` chases to have opened, `reached`
being `AsOf`'s count of them.

The post stands still while the clock runs on, but for a car joining the train, so it is
drawn lazily: the press, the cars and the chases are held across renders and the count of
chases reached is a number, so it is drawn again only when a car joins. The cars arrive
as the list the strip holds, not as the column's lookup by number, which is made afresh
each time the posts are drawn; the lookup is made here, once a drawing.

Each car's place is its place in the class at that chase, as `classAt` orders it; the gap
chart runs up to the lap of that chase. Neither reaches past the post's moment.

-}
view : (List String -> msg) -> List Car -> List Catalog.Chase -> Int -> Html msg
view compare cars chases reached =
    let
        opened =
            List.sortBy .crossedAt chases |> List.take reached

        rows =
            trainRows (List.filter (\c -> List.member c opened) chases)

        carsByNumber =
            byNumber cars

        carOf carNumber =
            Dict.get carNumber carsByNumber

        latest =
            List.Extra.last opened

        trainCars =
            List.filterMap (.carNumber >> carOf) rows

        class =
            Maybe.map2 (\chase front -> classAt chase.crossedAt front.metadata.class cars)
                latest
                (List.head trainCars)
                |> Maybe.withDefault []

        place car =
            List.Extra.findIndex (\other -> other.metadata.carNumber == car.metadata.carNumber) class
                |> Maybe.map ((+) 1)

        carNumbers =
            List.map .carNumber rows

        compareButton =
            button
                [ Attributes.class "shrink-0 rounded border border-border px-1.5 text-[10px] leading-4 text-muted-foreground cursor-pointer transition-colors hover:bg-accent/40"
                , attribute "aria-label" ("Compare cars " ++ String.join ", " (List.map (\n -> "#" ++ n) carNumbers))
                , onClick (compare carNumbers)
                ]
                [ text "Compare" ]

        row { carNumber, driver, rate } =
            let
                car =
                    carOf carNumber
            in
            div [ Attributes.class "col-span-4 grid grid-cols-subgrid items-center" ]
                [ span [ Attributes.class "text-xs tabular-nums text-muted-foreground" ]
                    [ text (car |> Maybe.andThen place |> Maybe.map Position.toOrdinal |> Maybe.withDefault "") ]
                , badge car carNumber
                , span [ Attributes.class "truncate" ] [ text (Driver.initialsAndSurname driver) ]
                , case rate of
                    Just ms ->
                        span [ Attributes.class "justify-self-end tabular-nums" ] [ text ("↑ " ++ closingRate ms) ]

                    Nothing ->
                        div [ Attributes.class "justify-self-end" ] [ compareButton ]
                ]
    in
    div [ Attributes.class "grid gap-y-1.5" ]
        [ div [ Attributes.class "grid grid-cols-[1.75rem_auto_minmax(0,1fr)_auto] items-center gap-x-2 gap-y-0.5" ]
            (List.map row rows)
        , latest
            |> Maybe.andThen (\chase -> carOf chase.carNumber |> Maybe.andThen (lastLapBy chase.crossedAt))
            |> Maybe.andThen (\lap -> gapChart class trainCars lap.lap)
            |> Maybe.withDefault (text "")
        ]


{-| The class as it ran at a moment: the cars that had completed the most laps by then
first, and of those on one lap, the one that crossed the line first. The order is read off
the crossings alone, so it holds nothing past the moment, and ranks a crossing the feed gave
no place.
-}
classAt : Duration -> Class -> List Car -> List Car
classAt at class cars =
    cars
        |> List.filter (\car -> car.metadata.class == class)
        |> List.filterMap (\car -> lastLapBy at car |> Maybe.map (\lap -> ( ( negate lap.lap, Instant.toDuration lap.elapsed ), car )))
        |> List.sortBy Tuple.first
        |> List.map Tuple.second


{-| The last lap the car had completed by the moment.
-}
lastLapBy : Duration -> Car -> Maybe Lap
lastLapBy at car =
    car.laps
        |> List.filter (\lap -> Instant.toDuration lap.elapsed <= at)
        |> List.Extra.last


{-| A train's rows: its cars, front first, each with who drove it and the rate it is closing on the
car above it: the front car, which the first chase closes on and which closes on nobody, then
each chase's car.

The chases a clock has reached are always one unbroken stretch of the train: the backend
lengthens a train a car at either end, chase by chase as they open, so the first of them to
open are cars next to one another.

-}
trainRows : List Catalog.Chase -> List { carNumber : String, driver : Driver, rate : Maybe Int }
trainRows chases =
    case chases of
        [] ->
            []

        front :: _ ->
            { carNumber = front.ahead, driver = front.aheadDriver, rate = Nothing }
                :: List.map (\c -> { carNumber = c.carNumber, driver = c.driver, rate = Just c.msPerLap }) chases


{-| The gap chart of a train, as the battle's column of its own draws it: the train's cars
measured against the mean of the class-mates from two ahead of its front car to two behind
its last in `class`, the class as it ran, over the `chartLaps` laps up to `lap`.
-}
gapChart : List Car -> List Car -> Int -> Maybe (Html msg)
gapChart class trainCars lap =
    GapChart.gapAmongLaps { first = max 1 (lap - chartLaps + 1), last = lap }
        { drawn =
            List.map2
                (\car pattern ->
                    { carNumber = car.metadata.carNumber
                    , color = car.metadata.manufacturer.color
                    , laps = car.laps
                    , pattern = pattern
                    }
                )
                trainCars
                (ChartCommon.patterns (List.map (.metadata >> .manufacturer >> .color) trainCars))
        , among = List.map .laps (around class trainCars)
        }


{-| How many laps a battle's gap chart reaches back: the laps the battle was read off and as
many again before them.
-}
chartLaps : Int
chartLaps =
    10


{-| The class-mates from two ahead of the train's front car to two behind its last, the cars
between them included: the group its gaps are measured against.

Every car of a train has run by its chase, so the class holds them all; a train it held none
of would have no group, and no chart.

-}
around : List Car -> List Car -> List Car
around class trainCars =
    GapChart.around 2 (.metadata >> .carNumber) class trainCars
        |> Maybe.withDefault []


{-| How fast the gap is going, in seconds per lap: 174 is `0.17s/lap`.
-}
closingRate : Int -> String
closingRate ms =
    let
        hundredths =
            (ms + 5) // 10
    in
    String.fromInt (hundredths // 100)
        ++ "."
        ++ String.padLeft 2 '0' (String.fromInt (modBy 100 hundredths))
        ++ "s/lap"
