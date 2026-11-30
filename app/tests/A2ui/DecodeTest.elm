module A2ui.DecodeTest exposing (suite)

import A2ui exposing (Message(..))
import A2ui.Decode
import Dict
import Expect
import Json.Decode as Decode
import Json.Encode as Encode
import Test exposing (Test, describe, test)


suite : Test
suite =
    describe "A2ui.Decode"
        [ wire
        , refused
        ]


decoded : String -> Maybe Message
decoded =
    Decode.decodeString A2ui.Decode.decoder >> Result.toMaybe


{-| Each component's properties printed back, since JSON values are compared as the text they print as.
-}
componentsOf : Maybe Message -> List ( String, String, List ( String, String ) )
componentsOf message =
    case message of
        Just (CreateSurface m) ->
            List.map (\c -> ( c.id, c.component, Dict.toList c.properties |> List.map (Tuple.mapSecond (Encode.encode 0)) )) m.components

        Just (UpdateComponents m) ->
            List.map (\c -> ( c.id, c.component, Dict.toList c.properties |> List.map (Tuple.mapSecond (Encode.encode 0)) )) m.components

        Nothing ->
            []


wire : Test
wire =
    describe "the wire"
        [ test "a component's properties sit beside its id, as v1.0 lays it flat" <|
            \_ ->
                """{"version":"1.0","updateComponents":{"surfaceId":"s","components":[{"id":"root","component":"Text","text":"hi"}]}}"""
                    |> decoded
                    |> componentsOf
                    |> Expect.equal [ ( "root", "Text", [ ( "text", "\"hi\"" ) ] ) ]
        , test "one createSurface can carry the surface's first components" <|
            \_ ->
                """{"version":"1.0","createSurface":{"surfaceId":"s","catalogId":"urn:test","components":[{"id":"root","component":"Text","text":"hi"}]}}"""
                    |> decoded
                    |> componentsOf
                    |> Expect.equal [ ( "root", "Text", [ ( "text", "\"hi\"" ) ] ) ]
        , test "a surface created without a catalog reads as the empty one" <|
            \_ ->
                """{"version":"1.0","createSurface":{"surfaceId":"s"}}"""
                    |> decoded
                    |> Expect.equal (Just (CreateSurface { surfaceId = "s", catalogId = "", components = [] }))
        ]


{-| What is not read fails to decode, so a surface built from the rest is never mistaken for the one that was sent.
-}
refused : Test
refused =
    let
        refusedAs name json =
            test name <|
                \_ ->
                    decoded json |> Expect.equal Nothing
    in
    describe "what the decoder refuses"
        [ refusedAs "another version" """{"version":"v0.9","createSurface":{"surfaceId":"s"}}"""
        , refusedAs "a message carrying two" """{"version":"1.0","updateComponents":{"surfaceId":"s","components":[]},"createSurface":{"surfaceId":"t"}}"""
        , refusedAs "an optional field of the wrong shape" """{"version":"1.0","createSurface":{"surfaceId":"s","catalogId":7}}"""
        , refusedAs "updateDataModel" """{"version":"1.0","updateDataModel":{"surfaceId":"s","path":"/a","value":1}}"""
        , refusedAs "deleteSurface" """{"version":"1.0","deleteSurface":{"surfaceId":"s"}}"""
        , refusedAs "a createSurface carrying a data model" """{"version":"1.0","createSurface":{"surfaceId":"s","dataModel":{"a":1}}}"""
        ]
