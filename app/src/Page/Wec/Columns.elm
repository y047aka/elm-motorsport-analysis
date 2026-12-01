module Page.Wec.Columns exposing
    ( Model, init, update, Msg(..), StripKey(..), keyName, keysOf, resolve, carsIn
    , Placement(..), placements, carrying, isCarried, placementAttributes, gripId, stripId
    , scrollId, width, gap, pitch, slot, xOf, px
    )

{-| The strip of columns: what order they stand in, which one a pointer is
carrying, and where each is drawn while that goes on.

A column belongs to a class, to a car, to the tracker, to the timeline
table, to the battles or to a matchup of cars; `StripKey` is that choice, and the order -- `Columns` -- is a list of
them. Every edit is total.

The names sort into five shelves:

  - `Model`, `init`, `update`, `Msg` -- the strip's state and what moves it.
  - `StripKey`, `keyName` -- who a column is, and the `Html.Keyed` name of one.
  - `keysOf`, `resolve`, `carsIn` -- what order they stand in.
  - `placements`, `carrying`, `isCarried`, `placementAttributes` -- where each
    one is drawn, and whether it is the one under the pointer.
  - `gripId` ... `px` -- the names the page builds DOM out of, and the measures
    the carry arithmetic is done in.

@docs Model, init, update, Msg, StripKey, keyName, keysOf, resolve, carsIn
@docs Placement, placements, carrying, isCarried, placementAttributes, gripId, stripId
@docs scrollId, width, gap, pitch, slot, xOf, px

-}

import Browser.Dom
import Dict exposing (Dict)
import Drag
import Drag.Handle exposing (Place)
import Html
import Html.Attributes as Attributes
import List.Extra
import Motorsport.Class as Class exposing (Class)
import Motorsport.Race.Car exposing (CarNumber)
import Motorsport.Race.Snapshot as Snapshot exposing (CarAt, Snapshot)
import Task


{-| A column of the strip: a class's, a car's, the tracker's, the timeline
table's, the battles' or a matchup's.

A matchup is the cars it was opened with, in the order they were running then,
and stays those cars however the race moves them.

-}
type StripKey
    = Car CarNumber
    | ClassColumn Class
    | Tracker
    | Timeline
    | Battles
    | Matchup (List CarNumber)


keyName : StripKey -> String
keyName key =
    case key of
        Car carNumber ->
            carNumber

        ClassColumn class_ ->
            "class-" ++ Class.toString class_

        Tracker ->
            "tracker"

        Timeline ->
            "timeline"

        Battles ->
            "battles"

        Matchup carNumbers ->
            "matchup-" ++ String.join "-" carNumbers


{-| What a column is called when one is spoken about, which is what the reader
is told when a column moves.
-}
name : StripKey -> String
name key =
    case key of
        Car carNumber ->
            "Car #" ++ carNumber

        ClassColumn class_ ->
            Class.toString class_ ++ " column"

        Tracker ->
            "Tracker"

        Timeline ->
            "Timeline column"

        Battles ->
            "Battle column"

        Matchup carNumbers ->
            "Matchup of " ++ String.join ", " (List.map (\carNumber -> "#" ++ carNumber) carNumbers)


carOfKey : StripKey -> Maybe CarNumber
carOfKey key =
    case key of
        Car carNumber ->
            Just carNumber

        _ ->
            Nothing


{-| The order of the strip: the columns, in the order the reader left them
in. An order nobody has touched is the strip as the round opens it -- one
column per class the field has cars out in, in the order a classification
lists the classes, the tracker's column and then the timeline column behind
them -- which is what `keysOf` reads out of the field; the first open, close
or move writes that opening down as a list. The battle column is not among
them: it stands only where the reader opened it.
-}
type alias Columns =
    List StripKey


keysOf : Snapshot -> Columns -> List StripKey
keysOf snapshot columns =
    case columns of
        [] ->
            List.map ClassColumn (classesOf snapshot)
                ++ [ Tracker, Timeline ]

        keys ->
            keys


{-| The standings mark cars from a snapshot that can be a frame older than
the one being drawn; a car that is gone by then is dropped here, before any
box is drawn for it, so a gap cannot open in the placements.
-}
resolve : Snapshot -> List StripKey -> List StripKey
resolve snapshot =
    List.filter
        (\key ->
            case key of
                Car carNumber ->
                    Snapshot.get carNumber snapshot /= Nothing

                ClassColumn class_ ->
                    Snapshot.inClass class_ snapshot /= []

                Tracker ->
                    True

                Timeline ->
                    True

                Battles ->
                    True

                Matchup carNumbers ->
                    List.length (List.filterMap (\carNumber -> Snapshot.get carNumber snapshot) carNumbers) >= 2
        )


