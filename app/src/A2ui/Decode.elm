module A2ui.Decode exposing (decoder)

{-| The read of an `A2ui.Message` out of the JSON one line of the wire holds.

@docs decoder

-}

import A2ui exposing (Component, Message(..))
import Dict
import Json.Decode as Decode exposing (Decoder)
import Json.Decode.Extra exposing (optionalField)


version : String
version =
    "1.0"


{-| A message of another version, carrying no message `A2ui` reads, or carrying more than one, fails rather than being skipped: a surface built without it would be a different surface.
`updateDataModel`, `deleteSurface` and a `createSurface` carrying `components` or a `dataModel` are among those it reads none of.

`catalogId` is optional in v1.0; a surface created without one reads as `""`, which no catalog here answers to.

-}
decoder : Decoder Message
decoder =
    Decode.map2 Tuple.pair
        (Decode.field "version" Decode.string)
        (Decode.keyValuePairs Decode.value |> Decode.map List.length)
        |> Decode.andThen
            (\( v, keys ) ->
                if v /= version then
                    Decode.fail ("A2UI version " ++ v ++ " is not " ++ version)

                else if keys /= 2 then
                    Decode.fail "a message carries exactly one of createSurface and updateComponents"

                else
                    Decode.oneOf
                        [ Decode.field "createSurface" createSurfaceDecoder
                        , Decode.field "updateComponents" <|
                            Decode.map2 (\s cs -> UpdateComponents { surfaceId = s, components = cs })
                                (Decode.field "surfaceId" Decode.string)
                                (Decode.field "components" (Decode.list componentDecoder))
                        , Decode.fail "the message is neither createSurface nor updateComponents"
                        ]
            )


createSurfaceDecoder : Decoder Message
createSurfaceDecoder =
    Decode.map2 Tuple.pair
        (optionalField "dataModel" Decode.value)
        (optionalField "components" Decode.value)
        |> Decode.andThen
            (\carried ->
                case carried of
                    ( Nothing, Nothing ) ->
                        Decode.map2 (\s c -> CreateSurface { surfaceId = s, catalogId = c })
                            (Decode.field "surfaceId" Decode.string)
                            (optionalField "catalogId" Decode.string |> Decode.map (Maybe.withDefault ""))

                    _ ->
                        Decode.fail "createSurface carries components or a data model, which this app reads off no message but updateComponents"
            )


componentDecoder : Decoder Component
componentDecoder =
    Decode.map3 Component
        (Decode.field "id" Decode.string)
        (Decode.field "component" Decode.string)
        (Decode.dict Decode.value
            |> Decode.map (Dict.remove "id" >> Dict.remove "component")
        )
