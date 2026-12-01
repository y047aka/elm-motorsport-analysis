module Page.Wec.ColumnsTest exposing (suite)

import Dict
import Drag.Handle exposing (Place)
import Expect
import Internal.ChangePoints as ChangePoints
import List.Extra
import Motorsport.BestTimes as BestTimes
import Motorsport.Class as Class exposing (Class)
import Motorsport.Driver as Driver exposing (Driver)
import Motorsport.Duration exposing (Duration)
import Motorsport.Instant as Instant
import Motorsport.Lap as Lap exposing (Lap)
import Motorsport.Manufacturer as Manufacturer
import Motorsport.Race as Race
import Motorsport.Race.Car as Car
import Motorsport.Race.Snapshot as Snapshot exposing (Snapshot)
import Motorsport.Sector as Sector
import Motorsport.Wec.Class as WecClass
import Motorsport.Wec.Era as Era
import Page.Wec.Columns as Columns exposing (Msg(..), Placement(..), StripKey(..))
import PersonName.Parse exposing (fromUppercasedSurname)
import Test exposing (Test, describe, test)


suite : Test
suite =
    describe "Page.Wec.Columns"
        [ describe "the opening strip"
            [ test "one column per class, in the order the grid lists them, the tracker and the timeline column behind them" <|
                \_ ->
                    Columns.init
                        |> keysOf
                        |> Expect.equal
                            [ classColumnOf "HYPERCAR", classColumnOf "LMGT3", Tracker, Timeline ]
            ]
        , describe "grabbing and releasing"
            [ test "picking a column up changes nothing" <|
                \_ ->
                    Columns.init
                        |> step (Grab (Car "1") (place 1 0))
                        |> keys
                        |> Expect.equal (classColumns ++ [ Tracker, Timeline ])
            , test "a carry let go of where it began leaves the strip where it stood" <|
                \_ ->
                    Columns.init
                        |> step (Grab (Car "1") (place 1 0))
                        |> step (Drop (place 1 0))
                        |> .order
                        |> Expect.equal Columns.init.order
            , test "a carry that lands among the cars fixes the tracker there" <|
                \_ ->
                    -- The first class's column is carried one column right;
                    -- the tracker stands where the opening left it.
                    case classColumns of
                        headKey :: nextKey :: _ ->
                            Columns.init
                                |> step (Grab headKey (place 1 0))
                                |> step (Move (place 1 Columns.width))
                                |> step (Drop (place 1 Columns.width))
                                |> keys
                                |> Expect.equal
                                    ([ nextKey, headKey ] ++ List.drop 2 classColumns ++ [ Tracker, Timeline ])

                        _ ->
                            Expect.fail "the fixture fields fewer than two classes"
            ]
        , describe "opening and closing"
            [ test "a car opened joins the back of the strip, behind the timeline column" <|
                \_ ->
                    Columns.init
                        |> step (Open (Car "9"))
                        |> keysOf
                        |> Expect.equal (classColumns ++ [ Tracker, Timeline, Car "9" ])
            , test "a class's column opened again joins the back and not its old place" <|
                \_ ->
                    Columns.init
                        |> step (Close (classColumnOf "HYPERCAR"))
                        |> step (Open (classColumnOf "HYPERCAR"))
                        |> keysOf
                        |> Expect.equal
                            [ classColumnOf "LMGT3", Tracker, Timeline, classColumnOf "HYPERCAR" ]
            , test "opening a column the strip holds already changes nothing" <|
                \_ ->
                    case classColumns of
                        headKey :: _ ->
                            step (Open headKey) Columns.init
                                |> keysOf
                                |> Expect.equal (classColumns ++ [ Tracker, Timeline ])

                        [] ->
                            Expect.fail "the fixture fields no class columns"
            , test "the last column standing cannot be closed" <|
                \_ ->
                    Columns.init
                        |> step (Open (Car "9"))
                        |> step (Close (classColumnOf "LMGT3"))
                        |> step (Close (classColumnOf "HYPERCAR"))
                        |> step (Close Tracker)
                        |> step (Close Timeline)
                        |> step (Close (Car "9"))
                        |> keysOf
                        |> Expect.equal [ Car "9" ]
            , test "closing a car forgets how far its panel was scrolled" <|
                \_ ->
                    Columns.init
                        |> step (PanelScrolled "1" 42)
                        |> step (Close (Car "1"))
                        |> .scrolls
                        |> Dict.get "1"
                        |> Expect.equal Nothing
            , test "closing a class's column leaves the panels' scrolls alone" <|
                \_ ->
                    Columns.init
                        |> step (PanelScrolled "1" 42)
                        |> step (Close (classColumnOf "HYPERCAR"))
                        |> .scrolls
                        |> Dict.get "1"
                        |> Expect.equal (Just 42)
            ]
        , describe "the tracker's column"
            [ test "stepping the tracker fixes it among the columns" <|
                \_ ->
                    -- One step left: the tracker steps in behind the first
                    -- class's column, ahead of the last one and of the timeline
                    -- table, which holds the back.
                    Columns.init
                        |> step (Step Tracker -1)
                        |> keys
                        |> Expect.equal
                            (List.take (List.length classColumns - 1) classColumns ++ [ Tracker ] ++ List.drop (List.length classColumns - 1) classColumns ++ [ Timeline ])
            ]
        , describe "the battle column"
            [ test "is in no strip a round opens with, and joins the back when opened" <|
                \_ ->
                    Columns.init
                        |> step (Open Battles)
                        |> keysOf
                        |> Expect.equal (classColumns ++ [ Tracker, Timeline, Battles ])
            , test "closed, it is gone from the strip" <|
                \_ ->
                    Columns.init
                        |> step (Open Battles)
                        |> step (Close Battles)
                        |> keysOf
                        |> List.member Battles
                        |> Expect.equal False
            , test "is announced by name when it moves" <|
                \_ ->
                    Columns.init
                        |> step (Open Battles)
                        |> step (Step Battles -1)
                        |> .announcement
                        |> Expect.equal ("Battle column moved to column " ++ String.fromInt (List.length classColumns + 2) ++ " of " ++ String.fromInt (List.length classColumns + 3))
            , test "is keyed apart from every other column" <|
                \_ ->
                    [ Car "1", classColumnOf "HYPERCAR", Tracker, Timeline, Battles ]
                        |> List.map Columns.keyName
                        |> List.Extra.unique
                        |> List.length
                        |> Expect.equal 5
            ]
        , describe "a matchup's column"
            [ test "joins the back when opened, and opening the same cars again changes nothing" <|
                \_ ->
                    Columns.init
                        |> step (Open (Matchup [ "1", "3" ]))
                        |> step (Open (Matchup [ "1", "3" ]))
                        |> keysOf
                        |> Expect.equal (classColumns ++ [ Tracker, Timeline, Matchup [ "1", "3" ] ])
            , test "stands while two of its cars are in the field, and goes once fewer are" <|
                \_ ->
                    Columns.resolve field [ Matchup [ "1", "3", "9" ], Matchup [ "1", "9" ] ]
                        |> Expect.equal [ Matchup [ "1", "3", "9" ] ]
            , test "is keyed by its cars, apart from another matchup's" <|
                \_ ->
                    [ Matchup [ "1", "3" ], Matchup [ "1", "2" ], Car "1" ]
                        |> List.map Columns.keyName
                        |> List.Extra.unique
                        |> List.length
                        |> Expect.equal 3
            , test "is announced by its cars when it moves" <|
                \_ ->
                    Columns.init
                        |> step (Open (Matchup [ "1", "3" ]))
                        |> step (Step (Matchup [ "1", "3" ]) -1)
                        |> .announcement
                        |> String.startsWith "Matchup of #1, #3 moved to column"
                        |> Expect.equal True
            , test "is no car's column" <|
                \_ ->
                    Columns.carsIn field [ Matchup [ "1", "3" ] ]
                        |> Expect.equal []
            ]
        , describe "carries"
            [ test "a step is ignored while a column is carried" <|
                \_ ->
                    let
                        grabbed =
                            Columns.init
                                |> step (Open (Car "9"))
                                |> step (Grab (Car "9") (place 1 0))
                    in
                    step (Step (Car "9") -1) grabbed
                        |> .order
                        |> Expect.equal grabbed.order
            , test "a release of a pointer holding nothing does nothing" <|
                \_ ->
                    Columns.update (Just field) (Drop (place 7 100)) Columns.init
                        |> Expect.equal ( Columns.init, Cmd.none )
            , test "closing the carried column is not undone by letting go" <|
                \_ ->
                    -- The carry settles the strip; closing a column then
                    -- changes the order, and a no-travel release must not put
                    -- back what would reopen it.
                    case classColumns of
                        headKey :: _ ->
                            Columns.init
                                |> step (Grab headKey (place 1 0))
                                |> step (Close headKey)
                                |> step (Drop (place 1 0))
                                |> keys
                                |> List.member headKey
                                |> Expect.equal False

                        [] ->
                            Expect.fail "the fixture fields no class columns"
            ]
        , describe "reading the strip"
            [ test "resolve drops cars the field no longer holds and keeps the tracker and the battles" <|
                \_ ->
                    Columns.resolve field [ Car "1", Car "9", Tracker, Timeline, Battles ]
                        |> Expect.equal [ Car "1", Tracker, Timeline, Battles ]
            , test "resolve keeps a class the field has cars in and drops one it has none of" <|
                \_ ->
                    Columns.resolve field [ classColumnOf "LMP2", classColumnOf "HYPERCAR" ]
                        |> Expect.equal [ classColumnOf "HYPERCAR" ]
            , test "carsIn answers with the field's own cars, in order, and no class cars" <|
                \_ ->
                    Columns.carsIn field [ Car "9", Car "3", Tracker, Car "1", classColumnOf "HYPERCAR" ]
                        |> List.map (.metadata >> .carNumber)
                        |> Expect.equal [ "3", "1" ]
            , test "a moved column is announced by name and place" <|
                \_ ->
                    Columns.init
                        |> step (Open (Car "9"))
                        |> step (Step (Car "9") -1)
                        |> .announcement
                        |> Expect.equal ("Car #9 moved to column 4 of " ++ String.fromInt (List.length classColumns + 3))
            , test "a moved class column is announced by its class" <|
                \_ ->
                    Columns.init
                        |> step (Step (classColumnOf "LMGT3") -1)
                        |> .announcement
                        |> Expect.equal "LMGT3 column moved to column 1 of 4"
            , test "a carry is clamped by the widths that stand, not the pitch that counts" <|
                \_ ->
                    -- The first class column stands a narrow slot wide; the second
                    -- column carried past it is held at its right edge, and it
                    -- steps aside by its own slot rather than a full pitch.
                    case classColumns of
                        firstKey :: secondKey :: _ ->
                            let
                                narrow key =
                                    if key == firstKey then
                                        130

                                    else
                                        Columns.width

                                carrying =
                                    Columns.init
                                        |> step (Grab secondKey (place 1 0))
                                        |> step (Move (place 1 (-2 * Columns.pitch)))

                                placed =
                                    Columns.placements narrow (Columns.carrying carrying) (keysOf carrying)
                            in
                            Expect.all
                                [ \_ ->
                                    placed
                                        |> List.Extra.getAt 0
                                        |> Expect.equal (Just (Shifted 140))
                                , \_ ->
                                    placed
                                        |> List.Extra.getAt 1
                                        |> Expect.equal (Just (Carried -140))
                                ]
                                ()

                        _ ->
                            Expect.fail "the fixture fields fewer than two class columns"
            ]
        ]