carsIn : Snapshot -> List StripKey -> List CarAt
carsIn snapshot keys =
    List.filterMap carOfKey keys
        |> List.filterMap (\carNumber -> Snapshot.get carNumber snapshot)


{-| The classes the field has cars out in, in the order a classification
lists them -- the opening columns do not change places as the race runs.
-}
classesOf : Snapshot -> List Class
classesOf snapshot =
    Snapshot.toList snapshot
        |> List.map (\carAt -> carAt.metadata.class)
        |> List.foldr
            (\class rest ->
                if List.member class rest then
                    rest

                else
                    class :: rest
            )
            []
        |> List.sortWith Class.compare


{-| There is no ceiling on how many, and each column draws its own charts on
every frame of playback.
-}
open : StripKey -> Snapshot -> Columns -> Columns
open key snapshot columns =
    let
        current =
            keysOf snapshot columns
    in
    if List.member key current then
        current

    else
        current ++ [ key ]


close : StripKey -> Snapshot -> Columns -> Columns
close key snapshot columns =
    case keysOf snapshot columns |> List.filter ((/=) key) of
        [] ->
            columns

        remaining ->
            remaining


{-| Moving takes a key and steps it along.
-}
move : StripKey -> Int -> Snapshot -> Columns -> Columns
move key steps snapshot columns =
    let
        current =
            keysOf snapshot columns

        others =
            List.filter ((/=) key) current
    in
    case List.Extra.elemIndex key current of
        Just index ->
            let
                to =
                    clamp 0 (List.length others) (index + steps)
            in
            if to == index then
                columns

            else
                List.take to others ++ [ key ] ++ List.drop to others

        Nothing ->
            columns


{-| What the reader is told when a column moves.
-}
announcement : StripKey -> List StripKey -> String
announcement key order =
    case List.Extra.elemIndex key order of
        Just index ->
            name key ++ " moved to column " ++ String.fromInt (index + 1) ++ " of " ++ String.fromInt (List.length order)

        Nothing ->
            ""


{-| How far a carry has gone: the pointer's travel and the strip's together,
since the strip can be scrolled under a pointer that holds still.
-}
withScroll : Model -> Float -> Float
withScroll m distance =
    distance + m.stripScroll.to - m.stripScroll.from


columnsCarried : Float -> Int
columnsCarried distance =
    -- Counted in the canonical `pitch`, not the carried column's own
    -- width: widths decide where a place is drawn, not what a carry turns
    -- over.
    round (distance / pitch)


{-| Where a column is drawn, and whether it is the one being carried.
-}
type Placement
    = Resting
    | Carried Float
    | Shifted Float


{-| While one is carried: that one under the pointer, held to the strip, and
each it has passed a column back the other way.

The carried one is clamped to what actually stands on either side of it;
each displaced one moves by the slot its neighbour vacated.

Nothing moves in the DOM until it is let go of. The grip holds the pointer only
while it stays in the document, and the keyed strip moves a column by taking
it out.

-}
placements : (StripKey -> Float) -> Maybe ( StripKey, Float ) -> List StripKey -> List Placement
placements measure underPointer keys =
    let
        slots =
            List.map (measure >> slot) keys

        leftEdge index =
            List.take index slots
                |> List.sum

        slotAt index =
            List.Extra.getAt index slots
                |> Maybe.withDefault pitch
    in
    case underPointer |> Maybe.andThen (\( key, distance ) -> List.Extra.elemIndex key keys |> Maybe.map (\from -> ( from, distance ))) of
        Just ( from, distance ) ->
            let
                last =
                    List.length keys - 1

                to =
                    from + clamp -from (last - from) (columnsCarried distance)
            in
            List.indexedMap
                (\index _ ->
                    if index == from then
                        Carried (clamp (negate (leftEdge from)) (List.drop (from + 1) slots |> List.sum) distance)

                    else if from < index && index <= to then
                        Shifted (negate (slotAt (index - 1)))

                    else if to <= index && index < from then
                        Shifted (slotAt index)

                    else
                        Shifted 0
                )
                keys

        Nothing ->
            List.map (always Resting) keys


{-| The column under the pointer and how far it has gone.
-}
carrying : Model -> Maybe ( StripKey, Float )
carrying m =
    Drag.carrying m.carried
        |> Maybe.map (\carry -> ( carry.location, withScroll m (Drag.travel carry).x ))


isCarried : Placement -> Bool
isCarried placement =
    case placement of
        Carried _ ->
            True

        _ ->
            False


