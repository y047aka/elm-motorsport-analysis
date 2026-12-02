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

`earlier` and `compare` are a thunk's arguments, which `Html.Lazy` compares by reference: hand over values held across renders, not a constructor applied in the view, or the posts are drawn again on every render. `compare` is what a battle's post opens: the two cars, the one ahead first.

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
            |> List.map (post compare carsByNumber bucket)
        )


post : (List String -> msg) -> Dict String Car -> Int -> Catalog.Post -> Feed.Post msg
post compare carsByNumber bucket p =
    let
        clock =
            bucket * Feed.step

        body =
            case ( p.car, p.body ) of
                ( Just chasing, Just ((Catalog.Chasing ahead _) as chase) ) ->
                    [ battle compare carsByNumber clock chasing ahead chase ]

                _ ->
                    Maybe.map (node carsByNumber clock >> List.singleton) p.body
                        |> Maybe.withDefault []

        about =
            Maybe.map (\carNumber -> subject carNumber (Dict.get carNumber carsByNumber)) p.car
                |> Maybe.map List.singleton
                |> Maybe.withDefault []
    in
    { key = p.key
    , headline = node carsByNumber clock p.headline
    , time = Feed.ago { now = bucket * Feed.step, at = p.elapsed }
    , body = div [ Attributes.class "grid gap-y-1" ] (about ++ body)
    , stamp = p.stamp
    }


{-| The car a car's post is about, at the head of its body: its number beside its class's
mark, and its team.
-}
subject : String -> Maybe Car -> Html msg
subject carNumber car =
    div [ Attributes.class "flex min-w-0 items-center gap-x-1.5" ]
        [ carLabel carNumber car
        , span [ Attributes.class "truncate text-muted-foreground" ]
            [ text (car |> Maybe.map (.metadata >> .team) |> Maybe.withDefault "") ]
        ]


{-| A post's body, or its headline.
Cars are looked up in the field, so a body naming a second car is drawn with its class.
-}
node : Dict String Car -> Int -> Catalog.Node -> Html msg
node carsByNumber clock n =
    case n of
        Catalog.Text string ->
            text string

        Catalog.Finish finishers ->
            let
                crossed =
                    List.filter (\f -> f.crossedAt <= clock) finishers
            in
            div [ Attributes.class "grid gap-y-1" ]
                [ byClass carsByNumber .carNumber carFinish crossed
                , div [ Attributes.class "text-[11px] tabular-nums text-muted-foreground" ]
                    [ text (finishedCount crossed) ]
                ]

        Catalog.PitWindow stops ->
            let
                reached =
                    List.filter (\s -> s.enteredAt <= clock) stops

                changed =
                    List.filterMap changedSeat reached
            in
            div [ Attributes.class "grid gap-y-1" ]
                (byClass carsByNumber .carNumber carStop reached
                    :: div [ Attributes.class "text-[11px] tabular-nums text-muted-foreground" ]
                        [ text (widthOf reached) ]
                    :: seatLines changed
                )

        Catalog.Chasing ahead ms ->
            div [ Attributes.class "flex items-center gap-x-1.5" ]
                [ text "Chasing", carLabel ahead (Dict.get ahead carsByNumber), text (closingRate ms) ]

        Catalog.PitStop { laneTime, seat } ->
            [ Maybe.map (\t -> span [ Attributes.class "tabular-nums" ] [ text (Duration.toString t) ]) laneTime
            , Maybe.map (seatText >> text) seat
            ]
                |> List.filterMap identity
                |> List.intersperse (text " · ")
                |> span []

        Catalog.FastestLap { driver, time, segments } ->
            div [ Attributes.class "grid gap-y-1" ]
                [ span []
                    (List.intersperse (text " · ") [ driverName driver, fastestTime time ])
                , case segments of
                    Catalog.ByMiniSectors miniSectors ->
                        SegmentStrip.miniSectorsRated miniSectors

                    Catalog.BySectors sectors ->
                        SegmentStrip.sectorsRated sectors
                ]