-- HELPERS


step : Msg -> Columns.Model -> Columns.Model
step msg model =
    Columns.update (Just field) msg model
        |> Tuple.first


keys : Columns.Model -> List StripKey
keys model =
    model |> keysOf |> Columns.resolve field


keysOf : Columns.Model -> List StripKey
keysOf model =
    Columns.keysOf field model.order


{-| The columns the strip opens with: one for each class the fixture's field has
cars out in, in the order the grid lists the classes, the tracker's column and
the timeline column behind them -- which is why both are filtered out here.
-}
classColumns : List StripKey
classColumns =
    Columns.keysOf field Columns.init.order
        |> List.filter (\key -> key /= Tracker && key /= Timeline)


classColumnOf : String -> StripKey
classColumnOf name =
    ClassColumn (classOf name)


place : Int -> Float -> Place
place id x =
    { id = id, x = x, y = 0 }



-- FIXTURE
--
-- Two Hypercars and a GT3 car, every lap of theirs finished by the moment the
-- field is read, so the field has two classes to open a column for -- and the
-- GT3 is the fastest of them, which is what puts the opening columns to the
-- test against the running order. Car 9 is in no race here, which is what a car
-- the field lost reads as. There is no LMP2 car, which is what a class with
-- nothing out in it reads as.


