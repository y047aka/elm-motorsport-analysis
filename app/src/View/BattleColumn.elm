module View.BattleColumn exposing (view)

{-| The battles of the whole field as a column of the strip: every run of class-mates within the threshold of the one ahead, the closest first.

A class's column says how its cars stand; this says where, across the classes, a place is being fought for now.
A row picks the car it names, as a row of a class's column does.

Under each car's gap stands which way it has been going over the last laps, and, where it has been closing, how soon the car would be on the one ahead were it to keep closing so.

@docs view

-}

import Html exposing (Html, button, div, text)
import Html.Attributes exposing (attribute, class, selected, style, title, value)
import Html.Events exposing (on, onClick)
import Html.Keyed as Keyed
import Json.Decode as Decode
import Motorsport.Analysis.Battles as Battles exposing (Battle, Duel, Trend(..))
import Motorsport.Class as Class
import Motorsport.Driver as Driver
import Motorsport.Duration as Duration exposing (Duration)
import Motorsport.Gap as Gap
import Motorsport.LapRange exposing (LapRange)
import Motorsport.Race.Car exposing (CarNumber)
import Motorsport.Race.LapHistory exposing (LapHistory)
import Motorsport.Race.Snapshot as Snapshot exposing (CarAt, Snapshot)
import Motorsport.Simulation.Pace.Catch as Catch
import NonEmpty exposing (NonEmpty(..))
import UI.Shadcn.Card as Card
import View.CarDetail.Header as Header
import View.CarNumberBadge as CarNumberBadge
import View.ClassMark as ClassMark


{-| What the column is given, as a class's column is: `onSelect` and `onReveal` are held as they are handed over, so pass message constructors.
-}
type alias Config msg =
    { onSelect : CarNumber -> msg
    , onReveal : CarNumber -> msg
    , withColumns : List CarNumber
    , threshold : Duration
    , onThreshold : Duration -> msg
    , onClose : Maybe msg
    , grip : Maybe (Html msg)
    }


{-| The visual tests locate the column by `data-battle-column`.
-}
view : Config msg -> Snapshot -> Html msg
view config snapshot =
    let
        battles =
            Battles.within config.threshold snapshot

        history =
            Snapshot.lapHistory snapshot
    in
    Card.card
        [ attribute "data-battle-column" "" ]
        [ div [ class "flex-1 min-h-0 grid grid-rows-[minmax(0,1fr)]" ]
            [ Card.content []
                [ div [ class "h-full min-h-0 grid grid-rows-[auto_minmax(0,1fr)] gap-y-1.5" ]
                    [ head config battles
                    , case battles of
                        [] ->
                            div [ class "text-[11px] text-muted-foreground" ]
                                [ text ("No class-mates within " ++ Duration.toStringToTenths config.threshold ++ "s of each other.") ]

                        _ ->
                            Keyed.node "div"
                                [ class "min-h-0 overflow-y-auto grid auto-rows-min content-start gap-y-2"
                                , attribute "data-battle-rows" ""
                                ]
                                (List.map (battleView config history) battles)
                    ]
                ]
            ]
        ]


head : Config msg -> List Battle -> Html msg
head config battles =
    div [ class "flex items-center gap-x-2" ]
        [ div [ class "text-xs font-semibold tracking-tight" ] [ text "Battles" ]
        , div [ class "ms-auto text-[10px] text-muted-foreground tabular-nums whitespace-nowrap" ]
            [ text (String.fromInt (List.length battles)) ]
        , thresholdChoice config
        , div [ class "flex items-start gap-x-1" ]
            (List.filterMap identity [ config.grip, Maybe.map Header.closeButton config.onClose ])
        ]


{-| The gaps a reader can call a battle, the one a round opens with in the middle.
-}
thresholds : List Duration
thresholds =
    [ 500, 1000, 2000 ]


thresholdChoice : Config msg -> Html msg
thresholdChoice config =
    Html.select
        [ class "shrink-0 rounded-md border border-border bg-transparent px-1 py-px text-[10px] text-muted-foreground"
        , attribute "aria-label" "Gap that counts as a battle"
        , on "change"
            (Decode.at [ "target", "value" ] Decode.string
                |> Decode.andThen
                    (\word ->
                        case String.toInt word of
                            Just threshold ->
                                Decode.succeed (config.onThreshold threshold)

                            Nothing ->
                                Decode.fail ("no threshold reads " ++ word)
                    )
            )
        ]
        (List.map
            (\threshold ->
                Html.option
                    [ value (String.fromInt threshold)
                    , selected (threshold == config.threshold)
                    ]
                    [ text ("≤ " ++ Duration.toStringToTenths threshold ++ "s") ]
            )
            thresholds
        )


{-| One battle: its class, then its cars from the front, each but the first with the gap to the one ahead of it.

Keyed by the car at its head, which no other battle can hold.

-}
battleView : Config msg -> LapHistory -> Battle -> ( String, Html msg )
battleView config history battle =
    let
        (NonEmpty first rest) =
            battle.duels
    in
    ( first.ahead.metadata.carNumber
    , div [ class "grid gap-y-px rounded-md border border-border p-1" ]
        (ClassMark.name battle.class
            :: row config first.ahead Nothing
            :: List.map (\duel -> row config duel.behind (Just ( duel, Battles.trend (recentLaps duel.behind) history duel ))) (first :: rest)
        )
    )


