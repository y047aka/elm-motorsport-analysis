module Classes exposing (main)

{-| Writes `data/wec/classes.json` out as `Generated.Wec.Class`: every class grid, and the stretch of seasons each one covers.

The file arrives as the flags: `elm-codegen run --flags-from`.

Only the table is written; the lookup is `Motorsport.Class`'s `gridForSeason`, written by hand. What this generator guarantees is the shape -- the seasons two grids cover never touch, and only the newest grid is open at its end, so a season resolves to one grid or to nothing.

-}

import Char
import Dict exposing (Dict)
import Elm exposing (Expression)
import Elm.Annotation as Type
import Gen.CodeGen.Generate as Generate exposing (Error)
import Json.Decode as Decode exposing (Decoder)


type alias Flags =
    { colors : Dict String String
    , grids : List Grid
    }


type alias Grid =
    { from : Int
    , to : Maybe Int
    , classes : List Class
    }


type alias Class =
    { name : String
    , color : String
    }


main : Program Decode.Value () ()
main =
    Generate.withFeedback <|
        \value ->
            case Decode.decodeValue decoder value of
                Err problem ->
                    Err [ failure "the flags did not decode" (Decode.errorToString problem) ]

                Ok flags ->
                    case problems flags of
                        [] ->
                            Ok { info = [], files = [ file flags ] }

                        found ->
                            Err found


decoder : Decoder Flags
decoder =
    Decode.map2 Flags
        (Decode.field "colors" (Decode.dict Decode.string))
        (Decode.field "grids" (Decode.list gridDecoder))


gridDecoder : Decoder Grid
gridDecoder =
    Decode.map3 Grid
        (Decode.field "from" Decode.int)
        (Decode.field "to" (Decode.nullable Decode.int))
        (Decode.field "classes" (Decode.list classDecoder))


classDecoder : Decoder Class
classDecoder =
    Decode.map2 Class
        (Decode.field "name" Decode.string)
        (Decode.field "color" Decode.string)


failure : String -> String -> Error
failure title description =
    { title = title, description = description }



-- CHECKS


{-| Everything wrong with the table, so one run reports all of it.
-}
problems : Flags -> List Error
problems flags =
    List.concat
        [ if Dict.isEmpty flags.colors then
            [ failure "colors" "lists no place" ]

          else
            []
        , if List.isEmpty flags.grids then
            [ failure "grids" "lists no grid" ]

          else
            []
        , List.concatMap (gridProblems flags) flags.grids
        , seasonProblems flags.grids
        ]


gridProblems : Flags -> Grid -> List Error
gridProblems flags grid =
    List.concat
        [ if grid.from <= 0 then
            [ failure (seasons grid) "from: is no year" ]

          else
            []
        , case grid.to of
            Just top ->
                if top < grid.from then
                    [ failure (seasons grid) ("to: " ++ String.fromInt top ++ " is before its own `from`") ]

                else
                    []

            Nothing ->
                []
        , if List.isEmpty grid.classes then
            [ failure (seasons grid) "lists no classes" ]

          else
            []
        , List.concatMap (classProblems flags grid) grid.classes
        , duplicateClasses grid
        ]


classProblems : Flags -> Grid -> Class -> List Error
classProblems flags grid class =
    List.concat
        [ if String.isEmpty (String.trim class.name) then
            [ failure (seasons grid) "names a class by the empty string" ]

          else
            []
        , if Dict.member class.color flags.colors then
            []

          else
            [ failure (seasons grid) ("`" ++ class.name ++ "` is drawn `" ++ class.color ++ "`, which `colors` has no place of.") ]
        ]


duplicateClasses : Grid -> List Error
duplicateClasses grid =
    grid.classes
        |> List.map .name
        |> duplicates
        |> List.map (\name -> failure (seasons grid) ("lists `" ++ name ++ "` twice, which `Class.fromString` has no way to answer"))


{-| The seasons the grids cover: ascending, never touching, and open at the end
only at the newest. An open-ended grid in the middle would swallow every season
above it, and two grids covering one season would settle which colors the cars
are drawn in by the order of the file.
-}
seasonProblems : List Grid -> List Error
seasonProblems grids =
    let
        newer a b =
            case a.to of
                Nothing ->
                    [ failure (seasons b) "is on or after a grid open at its end, which is the newest one's own" ]

                Just top ->
                    if b.from <= top then
                        [ failure (seasons b) ("starts at " ++ String.fromInt b.from ++ ", inside " ++ seasons a) ]

                    else
                        []
    in
    List.map2 newer (List.take (List.length grids - 1) grids) (List.drop 1 grids)
        |> List.concatMap identity


duplicates : List String -> List String
duplicates names =
    names
        |> List.foldl
            (\name ( seen, twice ) ->
                if List.member name seen then
                    ( seen, name :: twice )

                else
                    ( name :: seen, twice )
            )
            ( [], [] )
        |> Tuple.second
        |> List.foldr
            (\name kept ->
                if List.member name kept then
                    kept

                else
                    name :: kept
            )
            []


seasons : Grid -> String
seasons grid =
    String.fromInt grid.from ++ "-" ++ Maybe.withDefault "…" (Maybe.map String.fromInt grid.to)



-- MODULE


file : Flags -> Elm.File
file flags =
    Elm.fileWith [ "Generated", "Wec", "Class" ]
        { docs =
            "Generated by `app/codegen/Classes.elm` from `data/wec/classes.json`. Do not edit: every command that builds the app writes it again from that file."
        , aliases = []
        }
        [ Elm.declaration "grids" (table flags) |> Elm.expose ]


table : Flags -> Expression
table flags =
    Elm.list (List.map (entry flags.colors) flags.grids)
        |> Elm.withType gridListType


entry : Dict String String -> Grid -> Expression
entry colors grid =
    Elm.record
        [ ( "from", Elm.int grid.from )
        , ( "to", Elm.maybe (Maybe.map Elm.int grid.to) )
        , ( "grid", classes colors grid.classes )
        ]


classes : Dict String String -> List Class -> Expression
classes colors classList =
    Elm.list (List.map (classEntry colors) classList)
        |> Elm.withType gridType


classEntry : Dict String String -> Class -> Expression
classEntry colors class =
    Elm.record
        [ ( "name", Elm.string class.name )
        , ( "color", Elm.string (Dict.get class.color colors |> Maybe.withDefault class.color) )
        ]


gridListType : Type.Annotation
gridListType =
    Type.list (Type.record [ ( "from", Type.int ), ( "to", Type.maybe Type.int ), ( "grid", gridType ) ])


gridType : Type.Annotation
gridType =
    Type.named [ "Motorsport", "Class" ] "Grid"
