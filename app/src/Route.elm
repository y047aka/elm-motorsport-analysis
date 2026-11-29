module Route exposing (Route(..), fromUrl, toString, href, seriesFromUrl, defaultSeries)

{-| Client-side routing.

@docs Route, fromUrl, toString, href, seriesFromUrl

-}

import Html
import Html.Attributes
import Url exposing (Url)
import Url.Parser as Parser exposing ((</>), Parser, s, string, top)


{-| The first segment is the series, which the parser takes as any word rather
than knowing the ones that exist -- the same rule the server routes by, and
the calendar the word names answers for the rest.
-}
type Route
    = Index
    | Event { series : String, season : String, event : String }


parser : Parser (Route -> a) a
parser =
    Parser.oneOf
        [ Parser.map Index top
        , Parser.map (\series season event -> Event { series = series, season = season, event = event })
            (string </> string </> string)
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


{-| The top page carries no series in its URL and shows the one series there
is.
-}
defaultSeries : String
defaultSeries =
    "wec"


{-| The series the app opens on: the route's own word where the URL carries
one, the default where it does not.
-}
seriesFromUrl : Url -> String
seriesFromUrl url =
    case fromUrl url of
        Just (Event { series }) ->
            series

        _ ->
            defaultSeries
