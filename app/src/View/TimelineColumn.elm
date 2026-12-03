module View.TimelineColumn exposing (Model, init, view)

{-| The round's events as a column of the strip: what has happened by the race
clock, newest first, one post per event.

The feed -- the frame, the posts, their paging -- is `View.Feed`. The posts arrive as an A2UI surface, `TimelineFeed`'s, and what is here draws what `TimelineFeed.Catalog` reads out of it.

The visual tests locate the column by `data-timeline-column`.

-}

import Array
import Dict exposing (Dict)
import Html exposing (Html, button, div, span, text)
import Html.Attributes as Attributes exposing (attribute)
import Html.Events exposing (onClick)
import Html.Lazy
import List.Extra
import Motorsport.Chart.Common as ChartCommon
import Motorsport.Chart.GapChart as GapChart
import Motorsport.Class as Class exposing (Class)
import Motorsport.Driver as Driver exposing (Driver)
import Motorsport.Duration as Duration exposing (Duration)
import Motorsport.Instant as Instant exposing (Instant)
import Motorsport.Lap exposing (Lap)
import Motorsport.Lap.Performance as Performance
import Motorsport.Lap.SegmentStrip as SegmentStrip
import Motorsport.Position as Position
import Motorsport.Race.Car exposing (Car)
import PersonName.Parse exposing (fromUppercasedSurname)
import TimelineFeed exposing (Surface)
import TimelineFeed.Catalog as Catalog
import View.CarNumberBadge as CarNumberBadge
import View.ClassMark as ClassMark
import View.Feed as Feed


type alias Model =
    Feed.Model


init : Model
init =
    Feed.init { perPage = 30 }


{-| The column, and the corner it is held and closed by.

The corner belongs to the strip rather than to the column: the same controls close
and carry every other column, and they answer to the page's own message.

`earlier` and `compare` are a thunk's arguments, which `Html.Lazy` compares by reference: hand over values held across renders, not a constructor applied in the view, or the posts are drawn again on every render. `compare` is what a battle's post opens: the cars of the train, front first.

-}
view :
    { corner : List (Html msg)
    , earlier : msg
    , compare : List String -> msg
    }
    -> Model
    -> List Car
    -> Surface
    -> Instant
    -> Html msg
view controls model cars surface clock =
    let
        bucket =
            clockStep clock

        frame body =
            Feed.view
                { attributes = [ attribute "data-timeline-column" "" ]
                , corner = controls.corner
                , head = text "Race Timeline"
                , body = body
                }
    in
    case surface of
        TimelineFeed.Read feed ->
            frame
                (Html.Lazy.lazy7 posts
                    controls.earlier
                    controls.compare
                    model
                    cars
                    feed
                    (TimelineFeed.countUpTo (Instant.fromDuration (bucket * Feed.step)) feed)
                    bucket
                )

        TimelineFeed.Arriving ->
            frame (text "")

        TimelineFeed.Unreadable problem ->
            frame
                (div [ Attributes.class "p-5 text-center italic text-muted-foreground" ]
                    [ text ("The timeline could not be read: " ++ problem) ]
                )


{-| The race clock, bucketed to `Feed.step`. The clock moves every frame; the
bucket it is floored to does not, which is what lets the posts be a thunk's
argument.

Everything in the column is read against this rather than the clock: which posts
have happened, which of a window's stops and of the flag's cars they show, and how
old their headers say they are. So a post arrives up to a step after its moment, and
arrives with what it holds by then -- a window is never posted empty -- and `now`
covers a post under a step old.

-}
clockStep : Instant -> Int
clockStep clock =
    Instant.toDuration clock // Feed.step


posts : msg -> (List String -> msg) -> Model -> List Car -> Catalog.Feed -> Int -> Int -> Html msg
posts earlier compare model cars feed occurred bucket =
    let
        carsByNumber =
            List.foldr (\car -> Dict.insert car.metadata.carNumber car) Dict.empty cars
    in
    Feed.posts { earlier = earlier, empty = feed.empty, end = feed.end }
        model
        (Array.slice 0 occurred feed.posts
            |> Array.toList
            |> List.reverse
            |> List.map (post compare cars carsByNumber bucket)
        )


