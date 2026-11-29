module A2uiTest exposing (suite)

import A2ui exposing (Message(..), Value(..))
import Array
import Dict
import Expect
import Json.Decode as Decode
import Test exposing (Test, describe, test)


suite : Test
suite =
    describe "A2ui"
        [ wire
        , refused
        , building
        , children
        ]


component : String -> String -> List ( String, Value ) -> A2ui.Component
component id name properties =
    { id = id, component = name, properties = Dict.fromList properties }


decoded : String -> Maybe Message
decoded =
    Decode.decodeString A2ui.decoder >> Result.toMaybe


componentsOf : Maybe Message -> List ( String, String, List ( String, Value ) )
componentsOf message =
    case message of
        Just (CreateSurface m) ->
            List.map (\c -> ( c.id, c.component, Dict.toList c.properties )) m.components

        Just (UpdateComponents m) ->
            List.map (\c -> ( c.id, c.component, Dict.toList c.properties )) m.components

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
                    |> Expect.equal [ ( "root", "Text", [ ( "text", JString "hi" ) ] ) ]
        , test "one createSurface can carry the surface's first components" <|
            \_ ->
                """{"version":"1.0","createSurface":{"surfaceId":"s","catalogId":"urn:test","components":[{"id":"root","component":"Text","text":"hi"}]}}"""
                    |> decoded
                    |> componentsOf
                    |> Expect.equal [ ( "root", "Text", [ ( "text", JString "hi" ) ] ) ]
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


building : Test
building =
    let
        create =
            CreateSurface { surfaceId = "s", catalogId = "", components = [] }

        update components =
            UpdateComponents { surfaceId = "s", components = components }
    in
    describe "A2ui.surface"
        [ test "an update before the surface is created is an error" <|
            \_ ->
                A2ui.surface "s" [ update [ component "root" "Text" [] ] ]
                    |> Result.toMaybe
                    |> Expect.equal Nothing
        , test "a surface created twice is an error" <|
            \_ ->
                A2ui.surface "s" [ create, update [ component "root" "Text" [] ], create ]
                    |> Result.toMaybe
                    |> Expect.equal Nothing
        , test "a surface with no root is an error" <|
            \_ ->
                A2ui.surface "s" [ create ]
                    |> Result.toMaybe
                    |> Expect.equal Nothing
        , test "another surface's messages are passed over" <|
            \_ ->
                A2ui.surface "s"
                    [ create
                    , UpdateComponents { surfaceId = "other", components = [ component "stray" "Text" [] ] }
                    , update [ component "root" "Text" [] ]
                    ]
                    |> Result.map (.components >> Dict.keys)
                    |> Expect.equal (Ok [ "root" ])
        , test "a later update replaces a component of the same id" <|
            \_ ->
                A2ui.surface "s"
                    [ create
                    , update [ component "root" "Text" [ ( "text", JString "first" ) ] ]
                    , update [ component "root" "Text" [ ( "text", JString "second" ) ] ]
                    ]
                    |> Result.map (.components >> Dict.get "root" >> Maybe.andThen (.properties >> Dict.get "text"))
                    |> Expect.equal (Ok (Just (JString "second")))
        ]


children : Test
children =
    let
        holding value =
            component "c" "Row" [ ( "children", value ) ]
    in
    describe "A2ui.children"
        [ test "a list of ids, in order" <|
            \_ ->
                A2ui.children (holding (JArray (Array.fromList [ JString "a", JString "b" ]))) "children"
                    |> Expect.equal (Just [ "a", "b" ])
        , test "a template is not a list of ids" <|
            \_ ->
                A2ui.children (holding (JObject (Dict.fromList [ ( "path", JString "/items" ), ( "componentId", JString "row" ) ]))) "children"
                    |> Expect.equal Nothing
        , test "a list holding anything but ids is not one" <|
            \_ ->
                A2ui.children (holding (JArray (Array.fromList [ JString "a", JNumber 1 ]))) "children"
                    |> Expect.equal Nothing
        ]