placementAttributes : Placement -> List (Html.Attribute msg)
placementAttributes placement =
    case placement of
        Resting ->
            []

        Carried dx ->
            -- Above the resting columns, which the carry passes: a drag is
            -- drawn over what it goes under.
            [ Attributes.class "relative z-30 rounded-xl bg-background shadow-2xl"
            , Attributes.style "transform" ("translateX(" ++ px dx ++ ")")
            ]

        Shifted dx ->
            [ Attributes.class "transition-transform"
            , Attributes.style "transform" ("translateX(" ++ px dx ++ ")")
            ]


gripId : StripKey -> String
gripId key =
    "column-grip-" ++ keyName key


stripId : String
stripId =
    "column-strip"


{-| The box a car's panel scrolls in. The tracker's column scrolls nothing.
-}
scrollId : CarNumber -> String
scrollId carNumber =
    "column-scroll-" ++ carNumber


{-| The strip's state: the order, the one pointer carrying, how far down each
car's panel was scrolled, and what to say when a column moved.

`stripScroll` is how far the strip had scrolled under the pointer, and what a
carry measures its travel against. It keeps the last carry's reading between
carries; only a carry is ever measured with it.

The order stands while a carry goes on: nothing is written until the column is
let go of.

-}
type alias Model =
    { order : Columns
    , carried : Drag.State StripKey
    , stripScroll : { from : Float, to : Float }
    , scrolls : Dict CarNumber Float
    , announcement : String
    }


init : Model
init =
    { order = []
    , carried = Drag.init
    , stripScroll = { from = 0, to = 0 }
    , scrolls = Dict.empty
    , announcement = ""
    }


type Msg
    = Open StripKey
    | Close StripKey
    | Grab StripKey Place
    | Move Place
    | Drop Place
    | Cancel Int
    | StripScrolledFrom Float
    | StripScrolled Float
    | Step StripKey Int
    | PanelScrolled CarNumber Float
    | Settled


{-| The field is given per call, not kept: the panels' scroll positions are
put back once the moved column has been drawn in its new place -- the grip's
focus first, since focusing scrolls the grip into view and that scrolls the
panel too.

A frame with no round leaves the order where it was; the pointer is still
answered to.

-}
update : Maybe Snapshot -> Msg -> Model -> ( Model, Cmd Msg )
update field msg m =
    case msg of
        Open key ->
            openColumn key field m

        Close key ->
            edit field m (close key)
                |> Tuple.mapFirst
                    (\after ->
                        { after
                            | scrolls =
                                carOfKey key
                                    |> Maybe.map (\carNumber -> Dict.remove carNumber m.scrolls)
                                    |> Maybe.withDefault m.scrolls
                        }
                    )

        Grab key place ->
            grab key place m

        Move place ->
            let
                ( carried, _ ) =
                    Drag.update (Drag.Move place) m.carried
            in
            ( { m | carried = carried }, Cmd.none )

        Drop place ->
            release field place m

        Cancel pointerId ->
            let
                ( carried, _ ) =
                    Drag.update (Drag.Cancel pointerId) m.carried
            in
            ( { m | carried = carried }, Cmd.none )

        StripScrolledFrom left ->
            ( { m | stripScroll = { from = left, to = left } }, Cmd.none )

        StripScrolled left ->
            ( { m | stripScroll = { from = m.stripScroll.from, to = left } }, Cmd.none )

        Step key steps ->
            stepBy field key steps m

        PanelScrolled carNumber top ->
            ( { m | scrolls = Dict.insert carNumber top m.scrolls }, Cmd.none )

        Settled ->
            ( m, Cmd.none )


{-| A column the reader called for, and the strip scrolled as far as it takes to
show it -- a column joins at the strip's end, which may be past the right edge.
-}
openColumn : StripKey -> Maybe Snapshot -> Model -> ( Model, Cmd Msg )
openColumn key field m =
    case field of
        Nothing ->
            ( m, Cmd.none )

        Just round ->
            let
                order =
                    open key round m.order

                keys =
                    keysOf round order
            in
            case List.Extra.elemIndex key keys of
                Just index ->
                    ( { m | order = order }, reveal keys index )

                Nothing ->
                    ( { m | order = order }, Cmd.none )


{-| Scroll the strip to the column at this index, and no further than it takes:
what the reader had in sight stays in sight, and `left` is the most that is worth
scrolling -- past it the column's own edge leaves the page.
-}
reveal : List StripKey -> Int -> Cmd Msg
reveal keys index =
    case List.Extra.getAt index keys of
        Nothing ->
            Cmd.none

        Just _ ->
            let
                left =
                    xOf (always width) keys index

                right =
                    left + slot width
            in
            Browser.Dom.getViewportOf stripId
                |> Task.andThen
                    (\{ viewport } ->
                        Browser.Dom.setViewportOf stripId (clamp 0 left (max viewport.x (right - viewport.width))) 0
                    )
                |> Task.attempt (\_ -> Settled)