post : (List String -> msg) -> List Car -> Dict String Car -> Int -> Catalog.Post -> Feed.Post msg
post compare cars carsByNumber bucket p =
    let
        clock =
            bucket * Feed.step

        body =
            Maybe.map (node compare cars carsByNumber clock >> List.singleton) p.body
                |> Maybe.withDefault []

        about =
            Maybe.map (\carNumber -> subject carNumber (Dict.get carNumber carsByNumber)) p.car
                |> Maybe.map List.singleton
                |> Maybe.withDefault []

        headline =
            node compare cars carsByNumber clock (headlineAt clock p)
    in
    { key = p.key
    , headline =
        case ( carsReached clock p.body, classCar clock p |> Maybe.andThen (\carNumber -> Dict.get carNumber carsByNumber) ) of
            ( Just n, _ ) ->
                span [ Attributes.class "flex items-baseline gap-x-2" ]
                    [ headline
                    , span [ Attributes.class "text-sm tabular-nums text-muted-foreground" ] [ text (carCount n) ]
                    ]

            ( Nothing, Just car ) ->
                span [ Attributes.class "flex items-center gap-x-2" ]
                    [ headline
                    , ClassMark.name car.metadata.class
                    ]

            ( Nothing, Nothing ) ->
                headline
    , time = Feed.ago { now = bucket * Feed.step, at = p.elapsed }
    , body = div [ Attributes.class "grid gap-y-1" ] (about ++ body)
    }


{-| The headline a post stands under by the clock: the one it was written with, but for a
window the clock has reached more than one stop of, which is headed as the window it has
become. The backend heads every window as a stop, since it cannot know how far the clock
has run; only here is it known how many of the window's stops have come.
-}
headlineAt : Int -> Catalog.Post -> Catalog.Node
headlineAt clock p =
    case p.body of
        Just (Catalog.PitWindow stops) ->
            if List.length (stopsReached clock stops) > 1 then
                Catalog.Text "Pit Window"

            else
                p.headline

        _ ->
            p.headline


{-| The car a car's post is about, at the head of its body: its maker's badge beside its
number, and its team. Its class stands beside the headline.
-}
subject : String -> Maybe Car -> Html msg
subject carNumber car =
    div [ Attributes.class "flex min-w-0 items-center gap-x-1.5" ]
        [ badge car carNumber
        , span [ Attributes.class "truncate text-muted-foreground" ]
            [ text (car |> Maybe.map (.metadata >> .team) |> Maybe.withDefault "") ]
        ]


{-| A post's body, or its headline.
Cars are looked up in the field, so a body naming a second car is drawn with its badge.
-}
node : (List String -> msg) -> List Car -> Dict String Car -> Int -> Catalog.Node -> Html msg
node compare cars carsByNumber clock n =
    case n of
        Catalog.Text string ->
            text string

        Catalog.Lap lap ->
            span [ Attributes.class "tabular-nums text-muted-foreground" ] [ text (lapName lap) ]

        Catalog.LeadTaken { from, lap } ->
            span [ Attributes.class "flex items-center gap-x-1.5 tabular-nums text-muted-foreground" ]
                [ text "from"
                , badge (Dict.get from carsByNumber) from
                , text ("· " ++ lapName lap)
                ]

        Catalog.Neutralisation { since, until } ->
            span [ Attributes.class "tabular-nums text-muted-foreground" ] [ text (held clock since until) ]

        Catalog.Finish finishers ->
            let
                crossed =
                    List.filter (\f -> f.crossedAt <= clock) finishers
            in
            byClass carsByNumber .carNumber False finishRows carFinish crossed

        Catalog.PitWindow stops ->
            let
                reached =
                    stopsReached clock stops
            in
            byClass carsByNumber .carNumber (lone reached) stopRows (carStop clock) reached

        Catalog.Battle chases ->
            battle compare cars clock chases

        Catalog.FastestLap { driver, time, lap, beat, segments } ->
            div [ Attributes.class "grid gap-y-1" ]
                [ span []
                    (List.intersperse (text " · ") [ driverName driver, fastestTime time ]
                        ++ (beat |> Maybe.map (\record -> [ text " ", gain (time - record) ]) |> Maybe.withDefault [])
                        ++ [ span [ Attributes.class "tabular-nums text-muted-foreground" ] [ text (" · " ++ lapName lap) ] ]
                    )
                , case segments of
                    Catalog.ByMiniSectors miniSectors ->
                        SegmentStrip.miniSectorsRated miniSectors

                    Catalog.BySectors sectors ->
                        SegmentStrip.sectorsRated sectors
                ]