{-| The stop of a wave that changed driver, beside its car's number. A wave whose stops kept
their drivers makes no line: it stands under the field, and names the drivers it changed.
-}
changedSeat : Catalog.Stop -> Maybe ( String, Catalog.Seat )
changedSeat stop =
    stop.seat
        |> Maybe.andThen (\seat -> Maybe.map (\_ -> ( stop.carNumber, seat )) seat.handedOver)


{-| The handovers a wave made, one line each. A wave whose stops kept their drivers makes no
line.
-}
seatLines : List ( String, Catalog.Seat ) -> List (Html msg)
seatLines changed =
    case changed of
        [] ->
            []

        _ ->
            [ div [ Attributes.class "grid gap-y-0.5 text-[11px] leading-tight text-muted-foreground" ]
                (List.map (\( carNumber, seat ) -> div [] [ text ("#" ++ carNumber ++ "  " ++ seatText seat) ]) changed)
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


{-| How wide the wave is: the first stop's crossing to the last the clock has reached.
-}
widthOf : List Catalog.Stop -> String
widthOf reached =
    case ( List.head reached, List.maximum (List.map .enteredAt reached) ) of
        ( Just first, Just latest ) ->
            String.fromInt (List.length reached)
                ++ (if List.length reached == 1 then
                        " car"

                    else
                        " cars · " ++ Duration.toStringToSeconds (latest - first.enteredAt)
                   )

        _ ->
            ""


{-| How many cars have taken the flag so far.
-}
finishedCount : List Catalog.Finisher -> String
finishedCount crossed =
    case List.length crossed of
        1 ->
            "1 car finished"

        n ->
            String.fromInt n ++ " cars finished"


{-| The cars of a post about the field, grouped by class in the order the grid lists them,
each class named once above its cars, which take the body's whole width. Within a class the
cars keep the order the post lists them in, which is the order the clock reached them. A car
the field has no row for stands in the last group, under no name.
-}
byClass : Dict String Car -> (a -> String) -> (Maybe Car -> a -> Html msg) -> List a -> Html msg
byClass carsByNumber carNumberOf draw items =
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
                , div [ Attributes.class "flex flex-wrap gap-x-2.5 gap-y-0.5" ]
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


{-| A car that took the flag: its maker's badge beside its number. Its class is the group it
stands in.
-}
carFinish : Maybe Car -> Catalog.Finisher -> Html msg
carFinish car f =
    badge car f.carNumber


{-| A car of the window: its maker's badge beside its number, and how long the lane took where
the round timed it. Its class is the group it stands in.
-}
carStop : Maybe Car -> Catalog.Stop -> Html msg
carStop car s =
    span [ Attributes.class "inline-flex items-center gap-x-0.5 tabular-nums" ]
        [ badge car s.carNumber
        , s.laneTime
            |> Maybe.map (\t -> span [ Attributes.class "text-muted-foreground" ] [ text (Duration.toStringToSeconds t) ])
            |> Maybe.withDefault (text "")
        ]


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


{-| A battle's post: the car ahead, and the press that opens the two in a column of their own.
-}
battle : (List String -> msg) -> Dict String Car -> Int -> String -> String -> Catalog.Node -> Html msg
battle compare cars clock chasing ahead body =
    div [ Attributes.class "flex flex-wrap items-center gap-x-1.5 gap-y-1" ]
        [ node cars clock body
        , button
            [ Attributes.class "ms-auto shrink-0 rounded border border-border px-1.5 text-[10px] leading-4 text-muted-foreground cursor-pointer transition-colors hover:bg-accent/40"
            , attribute "aria-label" ("Compare cars #" ++ ahead ++ ", #" ++ chasing)
            , onClick (compare [ ahead, chasing ])
            ]
            [ text "Compare" ]
        ]


carLabel : String -> Maybe Car -> Html msg
carLabel carNumber car =
    div [ Attributes.class "flex items-center gap-x-1.5" ]
        (text ("#" ++ carNumber)
            :: (car |> Maybe.map (.metadata >> .class >> ClassMark.name >> List.singleton) |> Maybe.withDefault [])
        )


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
