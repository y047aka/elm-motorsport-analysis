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
        [ test "the series is the word the route opens with, any word" <|
            \_ ->
                Route.fromUrl (url "/f1/2025/melbourne_gp")
                    |> Expect.equal
                        (Just (Route.Event { series = "f1", season = "2025", event = "melbourne_gp" }))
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
        , test "the series the app opens on is the URL's, or the one series there is" <|
            \_ ->
                [ ( "/wec/2025/spa_6h", "wec" )
                , ( "/f1/2025/melbourne_gp", "f1" )
                , ( "/", "wec" )
                ]
                    |> List.map (\( path, expected ) -> Route.seriesFromUrl (url path) == expected )
                    |> Expect.equal [ True, True, True ]
        ]