{-| The driver the stop's post stands under, and the one it came in under where that was
someone else. Each name is shortened the way the app spells a driver.
-}
seatText : Catalog.Seat -> String
seatText { driver, handedOver } =
    case handedOver of
        Just before ->
            Maybe.map2 Driver.handover (driverNamed before) (driverNamed driver)
                |> Maybe.withDefault (before ++ " → " ++ driver)

        Nothing ->
            shortName driver


{-| How many cars a post about the field holds by the clock -- a window's stops, the flag's
finishers -- which its headline counts. A post about anything else counts none.
-}
carsReached : Int -> Maybe Catalog.Node -> Maybe Int
carsReached clock body =
    case body of
        Just (Catalog.PitWindow stops) ->
            let
                reached =
                    stopsReached clock stops
            in
            if lone reached then
                Nothing

            else
                Just (List.length reached)

        Just (Catalog.Finish finishers) ->
            Just (List.length (List.filter (\f -> f.crossedAt <= clock) finishers))

        _ ->
            Nothing


{-| The car whose class stands beside a post's headline: the post's own car, a battle's
front car, as a fight is within one class, or the one car of a window the clock has
reached a single stop of.
-}
classCar : Int -> Catalog.Post -> Maybe String
classCar clock p =
    case ( p.car, p.body ) of
        ( Just carNumber, _ ) ->
            Just carNumber

        ( Nothing, Just (Catalog.Battle chases) ) ->
            List.head chases |> Maybe.map .ahead

        ( Nothing, Just (Catalog.PitWindow stops) ) ->
            case stopsReached clock stops of
                [ stop ] ->
                    Just stop.carNumber

                _ ->
                    Nothing

        _ ->
            Nothing


{-| The stops of a window the clock has reached. A window's later stops are not there yet,
so how many it will hold is never read off it.
-}
stopsReached : Int -> List Catalog.Stop -> List Catalog.Stop
stopsReached clock =
    List.filter (\s -> s.enteredAt <= clock)


{-| Whether a window holds a single stop by the clock.
It is drawn as that car's, with no count beside its headline and its class beside it instead.
-}
lone : List a -> Bool
lone items =
    List.length items == 1


{-| The count beside a headline.
-}
carCount : Int -> String
carCount n =
    if n == 1 then
        "1 car"

    else
        String.fromInt n ++ " cars"


{-| The cars of a post about the field, grouped by class in the order the grid lists them,
each class named once above its cars, which `arrange` lays out. Within a class the cars keep
the order the post lists them in, which is the order the clock reached them. A car the field
has no row for stands in the last group, under no name.

A post that holds one car `alone` names no class above it: its headline names it.

-}
byClass : Dict String Car -> (a -> String) -> Bool -> String -> (Maybe Car -> a -> Html msg) -> List a -> Html msg
byClass carsByNumber carNumberOf alone arrange draw items =
    let
        carOf item =
            Dict.get (carNumberOf item) carsByNumber

        classOf item =
            carOf item
                |> Maybe.map (.metadata >> .class)
                |> Maybe.withDefault Class.none

        group class_ =
            div [ Attributes.class "grid gap-y-0.5" ]
                [ if alone || class_ == Class.none then
                    text ""

                  else
                    ClassMark.name class_
                , div [ Attributes.class arrange ]
                    (items |> List.filter (\item -> classOf item == class_) |> List.map (\item -> draw (carOf item) item))
                ]
    in
    div [ Attributes.class "grid gap-y-1.5" ]
        (items
            |> List.map classOf
            |> List.Extra.unique
            |> List.sortWith Class.compare
            |> List.map group
        )


{-| The flag's cars stand side by side, as many to a row as the body is wide.
-}
finishRows : String
finishRows =
    "flex flex-wrap gap-x-2.5 gap-y-0.5"


