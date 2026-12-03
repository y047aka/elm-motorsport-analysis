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
import Motorsport.Lap.Performance as Performance
import Motorsport.Lap.SegmentStrip as SegmentStrip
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


{-| The race clock, bucketed to the stamp's step. The clock moves every frame; the
bucket it is floored to does not, which is what lets the posts be a thunk's
argument.

Everything in the column is read against this rather than the clock: which posts
have happened, which of a window's stops and of the flag's cars they show, and how
old their stamps say they are. So a post arrives up to a step after its moment, and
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
    in
    { key = p.key
    , headline =
        case ( carsReached clock p.body, classCar p |> Maybe.andThen (\carNumber -> Dict.get carNumber carsByNumber) ) of
            ( Just n, _ ) ->
                span [ Attributes.class "flex items-baseline gap-x-2" ]
                    [ node compare cars carsByNumber clock p.headline
                    , span [ Attributes.class "text-sm tabular-nums text-muted-foreground" ] [ text (carCount n) ]
                    ]

            ( Nothing, Just car ) ->
                span [ Attributes.class "flex items-center gap-x-2" ]
                    [ node compare cars carsByNumber clock p.headline
                    , ClassMark.name car.metadata.class
                    ]

            ( Nothing, Nothing ) ->
                node compare cars carsByNumber clock p.headline
    , time = Feed.ago { now = bucket * Feed.step, at = p.elapsed }
    , body = div [ Attributes.class "grid gap-y-1" ] (about ++ body)
    , stamp = p.stamp
    }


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

        Catalog.Finish finishers ->
            let
                crossed =
                    List.filter (\f -> f.crossedAt <= clock) finishers
            in
            byClass carsByNumber .carNumber finishRows carFinish crossed

        Catalog.PitWindow stops ->
            let
                reached =
                    List.filter (\s -> s.enteredAt <= clock) stops
            in
            byClass carsByNumber .carNumber stopRows carStop reached

        Catalog.PitStop { laneTime, seat } ->
            [ Maybe.map (\t -> span [ Attributes.class "tabular-nums" ] [ text (Duration.toString t) ]) laneTime
            , Just (text (seatText seat))
            ]
                |> List.filterMap identity
                |> List.intersperse (text " · ")
                |> span []

        Catalog.Battle chases ->
            battle compare cars carsByNumber clock chases

        Catalog.FastestLap { driver, time, beat, segments } ->
            div [ Attributes.class "grid gap-y-1" ]
                [ span []
                    (List.intersperse (text " · ") [ driverName driver, fastestTime time ]
                        ++ (beat |> Maybe.map (\record -> [ text " ", gain (time - record) ]) |> Maybe.withDefault [])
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
            Just (List.length (List.filter (\s -> s.enteredAt <= clock) stops))

        Just (Catalog.Finish finishers) ->
            Just (List.length (List.filter (\f -> f.crossedAt <= clock) finishers))

        _ ->
            Nothing


{-| The car whose class stands beside a post's headline: the post's own car, or a battle's
front car, as a fight is within one class.
-}
classCar : Catalog.Post -> Maybe String
classCar p =
    case ( p.car, p.body ) of
        ( Just carNumber, _ ) ->
            Just carNumber

        ( Nothing, Just (Catalog.Battle chases) ) ->
            List.head chases |> Maybe.map .ahead

        _ ->
            Nothing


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
-}
byClass : Dict String Car -> (a -> String) -> String -> (Maybe Car -> a -> Html msg) -> List a -> Html msg
byClass carsByNumber carNumberOf arrange draw items =
    let
        carOf item =
            Dict.get (carNumberOf item) carsByNumber

        classOf item =
            carOf item
                |> Maybe.map (.metadata >> .class)
                |> Maybe.withDefault Class.none

        group class_ =
            div [ Attributes.class "grid gap-y-0.5" ]
                [ if class_ == Class.none then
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


{-| A window's stops stand one to a row, in three columns every row of the class shares: the
car, the lane's time, and the driver.
-}
stopRows : String
stopRows =
    "grid grid-cols-[auto_auto_minmax(0,1fr)] items-center gap-x-2 gap-y-0.5"


{-| A car that took the flag: its maker's badge beside its number. Its class is the group it
stands in.
-}
carFinish : Maybe Car -> Catalog.Finisher -> Html msg
carFinish car f =
    badge car f.carNumber


{-| A stop of the window, a row of `stopRows`: its car's badge, how long the lane took where
the round timed it, and to its right the driver it goes back out under -- with the one it came
in under, where the stop changed driver. Its class is the group it stands in.
-}
carStop : Maybe Car -> Catalog.Stop -> Html msg
carStop car s =
    div [ Attributes.class "col-span-3 grid grid-cols-subgrid items-center" ]
        [ badge car s.carNumber
        , span [ Attributes.class "tabular-nums text-muted-foreground" ]
            [ text (Maybe.map laneClock s.laneTime |> Maybe.withDefault "") ]
        , span [ Attributes.class "truncate text-[11px] text-muted-foreground" ]
            [ text (seatText s.seat) ]
        ]


{-| A lane's time to the second, with the minutes always written so every row of a window
reads alike: `0:43`, `1:05`. A stop held past the hour reads as the clock does.
-}
laneClock : Duration -> String
laneClock ms =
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


{-| A battle's post: the train of cars the clock has reached, front first, each with who
drove it on the lap and the rate it is closing on the car above it, and the press that opens
them in a column of their own. A car closing on one the clock has not shown yet is drawn under the car it is chasing.

Under the train, the gap chart of its cars over the laps up to its latest chase the clock
has reached. The chart stands still while the clock runs on, so it is drawn lazily: of the
three it is drawn from, the field and the chases are held across renders and the count of
chases reached is a number, so it is drawn again only when a car joins the train.

-}
battle : (List String -> msg) -> List Car -> Dict String Car -> Int -> List Catalog.Chase -> Html msg
battle compare field cars clock chases =
    let
        reached =
            List.filter (\c -> c.crossedAt <= clock) chases

        rows =
            train reached

        carNumbers =
            List.map .carNumber rows

        compareButton =
            button
                [ Attributes.class "shrink-0 rounded border border-border px-1.5 text-[10px] leading-4 text-muted-foreground cursor-pointer transition-colors hover:bg-accent/40"
                , attribute "aria-label" ("Compare cars " ++ String.join ", " (List.map (\n -> "#" ++ n) carNumbers))
                , onClick (compare carNumbers)
                ]
                [ text "Compare" ]

        row index { carNumber, driver, rate } =
            let
                car =
                    Dict.get carNumber cars
            in
            div [ Attributes.class "col-span-3 grid grid-cols-subgrid items-center" ]
                [ badge car carNumber
                , span [ Attributes.class "truncate" ] [ text (shortName driver) ]
                , case ( rate, index ) of
                    ( Just ms, _ ) ->
                        span [ Attributes.class "justify-self-end tabular-nums" ] [ text ("↑ " ++ closingRate ms) ]

                    ( Nothing, 0 ) ->
                        div [ Attributes.class "justify-self-end" ] [ compareButton ]

                    ( Nothing, _ ) ->
                        text ""
                ]
    in
    div [ Attributes.class "grid gap-y-1.5" ]
        [ div [ Attributes.class "grid grid-cols-[auto_minmax(0,1fr)_auto] items-center gap-x-2 gap-y-0.5" ]
            (List.indexedMap row rows)
        , Html.Lazy.lazy3 battleGap field chases (List.length reached)
        ]


{-| A train's cars, front first, each with who drove it and the rate it is closing on the
car above it; the front car closes on nobody shown.
-}
train : List Catalog.Chase -> List { carNumber : String, driver : String, rate : Maybe Int }
train chases =
    chases
        |> List.foldl
            (\c acc ->
                if List.head acc |> Maybe.map .carNumber |> (==) (Just c.ahead) then
                    { carNumber = c.carNumber, driver = c.driver, rate = Just c.msPerLap } :: acc

                else
                    { carNumber = c.carNumber, driver = c.driver, rate = Just c.msPerLap }
                        :: { carNumber = c.ahead, driver = c.aheadDriver, rate = Nothing }
                        :: acc
            )
            []
        |> List.reverse


{-| The gap chart of a train, as the battle's column of its own draws it: the train's cars
measured against the mean of the class-mates from two ahead of its front car to two behind
its last, over the `battleLaps` laps up to the one its latest chase reached was posted on.

The chases reached are the first `reached` to have opened. The range ends on the lap of a
chase the clock has reached, so the chart shows nothing past the post's moment, and nothing
it is told changes while the clock runs on. The class-mates are placed as they ran on that
lap, read off the positions the laps carry.

-}
battleGap : List Car -> List Catalog.Chase -> Int -> Html msg
battleGap field chases reached =
    let
        opened =
            List.sortBy .crossedAt chases |> List.take reached

        trainCars =
            train (List.filter (\c -> List.member c opened) chases)
                |> List.filterMap (\row -> List.Extra.find (\car -> car.metadata.carNumber == row.carNumber) field)

        lapOf latest =
            List.Extra.find (\car -> car.metadata.carNumber == latest.carNumber) field
                |> Maybe.andThen (.laps >> List.filter (\lap -> Instant.toDuration lap.elapsed <= latest.crossedAt) >> List.Extra.last)
                |> Maybe.map .lap

        chart lap =
            let
                range =
                    { first = max 1 (lap - battleLaps + 1), last = lap }
            in
            GapChart.gapAmongLaps range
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
                , among = List.map .laps (aroundOnLap lap field trainCars)
                }
    in
    List.Extra.last opened
        |> Maybe.andThen lapOf
        |> Maybe.andThen chart
        |> Maybe.withDefault (text "")


{-| How many laps a battle's gap chart reaches back: the laps the battle was read off and as
many again before them.
-}
battleLaps : Int
battleLaps =
    10


{-| The class-mates from two ahead of the train's front car to two behind its last, as they
ran on the lap: the group its gaps are measured against. A car that ran no such lap is in no
place on it.
-}
aroundOnLap : Int -> List Car -> List Car -> List Car
aroundOnLap lap field trainCars =
    let
        placed =
            List.head trainCars
                |> Maybe.map
                    (\front ->
                        field
                            |> List.filter (\car -> car.metadata.class == front.metadata.class)
                            |> List.filterMap
                                (\car ->
                                    List.Extra.find (\l -> l.lap == lap) car.laps
                                        |> Maybe.andThen .position
                                        |> Maybe.map (\position -> ( position, car ))
                                )
                            |> List.sortBy Tuple.first
                            |> List.map Tuple.second
                    )
                |> Maybe.withDefault []

        places =
            List.filterMap
                (\car -> List.Extra.findIndex (\other -> other.metadata.carNumber == car.metadata.carNumber) placed)
                trainCars
    in
    case ( List.minimum places, List.maximum places ) of
        ( Just front, Just back ) ->
            placed
                |> List.drop (max 0 (front - 2))
                |> List.take (back - max 0 (front - 2) + 3)

        _ ->
            trainCars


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
