module Route exposing (Route(..), fromUrl, toString, href, defaultSeries)

{-| Client-side routing.

@docs Route, fromUrl, toString, href, defaultSeries

-}

import Generated.Calendar.Wec
import Html
import Html.Attributes
import Url exposing (Url)
import Url.Parser as Parser exposing ((</>), Parser, string, top)


{-| The first segment is the series, and only the one the app was compiled with is a route.
-}
type Route
    = Index
    | Event { series : String, season : String, event : String }


parser : Parser (Route -> a) a
parser =
    Parser.oneOf
        [ Parser.map Index top
        , Parser.map (\season event -> Event { series = defaultSeries, season = season, event = event })
            (Parser.s defaultSeries </> string </> string)
        ]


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