{-| A window's stops stand one to a row, in four columns every row of the class shares: the
car, the lap it came in on, the lane's time, and the driver.
-}
stopRows : String
stopRows =
    "grid grid-cols-[auto_auto_auto_minmax(0,1fr)] items-center gap-x-2 gap-y-0.5"


{-| A car that took the flag: its maker's badge beside its number. Its class is the group it
stands in.
-}
carFinish : Maybe Car -> Catalog.Finisher -> Html msg
carFinish car f =
    badge car f.carNumber


{-| A stop of the window, a row of `stopRows`: its car's badge, the lap it came in on, how long
the lane took, and to its right the driver it goes back out under -- with the one it came
in under, where the stop changed driver. Its class is the group it stands in.

How long the lane took and who took the car back out are known once the car leaves the lane,
so until the clock reaches that the row says the car is in the lane, under the driver it came
in under.

-}
carStop : Int -> Maybe Car -> Catalog.Stop -> Html msg
carStop clock car s =
    let
        out =
            s.enteredAt + s.laneTime <= clock
    in
    div [ Attributes.class "col-span-4 grid grid-cols-subgrid items-center" ]
        [ badge car s.carNumber
        , span [ Attributes.class "text-right tabular-nums text-muted-foreground" ]
            [ text (lapShort s.lap) ]
        , if out then
            span [ Attributes.class "tabular-nums text-muted-foreground" ]
                [ text (minutesAndSeconds s.laneTime) ]

          else
            span [ Attributes.class "text-[11px] italic text-muted-foreground" ]
                [ text "In lane" ]
        , span [ Attributes.class "truncate text-[11px] text-muted-foreground" ]
            [ text
                (if out then
                    seatText s.seat

                 else
                    shortName (Maybe.withDefault s.seat.driver s.seat.handedOver)
                )
            ]
        ]


{-| A lap as a post names it: `Lap 23`.
-}
lapName : Int -> String
lapName lap =
    "Lap " ++ String.fromInt lap


{-| A lap as a row of a window names it, where every row says one: `L23`.
-}
lapShort : Int -> String
lapShort lap =
    "L" ++ String.fromInt lap


{-| How long a flag that neutralised the race has held by the clock: how long so far while
it holds, and how long it lasted once the clock reaches the next flag. The end is never
read before the clock reaches it.
-}
held : Int -> Duration -> Maybe Duration -> String
held clock since until =
    case
        until
            |> Maybe.andThen
                (\end ->
                    if end <= clock then
                        Just end

                    else
                        Nothing
                )
    of
        Just end ->
            "Lasted " ++ minutesAndSeconds (end - since)

        Nothing ->
            minutesAndSeconds (clock - since) ++ " so far"


