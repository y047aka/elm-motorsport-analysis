module Route exposing (Route(..), fromUrl, toString, href, defaultSeries)

{-| Client-side routing.

@docs Route, fromUrl, toString, href, defaultSeries

-}

import Generated.Calendar.Wec
import Html
import Html.Attributes
import Url exposing (Url)
import Url.Parser as Parser exposing ((</>), Parser, string, top)


{-| The first segment is the series, and only one the app holds a calendar for is a route.
-}
type Route
    = Index
    | Event { series : String, season : String, event : String }


parser : Parser (Route -> a) a
parser =
    Parser.oneOf
        [ Parser.map Index top
        , Parser.map (\series season event -> Event { series = series, season = season, event = event })
            (knownSeries </> string </> string)
        ]


knownSeries : Parser (String -> a) a
knownSeries =
    Parser.custom "SERIES"
        (\word ->
            if word == Generated.Calendar.Wec.series then
                Just word

            else
                Nothing
        )


fromUrl : Url -> Maybe Route
fromUrl =
    Parser.parse parser


toString : Route -> String
toString route =
    case route of
        Index ->
            "/"

        Event { series, season, event } ->
            "/" ++ series ++ "/" ++ season ++ "/" ++ event


href : Route -> Html.Attribute msg
href route =
    Html.Attributes.href (toString route)


{-| The one series there is: the calendar's, and the top page's, which carries none in its URL.
-}
defaultSeries : String
defaultSeries =
    Generated.Calendar.Wec.series
