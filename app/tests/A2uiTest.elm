module A2uiTest exposing (suite)

import A2ui exposing (Message(..))
import Array
import Dict
import Expect
import Json.Decode as Decode
import Json.Encode as Encode
import Test exposing (Test, describe, test)


suite : Test
suite =
    describe "A2ui"
        [ building
        , children
        ]


component : String -> String -> List ( String, Encode.Value ) -> A2ui.Component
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
        , test "the components a createSurface carries are the surface's first" <|
            \_ ->
                A2ui.surface "s" [ CreateSurface { surfaceId = "s", catalogId = "", components = [ component "root" "Text" [] ] } ]
                    |> Result.map (.components >> Dict.keys)
                    |> Expect.equal (Ok [ "root" ])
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
                    , update [ component "root" "Text" [ ( "text", Encode.string "first" ) ] ]
                    , update [ component "root" "Text" [ ( "text", Encode.string "second" ) ] ]
                    ]
                    |> Result.map (.components >> Dict.get "root" >> Maybe.andThen (.properties >> Dict.get "text") >> Maybe.andThen (Decode.decodeValue Decode.string >> Result.toMaybe))
                    |> Expect.equal (Ok (Just "second"))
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
                A2ui.children (holding (Encode.list identity [ Encode.string "a", Encode.string "b" ])) "children"
                    |> Result.toMaybe
                    |> Expect.equal (Just [ "a", "b" ])
        , test "a template is not a list of ids" <|
            \_ ->
                A2ui.children (holding (Encode.object [ ( "path", Encode.string "/items" ), ( "componentId", Encode.string "row" ) ])) "children"
                    |> Result.toMaybe
                    |> Expect.equal Nothing
        , test "a list holding anything but ids is not one" <|
            \_ ->
                A2ui.children (holding (Encode.list identity [ Encode.string "a", Encode.int 1 ])) "children"
                    |> Result.toMaybe
                    |> Expect.equal Nothing
        ]
