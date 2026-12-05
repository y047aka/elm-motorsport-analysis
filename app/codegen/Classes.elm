module Classes exposing (main)

{-| Writes `data/wec/classes.json` out as `Generated.Wec.Class`: every class table, and the stretch of seasons each one covers.

The file arrives as the flags: `elm-codegen run --flags-from`.

Only the table is written; the lookup is `Motorsport.Class`'s `tableForSeason`, written by hand. What this generator guarantees is the shape -- the seasons two tables cover never touch, and only the newest table is open at its end, so a season resolves to one table or to nothing.

-}

import Dict exposing (Dict)
import Elm exposing (Expression)
import Elm.Annotation as Type
import Gen.CodeGen.Generate as Generate exposing (Error)
import Json.Decode as Decode exposing (Decoder)


type alias Flags =
    { colors : Dict String String
    , classTables : List Table
    }


type alias Table =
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
        (Decode.field "classTables" (Decode.list tableDecoder))


tableDecoder : Decoder Table
tableDecoder =
    Decode.map3 Table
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
        , if List.isEmpty flags.classTables then
            [ failure "classTables" "lists no table" ]

          else
            []
        , List.concatMap (tableProblems flags) flags.classTables
        , seasonProblems flags.classTables
        ]


tableProblems : Flags -> Table -> List Error
tableProblems flags table =
    List.concat
        [ if table.from <= 0 then
            [ failure (seasons table) "from: is no year" ]

          else
            []
        , case table.to of
            Just top ->
                if top < table.from then
                    [ failure (seasons table) ("to: " ++ String.fromInt top ++ " is before its own `from`") ]

                else
                    []

            Nothing ->
                []
        , if List.isEmpty table.classes then
            [ failure (seasons table) "lists no classes" ]

          else
            []
        , List.concatMap (classProblems flags table) table.classes
        , duplicateClasses table
        ]


classProblems : Flags -> Table -> Class -> List Error
classProblems flags table class =
    List.concat
        [ if String.isEmpty (String.trim class.name) then
            [ failure (seasons table) "names a class by the empty string" ]

          else
            []
        , if Dict.member class.color flags.colors then
            []

          else
            [ failure (seasons table) ("`" ++ class.name ++ "` is drawn `" ++ class.color ++ "`, which `colors` has no place of.") ]
        ]


duplicateClasses : Table -> List Error
duplicateClasses table =
    table.classes
        |> List.map .name
        |> duplicates
        |> List.map (\name -> failure (seasons table) ("lists `" ++ name ++ "` twice, which `Class.fromString` has no way to answer"))


{-| The seasons the tables cover: ascending, never touching, and open at the end
only at the newest. An open-ended table in the middle would swallow every season
above it, and two tables covering one season would settle which colors the cars
are drawn in by the order of the file.
-}
seasonProblems : List Table -> List Error
seasonProblems tables =
    let
        newer a b =
            case a.to of
                Nothing ->
                    [ failure (seasons b) "is on or after a table open at its end, which is the newest one's own" ]

                Just top ->
                    if b.from <= top then
                        [ failure (seasons b) ("starts at " ++ String.fromInt b.from ++ ", inside " ++ seasons a) ]

                    else
                        []
    in
    List.map2 newer (List.take (List.length tables - 1) tables) (List.drop 1 tables)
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


seasons : Table -> String
seasons table =
    String.fromInt table.from ++ "-" ++ Maybe.withDefault "…" (Maybe.map String.fromInt table.to)



-- MODULE


file : Flags -> Elm.File
file flags =
    Elm.fileWith [ "Generated", "Wec", "Class" ]
        { docs =
            "Generated by `app/codegen/Classes.elm` from `data/wec/classes.json`. Do not edit: every command that builds the app writes it again from that file."
        , aliases = []
        }
        [ Elm.declaration "tables" (write flags) |> Elm.expose ]


write : Flags -> Expression
write flags =
    Elm.list (List.map (entry flags.colors) flags.classTables)
        |> Elm.withType tableListType


entry : Dict String String -> Table -> Expression
entry colors table =
    Elm.record
        [ ( "from", Elm.int table.from )
        , ( "to", Elm.maybe (Maybe.map Elm.int table.to) )
        , ( "table", classes colors table.classes )
        ]


classes : Dict String String -> List Class -> Expression
classes colors classList =
    Elm.list (List.map (classEntry colors) classList)
        |> Elm.withType tableType


classEntry : Dict String String -> Class -> Expression
classEntry colors class =
    Elm.record
        [ ( "name", Elm.string class.name )
        , ( "color", Elm.string (Dict.get class.color colors |> Maybe.withDefault class.color) )
        ]


tableListType : Type.Annotation
tableListType =
    Type.list (Type.record [ ( "from", Type.int ), ( "to", Type.maybe Type.int ), ( "table", tableType ) ])


tableType : Type.Annotation
tableType =
    Type.named [ "Motorsport", "Class" ] "Table"
