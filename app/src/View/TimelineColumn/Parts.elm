module View.TimelineColumn.Parts exposing (badge, byNumber, lapName, minutesAndSeconds)

{-| What the timeline's posts are drawn from whatever they are about: a car's badge, and a lap
and a span of time as the posts write them. A driver is spelled by `Motorsport.Driver`.
-}

import Dict exposing (Dict)
import Html exposing (Html, span, text)
import Html.Attributes as Attributes
import Motorsport.Duration as Duration exposing (Duration)
import Motorsport.Race.Car exposing (Car)
import View.CarNumberBadge as CarNumberBadge


{-| The field by car number, which is how a post names a car. Where two cars share a number,
the first the field lists is the one named.
-}
byNumber : List Car -> Dict String Car
byNumber cars =
    List.foldr (\car -> Dict.insert car.metadata.carNumber car) Dict.empty cars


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


{-| A lap as a post names it: `Lap 23`.
-}
lapName : Int -> String
lapName lap =
    "Lap " ++ String.fromInt lap


{-| A span of time to the second, with the minutes always written so every row of a window
reads alike: `0:43`, `1:05`. A span past the hour reads as the clock does.
-}
minutesAndSeconds : Duration -> String
minutesAndSeconds ms =
    if ms >= 0 && ms < 60000 then
        "0:" ++ String.padLeft 2 '0' (String.fromInt (ms // 1000))

    else
        Duration.toStringToSeconds ms
