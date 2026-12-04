module View.TimelineColumn exposing (Model, init, view)

{-| The round's events as a column of the strip: what has happened by the race
clock, newest first, one post per event.

The feed -- the frame, the posts, their paging -- is `View.Feed`. The posts arrive as an A2UI surface, `TimelineFeed`'s, and what is here draws what `TimelineFeed.Catalog` reads out of it.
What of a post the clock has reached is `TimelineFeed.AsOf`'s to say; each kind of post is drawn by a module of its own under `View.TimelineColumn`, and what is here frames them.

The visual tests locate the column by `data-timeline-column`.

-}

import Array
import Dict exposing (Dict)
import Html exposing (Html, div, span, text)
import Html.Attributes as Attributes exposing (attribute)
import Html.Lazy
import Motorsport.Instant as Instant exposing (Instant)
import Motorsport.Race.Car exposing (Car)
import TimelineFeed exposing (Surface)
import TimelineFeed.AsOf as AsOf
import TimelineFeed.Catalog as Catalog
import View.ClassMark as ClassMark
import View.Feed as Feed
import View.TimelineColumn.Battle as Battle
import View.TimelineColumn.FastestLap as FastestLap
import View.TimelineColumn.Field as Field
import View.TimelineColumn.Parts exposing (badge, byNumber, lapName, minutesAndSeconds)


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
            byNumber cars
    in
    Feed.posts { earlier = earlier, empty = feed.empty, end = feed.end }
        model
        (Array.slice 0 occurred feed.posts
            |> Array.toList
            |> List.reverse
            |> List.map (AsOf.asOf (bucket * Feed.step) >> post compare cars carsByNumber)
        )


{-| A post as `AsOf` hands it over: what of it the clock has reached, and nothing else.
-}
post : (List String -> msg) -> List Car -> Dict String Car -> AsOf.Post -> Feed.Post msg
post compare cars carsByNumber p =
    let
        draw =
            node compare cars carsByNumber

        body =
            Maybe.map (draw >> List.singleton) p.body
                |> Maybe.withDefault []

        about =
            Maybe.map (\carNumber -> subject carNumber (Dict.get carNumber carsByNumber)) p.car
                |> Maybe.map List.singleton
                |> Maybe.withDefault []
    in
    { key = p.key
    , headline =
        case p.beside of
            AsOf.CarCount n ->
                span [ Attributes.class "flex items-baseline gap-x-2" ]
                    [ text p.headline
                    , span [ Attributes.class "text-sm tabular-nums text-muted-foreground" ] [ text (carCount n) ]
                    ]

            AsOf.ClassOf carNumber ->
                case Dict.get carNumber carsByNumber of
                    Just car ->
                        span [ Attributes.class "flex items-center gap-x-2" ]
                            [ text p.headline
                            , ClassMark.name car.metadata.class
                            ]

                    Nothing ->
                        text p.headline

            AsOf.Plain ->
                text p.headline
    , time = Feed.ago { now = p.now, at = p.elapsed }
    , body = div [ Attributes.class "grid gap-y-1" ] (about ++ body)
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


{-| A post's body.
Cars are looked up in the field, so a body naming a second car is drawn with its badge.
-}
node : (List String -> msg) -> List Car -> Dict String Car -> AsOf.Body -> Html msg
node compare cars carsByNumber n =
    case n of
        AsOf.Text string ->
            text string

        AsOf.Lap lap ->
            span [ Attributes.class "tabular-nums text-muted-foreground" ] [ text (lapName lap) ]

        AsOf.LeadTaken { from, lap } ->
            span [ Attributes.class "flex items-center gap-x-1.5 tabular-nums text-muted-foreground" ]
                [ text "from"
                , badge (Dict.get from carsByNumber) from
                , text ("· " ++ lapName lap)
                ]

        AsOf.Neutralisation spell ->
            span [ Attributes.class "tabular-nums text-muted-foreground" ] [ text (spellText spell) ]

        AsOf.Finish finishers ->
            Field.finish carsByNumber finishers

        AsOf.PitWindow stops ->
            Field.pitWindow carsByNumber stops

        AsOf.Battle { chases, reached } ->
            Html.Lazy.lazy4 Battle.view compare cars chases reached

        AsOf.FastestLap lap ->
            FastestLap.view lap


{-| The count beside a headline.
-}
carCount : Int -> String
carCount n =
    if n == 1 then
        "1 car"

    else
        String.fromInt n ++ " cars"


{-| How long a flag that neutralised the race has held.
-}
spellText : AsOf.Spell -> String
spellText spell =
    case spell of
        AsOf.Lasted span_ ->
            "Lasted " ++ minutesAndSeconds span_

        AsOf.SoFar span_ ->
            minutesAndSeconds span_ ++ " so far"
