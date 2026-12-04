module View.TimelineColumn.Parts exposing (badge, driverName, driverNamed, lapName, minutesAndSeconds, shortName)

{-| What the timeline's posts are drawn from whatever they are about: a car's badge, a driver's
name as the feed spells it, and a lap and a span of time as the posts write them.
-}

import Html exposing (Html, span, text)
import Html.Attributes as Attributes
import Motorsport.Driver as Driver exposing (Driver)
import Motorsport.Duration as Duration exposing (Duration)
import Motorsport.Race.Car exposing (Car)
import PersonName.Parse exposing (fromUppercasedSurname)
import View.CarNumberBadge as CarNumberBadge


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


{-| A name the feed spelled with no surname in it is drawn as it was spelled.
-}
shortName : String -> String
shortName name =
    Maybe.withDefault name (Maybe.map Driver.initialsAndSurname (driverNamed name))


driverName : String -> Html msg
driverName name =
    text (shortName name)


driverNamed : String -> Maybe Driver
driverNamed =
    fromUppercasedSurname >> Maybe.map Driver.fromName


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