{-| The laps a trend is read over: the last five the car behind has finished, which is the stretch `Simulation.Pace.Catch`'s figures were measured on.
-}
recentLaps : CarAt -> LapRange
recentLaps behind =
    { first = max 1 (behind.standing.lapsCompleted - 4)
    , last = behind.standing.lapsCompleted
    }


row : Config msg -> CarAt -> Maybe ( Duel, Maybe Trend ) -> Html msg
row config item chasing =
    button
        (rowButton config item ++ [ class rowClass ])
        [ div [ class "col-start-1 row-span-2 self-center text-[10px] tabular-nums text-right text-muted-foreground" ]
            [ text (String.fromInt item.standing.positionInClass) ]
        , div [ class "col-start-2 row-span-2 self-center" ] [ CarNumberBadge.viewCompact item.metadata ]
        , div [ class "col-start-3 min-w-0 truncate ps-1.5 text-[11px] font-semibold leading-[18px] tracking-tight" ]
            [ text (Driver.initialsAndSurname item.currentDriver) ]
        , div [ class "col-start-4 justify-self-end text-[10px] leading-[18px] tabular-nums whitespace-nowrap" ]
            [ text (chasing |> Maybe.map (Tuple.first >> .gap >> Gap.seconds >> Gap.toString) |> Maybe.withDefault "") ]
        , div [ class "col-start-3 row-start-2 min-w-0 truncate ps-1.5 text-[11px] leading-[18px] text-muted-foreground" ]
            [ text item.metadata.team ]
        , trendView (Maybe.andThen Tuple.second chasing)
        , catchView chasing
        ]


{-| Which way the gap has been going, in the colours a lap's change wears: green where it came down.
-}
trendView : Maybe Trend -> Html msg
trendView trend =
    let
        ( word, colour, note ) =
            case trend of
                Just (Closing perLap) ->
                    ( "▼" ++ Duration.toString perLap, "text-green-500", "Closing by " ++ Duration.toString perLap ++ "s a lap" )

                Just (Opening perLap) ->
                    ( "▲" ++ Duration.toString perLap, "text-red-500", "Opening by " ++ Duration.toString perLap ++ "s a lap" )

                Just Holding ->
                    ( "=", "text-muted-foreground", "Holding" )

                Nothing ->
                    ( "", "", "" )
    in
    div
        [ class ("col-start-4 row-start-2 justify-self-end text-[10px] leading-[18px] tabular-nums whitespace-nowrap " ++ colour)
        , title note
        , attribute "data-battle-trend" ""
        ]
        [ text word ]


catchView : Maybe ( Duel, Maybe Trend ) -> Html msg
catchView chasing =
    let
        laps =
            case chasing of
                Just ( duel, Just (Closing perLap) ) ->
                    Catch.laps { gap = duel.gap, closingPerLap = perLap }

                _ ->
                    Nothing
    in
    div [ class "col-start-5 row-span-2 self-center justify-self-end text-[10px] leading-none tabular-nums whitespace-nowrap text-muted-foreground" ]
        (case laps of
            Just count ->
                [ div [ title ("On the car ahead in " ++ lapsText count ++ " at this rate") ] [ text (lapsText count) ] ]

            Nothing ->
                []
        )


lapsText : Int -> String
lapsText count =
    if count == 1 then
        "1 lap"

    else
        String.fromInt count ++ " laps"


{-| The tracks: the class place and the compact badge, each held two lines; the driver over the team; the gap over its trend; and the laps to a catch.
-}
rowClass : String
rowClass =
    "w-full grid grid-cols-[0.875rem_1.625rem_minmax(0,1fr)_3.375rem_2.75rem] items-start gap-x-[3px] gap-y-[2px] px-0.5 py-[2px] rounded text-left transition-colors cursor-pointer"


{-| A row of a class's column answers a press the same way: a car with no column is picked, and one with a column already is revealed.
-}
rowButton : Config msg -> CarAt -> List (Html.Attribute msg)
rowButton config item =
    let
        carNumber =
            item.metadata.carNumber

        picked =
            List.member carNumber config.withColumns
    in
    [ attribute "aria-label" ("Car #" ++ carNumber ++ " in " ++ Class.toString item.metadata.class)
    , attribute "aria-pressed"
        (if picked then
            "true"

         else
            "false"
        )
    , title (item.metadata.team ++ " · " ++ Driver.initialsAndSurname item.currentDriver)
    ]
        ++ (if picked then
                [ style "background-color"
                    ("color-mix(in oklch, " ++ item.metadata.manufacturer.color ++ " 25%, transparent)")
                , onClick (config.onReveal carNumber)
                ]

            else
                [ onClick (config.onSelect carNumber)
                , class "hover:bg-accent/40"
                ]
           )
