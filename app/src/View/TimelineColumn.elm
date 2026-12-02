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
import Motorsport.Driver as Driver exposing (Driver)
import Motorsport.Duration as Duration exposing (Duration)
import Motorsport.Flag exposing (Flag(..))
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
                    (TimelineFeed.countUpTo clock feed)
                    (clockStep clock)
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

The stamps are printed against this rather than the clock, which costs the accuracy
they can claim: a stamp is never ahead of the truth and never two steps behind it,
so `now` covers a post under half a minute old.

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
        frame =
            case p.by of
                Catalog.ByCar carNumber ->
                    let
                        car =
                            Dict.get carNumber carsByNumber
                    in
                    { avatar = carAvatar car
                    , headline = carLabel carNumber car
                    , author = text (car |> Maybe.map (.metadata >> .team) |> Maybe.withDefault "")
                    }

                Catalog.ByFrame slots ->
                    { avatar = node carsByNumber slots.avatar
                    , headline = node carsByNumber slots.headline
                    , author = node carsByNumber slots.author
                    }
    in
    { key = p.key
    , avatar = frame.avatar
    , headline = frame.headline
    , time = Feed.ago { now = bucket * Feed.step, at = p.elapsed }
    , author = frame.author
    , body =
        case ( p.by, p.body ) of
            ( Catalog.ByCar chasing, Catalog.Chasing ahead _ ) ->
                battle compare carsByNumber chasing ahead p.body

            _ ->
                node carsByNumber p.body
    , stamp = p.stamp
    }


{-| A post's body, or one of a `Post`'s four slots.
Cars are looked up in the field, so a body naming a second car is drawn with its class.
-}
node : Dict String Car -> Catalog.Node -> Html msg
node cars n =
    case n of
        Catalog.Text string ->
            text string

        Catalog.RaceControlAvatar flag ->
            raceControl flag

        Catalog.Chasing ahead ms ->
            div [ Attributes.class "flex items-center gap-x-1.5" ]
                [ text "Chasing", carLabel ahead (Dict.get ahead cars), text (closingRate ms) ]

        Catalog.Handover { handedOver, tookOver } ->
            text
                (Maybe.map2 Driver.handover (driverNamed handedOver) (driverNamed tookOver)
                    |> Maybe.withDefault (handedOver ++ " → " ++ tookOver)
                )

        Catalog.FastestLap { driver, time, segments } ->
            div [ Attributes.class "grid gap-y-1" ]
                [ span []
                    (List.intersperse (text " · ") [ text "Class Fastest Lap", driverName driver, fastestTime time ])
                , case segments of
                    Catalog.ByMiniSectors miniSectors ->
                        SegmentStrip.miniSectorsRated miniSectors

                    Catalog.BySectors sectors ->
                        SegmentStrip.sectorsRated sectors
                ]


{-| A battle's post: the car ahead, and the press that opens the two in a column of their own.
-}
battle : (List String -> msg) -> Dict String Car -> String -> String -> Catalog.Node -> Html msg
battle compare cars chasing ahead body =
    div [ Attributes.class "flex flex-wrap items-center gap-x-1.5 gap-y-1" ]
        [ node cars body
        , button
            [ Attributes.class "ms-auto shrink-0 rounded border border-border px-1.5 text-[10px] leading-4 text-muted-foreground cursor-pointer transition-colors hover:bg-accent/40"
            , attribute "aria-label" ("Compare cars #" ++ ahead ++ ", #" ++ chasing)
            , onClick (compare [ ahead, chasing ])
            ]
            [ text "Compare" ]
        ]


{-| A car the field has no row for wears race control's plain avatar and no class mark: the agent names cars, and the field is what says how one looks.
-}
carAvatar : Maybe Car -> Html msg
carAvatar car =
    car
        |> Maybe.map (.metadata >> CarNumberBadge.viewAvatar)
        |> Maybe.withDefault (raceControl Nothing)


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
    text (Maybe.withDefault name (Maybe.map Driver.initialsAndSurname (driverNamed name)))


{-| A name the feed spelled with no surname in it is drawn as it was spelled.
-}
driverNamed : String -> Maybe Driver
driverNamed =
    fromUppercasedSurname >> Maybe.map Driver.fromName


raceControl : Maybe Flag -> Html msg
raceControl flag =
    CarNumberBadge.circle
        { ground = "text-[9px] font-bold " ++ flagColor flag
        , colour = Nothing
        , label = "RC"
        , mark = Nothing
        }


{-| The colours the app already wears the flags in: `PlaybackControls`'s chips, except green, whose chip is a translucent one.
-}
flagColor : Maybe Flag -> String
flagColor flag =
    case flag of
        Just FullCourseYellow ->
            "bg-yellow-400 text-yellow-950"

        Just SafetyCar ->
            "bg-orange-500 text-orange-950"

        Just RedFlag ->
            "bg-red-600 text-white"

        Just GreenFlag ->
            "bg-green-500 text-green-950"

        Nothing ->
            "bg-muted text-muted-foreground"
