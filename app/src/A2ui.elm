module A2ui exposing
    ( Message(..), Component, decoder
    , Value(..)
    , Surface, surface
    , children
    )

{-| The part of [A2UI v1.0](https://a2ui.org/specification/v1.0-a2ui/) this app reads: the messages that create a surface and put components on it, and a surface as they leave it.

Nothing here is the sport's, and nothing here draws: which components exist and what they look like is a catalog's.

What is read is what the backend's `Round.EventsFeed` writes, and every property it writes is a literal.
A data model, a `@path` binding, a template, an `@call` and `deleteSurface` are not read, and a surface that uses one is refused rather than read as if it did not: `updateDataModel`, `deleteSurface` and a `createSurface` carrying a `dataModel` fail to decode, and a binding or a template reads as the literal object it is, which no catalog property takes.

@docs Message, Component, decoder
@docs Value
@docs Surface, surface
@docs children

-}

import Array exposing (Array)
import Dict exposing (Dict)
import Json.Decode as Decode exposing (Decoder)


{-| `CreateSurface` can carry the surface's first components, which v1.0 lets one message do.
-}
type Message
    = CreateSurface { surfaceId : String, catalogId : String, components : List Component }
    | UpdateComponents { surfaceId : String, components : List Component }


{-| A component as the wire has it: flat, its properties beside `id` and `component`.
-}
type alias Component =
    { id : String
    , component : String
    , properties : Dict String Value
    }


type Value
    = JNull
    | JBool Bool
    | JNumber Float
    | JString String
    | JArray (Array Value)
    | JObject (Dict String Value)



-- THE WIRE


version : String
version =
    "1.0"


{-| A message of another version, carrying no message this module reads, or carrying more than one, fails rather than being skipped: a surface built without it would be a different surface.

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



-- THE SURFACE


{-| A surface as the messages have left it. One component's id is `root`.
-}
type alias Surface =
    { surfaceId : String
    , catalogId : String
    , components : Dict String Component
    }


{-| The surface `surfaceId` names, built by applying the messages in order; the messages for other surfaces are passed over.

A surface updated before it is created, created twice, or left without a `root` is an error.

-}
surface : String -> List Message -> Result String Surface
surface surfaceId messages =
    List.foldl (\message -> Result.andThen (apply surfaceId message)) (Ok Nothing) messages
        |> Result.andThen
            (\built ->
                case built of
                    Nothing ->
                        Err ("no surface " ++ surfaceId)

                    Just s ->
                        if Dict.member "root" s.components then
                            Ok s

                        else
                            Err ("surface " ++ surfaceId ++ " has no root")
            )


apply : String -> Message -> Maybe Surface -> Result String (Maybe Surface)
apply surfaceId message current =
    let
        withComponents components s =
            { s | components = List.foldl (\c -> Dict.insert c.id c) s.components components }
    in
    case message of
        CreateSurface m ->
            if m.surfaceId /= surfaceId then
                Ok current

            else if current /= Nothing then
                Err ("surface " ++ m.surfaceId ++ " was created twice")

            else
                Ok (Just (withComponents m.components { surfaceId = m.surfaceId, catalogId = m.catalogId, components = Dict.empty }))

        UpdateComponents m ->
            if m.surfaceId /= surfaceId then
                Ok current

            else
                case current of
                    Just s ->
                        Ok (Just (withComponents m.components s))

                    Nothing ->
                        Err ("surface " ++ m.surfaceId ++ " was updated before it was created")



-- READING A COMPONENT


{-| A container's children: the ids it lists, in order. A template, or anything but a list of ids, is `Nothing`.
-}
children : Component -> String -> Maybe (List String)
children c name =
    case Dict.get name c.properties of
        Just (JArray ids) ->
            Array.foldr
                (\id acc ->
                    case id of
                        JString string ->
                            Maybe.map ((::) string) acc

                        _ ->
                            Nothing
                )
                (Just [])
                ids

        _ ->
            Nothing
