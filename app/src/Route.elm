module Route exposing (Route(..), fromUrl, toString, href)

{-| Client-side routing.

@docs Route, fromUrl, toString, href

-}

import Generated.Calendar.Wec
import Html
import Html.Attributes
import Url exposing (Url)
import Url.Parser as Parser exposing ((</>), Parser, string, top)


{-| The first segment is the series, and only the one the app was compiled with is a route, so a route carries none of its own.
-}
type Route
    = Index
    | Event { season : String, event : String }


parser : Parser (Route -> a) a
parser =
    Parser.oneOf
        [ Parser.map Index top
        , Parser.map (\season event -> Event { season = season, event = event })
            (Parser.s Generated.Calendar.Wec.series </> string </> string)
        ]


fromUrl : Url -> Maybe Route
fromUrl =
    Parser.parse parser


toString : Route -> String
toString route =
    case route of
        Index ->
            "/"

        Event { season, event } ->
            "/" ++ Generated.Calendar.Wec.series ++ "/" ++ season ++ "/" ++ event


href : Route -> Html.Attribute msg
href route =
    Html.Attributes.href (toString route)