field : Snapshot
field =
    Race.fromCars { timeLimit = Instant.raceStart, index = noIndex } [ first, second, gt ]
        |> Snapshot.at { elapsed = Instant.fromDuration 30000 }


first : Car.Car
first =
    carOf "1" "HYPERCAR" [ 5000, 10000, 15000, 20000 ]


second : Car.Car
second =
    carOf "3" "HYPERCAR" [ 6000, 12000, 18000, 24000 ]


gt : Car.Car
gt =
    carOf "2" "LMGT3" [ 1000, 2000, 3000, 4000, 5000 ]


carOf : String -> String -> List Duration -> Car.Car
carOf carNumber class completions =
    { metadata = metadataOf carNumber (classOf class)
    , startPosition = 1
    , laps =
        completions
            |> List.indexedMap (\i elapsed -> lapOf carNumber (i + 1) elapsed)
    }


lapOf : String -> Int -> Duration -> Lap
lapOf carNumber lapNumber elapsed =
    { emptyLap
        | carNumber = carNumber
        , driver = driverNamed ("Driver " ++ carNumber)
        , lap = lapNumber
        , position = Just lapNumber
        , time = Just 5000
        , elapsed = Instant.fromDuration elapsed
    }


emptyLap : Lap
emptyLap =
    { carNumber = ""
    , driver = driverNamed "Test Driver"
    , lap = 0
    , position = Nothing
    , time = Nothing
    , sectors = Sector.initialize (always { time = Nothing, personalBest = Nothing })
    , best = Nothing
    , elapsed = Instant.raceStart
    , crossing = Lap.NoCrossing
    , flag = Lap.Green
    , miniSectors = Nothing
    }


{-| A driver named the way the source data spells a name. Fails the test when the string has no surname in it.
-}
driverNamed : String -> Driver
driverNamed fullName =
    case fromUppercasedSurname fullName of
        Just person ->
            Driver.fromName person

        Nothing ->
            Debug.todo ("no driver named " ++ fullName)


{-| The records a round arrives with, which nothing here reads.
-}
noIndex : Race.Index
noIndex =
    { lapCompletions = ChangePoints.empty
    , bestTimeChanges = BestTimes.empty
    , flagChanges = ChangePoints.empty
    }


classOf : String -> Class
classOf =
    Class.fromString (WecClass.grid Era.Gt3AsThirdClass)


metadataOf : String -> Class -> Car.Metadata
metadataOf carNumber class =
    { carNumber = carNumber
    , drivers = [ driverNamed ("Driver " ++ carNumber) ]
    , class = class
    , group = "H"
    , team = "Team " ++ carNumber
    , manufacturer = Manufacturer.unknown
    , imageUrl = Nothing
    }