{-| A span of time to the second, with the minutes always written so every row of a window
reads alike: `0:43`, `1:05`. A span past the hour reads as the clock does.
-}
minutesAndSeconds : Duration -> String
minutesAndSeconds ms =
    if ms >= 0 && ms < 60000 then
        "0:" ++ String.padLeft 2 '0' (String.fromInt (ms // 1000))

    else
        Duration.toStringToSeconds ms


{-| The badge the rest of the app rows a car with. A car the field has no row for has no
maker to draw, and is its number alone, at the badge's height.
-}
badge : Maybe Car -> String -> Html msg
badge car carNumber =
    case car of
        Just c ->
            CarNumberBadge.viewRow c.metadata

        Nothing ->
            span [ Attributes.class "flex h-[1.375rem] items-center text-xs font-bold tabular-nums" ] [ text ("#" ++ carNumber) ]


{-| A battle's post: the train of cars the clock has reached, front first, each with its
place in the class, who drove it on the lap and the rate it is closing on the car above it,
and the press that opens them in a column of their own. Under the train, its gap chart.

The post stands still while the clock runs on, but for a car joining the train, so it is
drawn lazily: the press, the field and the chases are held across renders and the count of
chases reached is a number, so it is drawn again only when a car joins.

-}
battle : (List String -> msg) -> List Car -> Int -> List Catalog.Chase -> Html msg
battle compare field clock chases =
    Html.Lazy.lazy4 battleView compare field chases (List.length (List.filter (\c -> c.crossedAt <= clock) chases))


{-| The train as it stood at the latest of the first `reached` chases to have opened.

Each car's place is its place in the class at that chase, as `classAt` orders it; the gap
chart runs up to the lap of that chase. Neither reaches past the post's moment.

-}
battleView : (List String -> msg) -> List Car -> List Catalog.Chase -> Int -> Html msg
battleView compare field chases reached =
    let
        opened =
            List.sortBy .crossedAt chases |> List.take reached

        rows =
            train (List.filter (\c -> List.member c opened) chases)

        carOf carNumber =
            List.Extra.find (\car -> car.metadata.carNumber == carNumber) field

        latest =
            List.Extra.last opened

        trainCars =
            List.filterMap (.carNumber >> carOf) rows

        class =
            Maybe.map2 (\chase front -> classAt chase.crossedAt front.metadata.class field)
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
                , span [ Attributes.class "truncate" ] [ text (shortName driver) ]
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
            |> Maybe.andThen (\lap -> battleGap class trainCars lap.lap)
            |> Maybe.withDefault (text "")
        ]


{-| The class as it ran at a moment: the cars that had completed the most laps by then
first, and of those on one lap, the one that crossed the line first. The order is read off
the crossings alone, so it holds nothing past the moment, and ranks a crossing the feed gave
no place.
-}
classAt : Duration -> Class -> List Car -> List Car
classAt at class field =
    field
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


{-| A train's cars, front first, each with who drove it and the rate it is closing on the
car above it: the front car, which the first chase closes on and which closes on nobody, then
each chase's car.

The chases a clock has reached are always one unbroken stretch of the train: the backend
lengthens a train a car at either end, chase by chase as they open, so the first of them to
open are cars next to one another.

-}
train : List Catalog.Chase -> List { carNumber : String, driver : String, rate : Maybe Int }
train chases =
    case chases of
        [] ->
            []

        front :: _ ->
            { carNumber = front.ahead, driver = front.aheadDriver, rate = Nothing }
                :: List.map (\c -> { carNumber = c.carNumber, driver = c.driver, rate = Just c.msPerLap }) chases


{-| The gap chart of a train, as the battle's column of its own draws it: the train's cars
measured against the mean of the class-mates from two ahead of its front car to two behind
its last in `class`, the class as it ran, over the `battleLaps` laps up to `lap`.
-}
battleGap : List Car -> List Car -> Int -> Maybe (Html msg)
battleGap class trainCars lap =
    GapChart.gapAmongLaps { first = max 1 (lap - battleLaps + 1), last = lap }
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
battleLaps : Int
battleLaps =
    10


{-| The class-mates from two ahead of the train's front car to two behind its last, the cars
between them included: the group its gaps are measured against.

Every car of a train has run by its chase, so the class holds them all; a train it held none
of would have no group, and no chart.

-}
around : List Car -> List Car -> List Car
around class trainCars =
    let
        places =
            List.filterMap
                (\car -> List.Extra.findIndex (\other -> other.metadata.carNumber == car.metadata.carNumber) class)
                trainCars
    in
    case ( List.minimum places, List.maximum places ) of
        ( Just front, Just back ) ->
            class
                |> List.drop (max 0 (front - 2))
                |> List.take (back - max 0 (front - 2) + 3)

        _ ->
            []


{-| How much a fastest lap took off the record it beat, signed as the time it moved the
record by.
-}
gain : Duration -> Html msg
gain delta =
    span [ Attributes.class "tabular-nums text-muted-foreground" ]
        [ text (Duration.toString delta) ]


fastestTime : Duration -> Html msg
fastestTime time =
    span [ Attributes.style "color" (Performance.textColorOf Performance.Fastest) ]
        [ text (Duration.toString time) ]


{-| A name the feed spelled with no surname in it is drawn as it was spelled.
-}
shortName : String -> String
shortName name =
    Maybe.withDefault name (Maybe.map Driver.initialsAndSurname (driverNamed name))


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


driverName : String -> Html msg
driverName name =
    text (shortName name)


driverNamed : String -> Maybe Driver
driverNamed =
    fromUppercasedSurname >> Maybe.map Driver.fromName
