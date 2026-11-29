module A2ui exposing
    ( Message(..), Component
    , Value(..)
    , Surface, surface
    , children
    )

{-| The part of [A2UI v1.0](https://a2ui.org/specification/v1.0-a2ui/) this app reads: the messages that create a surface and put components on it, and a surface as they leave it.

Nothing here is the sport's, and nothing here draws: which components exist and what they look like is a catalog's.

What is read is what the backend's `Round.TimelineFeed` writes, and every property it writes is a literal.
A data model, a `@path` binding, a template, an `@call` and `deleteSurface` are not read, and a surface that uses one is refused rather than read as if it did not: the messages that carry them fail in `A2ui.Decode`, and a binding or a template reads as the literal object it is, which no catalog property takes.

@docs Message, Component
@docs Value
@docs Surface, surface
@docs children

-}

import Array exposing (Array)
import Dict exposing (Dict)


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