grab : StripKey -> Place -> Model -> ( Model, Cmd Msg )
grab key place m =
    case Drag.update (Drag.Grab key place) m.carried of
        ( carried, Drag.Began _ ) ->
            ( { m | carried = carried, stripScroll = { from = 0, to = 0 } }
            , Browser.Dom.getViewportOf stripId
                |> Task.attempt (Result.map (.viewport >> .x >> StripScrolledFrom) >> Result.withDefault Settled)
            )

        _ ->
            ( m, Cmd.none )


release : Maybe Snapshot -> Place -> Model -> ( Model, Cmd Msg )
release field place m =
    case Drag.update (Drag.Drop place) m.carried of
        ( carried, Drag.Ended done ) ->
            let
                after =
                    { m | carried = carried }
            in
            case field of
                Just round ->
                    let
                        moved =
                            move done.location (columnsCarried (withScroll after done.travel.x)) round m.order
                    in
                    if moved == m.order then
                        ( after, Cmd.none )

                    else
                        reorder round { moved = done.location, refocus = False } after moved

                Nothing ->
                    ( after, Cmd.none )

        ( carried, _ ) ->
            ( { m | carried = carried }, Cmd.none )


stepBy : Maybe Snapshot -> StripKey -> Int -> Model -> ( Model, Cmd Msg )
stepBy field key steps m =
    if Drag.isCarrying m.carried then
        -- A step would move the strip under the carried column, and
        -- could take the grip holding the pointer out of the document.
        ( m, Cmd.none )

    else
        case field of
            Just round ->
                let
                    moved =
                        move key steps round m.order
                in
                if moved == m.order then
                    ( m, Cmd.none )

                else
                    reorder round { moved = key, refocus = True } m moved

            Nothing ->
                ( m, Cmd.none )


edit : Maybe Snapshot -> Model -> (Snapshot -> Columns -> Columns) -> ( Model, Cmd Msg )
edit field m f =
    case field of
        Just round ->
            ( { m | order = f round m.order }, Cmd.none )

        Nothing ->
            ( m, Cmd.none )


{-| The keyed strip moves a column by taking it out of the document, which
loses how far down it was scrolled and the focus of anything in it. Both are
put back once it has been drawn in its new place, the focus first: focusing
scrolls the grip, at the top of its column, into view.
-}
reorder : Snapshot -> { moved : StripKey, refocus : Bool } -> Model -> Columns -> ( Model, Cmd Msg )
reorder round { moved, refocus } m order =
    let
        focus : Task.Task Never ()
        focus =
            if refocus then
                Browser.Dom.focus (gripId moved) |> Task.onError (\_ -> Task.succeed ())

            else
                Task.succeed ()
    in
    ( { m | order = order, announcement = announcement moved (keysOf round order) }
    , focus
        |> Task.andThen (\_ -> restoreScrolls m.scrolls)
        |> Task.perform (\_ -> Settled)
    )


restoreScrolls : Dict CarNumber Float -> Task.Task Never ()
restoreScrolls scrolls =
    Dict.toList scrolls
        |> List.map
            (\( carNumber, top ) ->
                Browser.Dom.setViewportOf (scrollId carNumber) 0 top
                    |> Task.onError (\_ -> Task.succeed ())
            )
        |> Task.sequence
        |> Task.map (\_ -> ())


{-| A column is a fixed width, not a share of the strip, and the strip
scrolls sideways rather than resizing its columns. The width is what the
panel's own content wants; a change to it is a change to `pitch`, and so to
every carry distance.

318 is the panel's floor: the widest thing in it is the comparison's tab row,
which wants 286px -- the three chart labels and the three stretch labels, one
`shrink-0` button apiece. 318 is that row plus the card's padding, where the
row stops scrolling within itself.

-}
width : Float
width =
    318


gap : Float
gap =
    10


{-| From one column's left edge to the next one's when that column is
`wide`: its own width, and the gap it is followed by. `pitch` is this at
`width`.
-}
slot : Float -> Float
slot wide =
    wide + gap


{-| Where the column at this index of this strip begins, measured from the
strip's own left edge: the slots of every column before it.
-}
xOf : (StripKey -> Float) -> List StripKey -> Int -> Float
xOf measure keys index =
    keys
        |> List.take index
        |> List.map (measure >> slot)
        |> List.sum


pitch : Float
pitch =
    width + gap


px : Float -> String
px n =
    String.fromFloat n ++ "px"
