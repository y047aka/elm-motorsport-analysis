module A2ui.Decode exposing (decoder)

{-| The read of an `A2ui.Message` out of the JSON one line of the wire holds.

@docs decoder

-}

import A2ui exposing (Component, Message(..), Value(..))
import Dict
import Json.Decode as Decode exposing (Decoder)


version : String
version =
    "1.0"


{-| A message of another version, carrying no message `A2ui` reads, or carrying more than one, fails rather than being skipped: a surface built without it would be a different surface.
`updateDataModel`, `deleteSurface` and a `createSurface` carrying a `dataModel` are among those it reads none of.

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
    optionalField "dataModel" Decode.value
        |> Decode.andThen
            (\dataModel ->
                case dataModel of
                    Just _ ->
                        Decode.fail "createSurface carries a data model, which this app reads none of"

                    Nothing ->
                        Decode.map3 (\s c cs -> CreateSurface { surfaceId = s, catalogId = c, components = cs })
                            (Decode.field "surfaceId" Decode.string)
                            (optionalField "catalogId" Decode.string |> Decode.map (Maybe.withDefault ""))
                            (optionalField "components" (Decode.list componentDecoder) |> Decode.map (Maybe.withDefault []))
            )


{-| A field that may be absent; one that is there and of the wrong shape fails, where `Decode.maybe` would read it as absent.
-}
optionalField : String -> Decoder a -> Decoder (Maybe a)
optionalField name fieldDecoder =
    Decode.keyValuePairs Decode.value
        |> Decode.andThen
            (\fields ->
                if List.any (Tuple.first >> (==) name) fields then
                    Decode.field name fieldDecoder |> Decode.map Just

                else
                    Decode.succeed Nothing
            )


componentDecoder : Decoder Component
componentDecoder =
    Decode.map3 Component
        (Decode.field "id" Decode.string)
        (Decode.field "component" Decode.string)
        (Decode.dict valueDecoder
            |> Decode.map (Dict.remove "id" >> Dict.remove "component")
        )


valueDecoder : Decoder Value
valueDecoder =
    Decode.oneOf
        [ Decode.null JNull
        , Decode.map JBool Decode.bool
        , Decode.map JNumber Decode.float
        , Decode.map JString Decode.string
        , Decode.map JArray (Decode.array (Decode.lazy (\_ -> valueDecoder)))
        , Decode.map JObject (Decode.dict (Decode.lazy (\_ -> valueDecoder)))
        ]
