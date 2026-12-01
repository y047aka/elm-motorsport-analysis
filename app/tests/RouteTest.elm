module RouteTest exposing (suite)

import Expect
import Route
import Test exposing (Test, describe, test)
import Url exposing (Url)


url : String -> Url
url path =
    { protocol = Url.Http
    , host = "localhost"
    , port_ = Nothing
    , path = path
    , query = Nothing
    , fragment = Nothing
    }


suite : Test
suite =
    describe "Route"
        [ test "the series is the calendar's, and no other word is a route" <|
            \_ ->
                [ Route.fromUrl (url "/wec/2025/spa_6h")
                , Route.fromUrl (url "/f1/2025/melbourne_gp")
                , Route.fromUrl (url "/WEC/2025/spa_6h")
                ]
                    |> Expect.equal
                        [ Just (Route.Event { series = "wec", season = "2025", event = "spa_6h" })
                        , Nothing
                        , Nothing
                        ]
        , test "the top page is the top page" <|
            \_ ->
                Route.fromUrl (url "/")
                    |> Expect.equal (Just Route.Index)
        , test "half a round is no route" <|
            \_ ->
                Route.fromUrl (url "/wec/2025")
                    |> Expect.equal Nothing
        , test "the link the app writes is the link the parser reads" <|
            \_ ->
                let
                    route =
                        Route.Event { series = "wec", season = "2025", event = "le_mans_24h" }
                in
                route
                    |> Route.toString
                    |> url
                    |> Route.fromUrl
                    |> Expect.equal (Just route)
        ]
