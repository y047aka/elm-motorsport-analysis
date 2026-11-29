module A2uiTest exposing (suite)

import A2ui exposing (Message(..), Value(..))
import Array
import Dict
import Expect
import Test exposing (Test, describe, test)


suite : Test
suite =
    describe "A2ui"
        [ building
        , children
        ]


component : String -> String -> List ( String, Value ) -> A2ui.Component
component id name properties =
    { id = id, component = name, properties = Dict.fromList properties }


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
