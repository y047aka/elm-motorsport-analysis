module ClassStandingsTest exposing (suite)

{-| What the class columns say at lap 180 of the 2025 Le Mans round, read off the
served feed.

These were the browser's: a Playwright test set the time slider to lap 180 and
read the strings out of the rows. The readings are the race's, not the page's, so
they are asserted here against the same bytes -- `ServedRace` builds the race the
way `Shared.roundFrom` does.

The round is decoded once, in `suite`'s `let`: the laps are thirteen megabytes of
JSONL, and a binding under each test would read them again for every one.

-}

import Expect
import Motorsport.Analysis.ClassStandings as ClassStandings
import Motorsport.Class as Class exposing (Class)
import Motorsport.Duration as Duration
import Motorsport.Race.Snapshot as Snapshot exposing (CarAt, Snapshot)
import Motorsport.Wec.Class as WecClass
import Motorsport.Wec.Era as Era
import ServedRace exposing (Round)
import Test exposing (Test, describe, test)


era : Era.Era
era =
    Era.Gt3AsThirdClass


class : String -> Class
class =
    Class.fromString (WecClass.grid era)


{-| The class's cars in running order, leader first.
-}
cars : Snapshot -> String -> List CarAt
cars snapshot name =
    Snapshot.inClass (class name) snapshot


{-| Where a class's column rules itself into groups, in the words the rules are
labelled with. The rules stand where the classification moves to another group,
which is `View.ClassColumn`'s `rows`' fold over the same readings.
-}
divisions : Snapshot -> String -> List String
divisions snapshot name =
    let
        entries =
            cars snapshot name

        lead =
            ClassStandings.lead entries
    in
    List.foldl
        (\item ( behind, acc ) ->
            let
                group =
                    ClassStandings.group lead item
            in
            if group == behind then
                ( behind, acc )

            else
                ( group, ClassStandings.divisionWords group :: acc )
        )
        ( Just 0, [] )
        entries
        |> Tuple.second
        |> List.reverse


carNumbers : List CarAt -> List String
carNumbers =
    List.map (.metadata >> .carNumber)


referenceOf : Snapshot -> String -> Maybe ( String, String )
referenceOf snapshot name =
    ClassStandings.reference (cars snapshot name)
        |> Maybe.map (\( time, holder ) -> ( Duration.toString time, holder ))


intervalsOf : Snapshot -> String -> List String
intervalsOf snapshot name =
    let
        entries =
            cars snapshot name
    in
    ClassStandings.field entries
        |> List.map (\( ahead, car ) -> ClassStandings.interval snapshot ahead car)


suite : Test
suite =
    let
        leMans : Round
        leMans =
            ServedRace.leMans24h

        at180 : Snapshot
        at180 =
            ServedRace.snapshotAtLap 180 leMans

        atStart : Snapshot
        atStart =
            ServedRace.snapshotAtLap 0 leMans
    in
    describe "the class columns at lap 180 of the 2025 Le Mans round"
        [ test "every car of the class against the class-mate ahead of it" <|
            \_ ->
                intervalsOf at180 "HYPERCAR"
                    |> Expect.equal
                        [ ""
                        , "+ 14.766"
                        , "+ 58.731"
                        , "+ 49.971"
                        , "+ 20.176"
                        , "+ 1.550"
                        , "+ 28.370"
                        , "+ 11.515"
                        , "+ 11.979"
                        , "+ 3.539"
                        , "-"
                        , "+ 46.909"
                        , "+ 41.044"
                        , "+ 0.881"
                        , "+ 5.511"
                        , "+ 1:22.626"
                        , "+ 8.000"
                        , "+ 1:15.711"
                        , "+ 1:56.717"
                        , "+ 3 Laps"
                        , "+ 1:43.682"
                        ]
        , describe "the readings a row reports"
            [ test "the head of the class is ahead of nobody" <|
                \_ ->
                    intervalsOf at180 "HYPERCAR"
                        |> List.head
                        |> Expect.equal (Just "")
            , test "a car in the pit lane has no interval to be had" <|
                \_ ->
                    -- The dash a timing tower leaves a car standing in the lane: two cars
                    -- on the same lap give neither a road nor a distance.
                    intervalsOf at180 "HYPERCAR"
                        |> List.drop 10
                        |> List.head
                        |> Expect.equal (Just "-")
            , test "a car a lap down its class-mate reads in laps, not in seconds" <|
                \_ ->
                    intervalsOf at180 "HYPERCAR"
                        |> List.drop 19
                        |> List.head
                        |> Expect.equal (Just "+ 3 Laps")
            ]
        , test "each class holds a reference of its own, and the two are two different laps" <|
            \_ ->
                Expect.all
                    [ \_ -> referenceOf at180 "HYPERCAR" |> Expect.equal (Just ( "3:27.534", "38" ))
                    , \_ -> referenceOf at180 "LMGT3" |> Expect.equal (Just ( "3:56.169", "87" ))
                    ]
                    ()
        , test "which cars of the class are in the pit lane, and what the lane says of each" <|
            \_ ->
                cars at180 "HYPERCAR"
                    |> List.filterMap
                        (\car ->
                            case ClassStandings.laneWord car of
                                "" ->
                                    Nothing

                                word ->
                                    Just ( car.metadata.carNumber, word )
                        )
                    |> Expect.equal
                        [ ( "50", "OUT" )
                        , ( "7", "PIT" )
                        , ( "38", "OUT" )
                        , ( "35", "OUT" )
                        , ( "311", "PIT" )
                        ]
        , test "the class is ruled where it splits, and the cars that stopped are classified rather than distanced" <|
            \_ ->
                Expect.all
                    [ \_ -> divisions at180 "HYPERCAR" |> Expect.equal [ "1 Lap down", "2 Laps down", "5 Laps down", "6 Laps down" ]
                    , \_ -> divisions at180 "LMGT3" |> Expect.equal [ "1 Lap down", "2 Laps down", "3 Laps down", "4 Laps down", "Retired" ]
                    , \_ ->
                        -- Nothing is measured between a car that stopped and one that did
                        -- not, so the three rows below the last rule report no interval.
                        intervalsOf at180 "LMGT3"
                            |> List.drop 21
                            |> Expect.equal [ "", "", "" ]
                    ]
                    ()
        , test "the lane's mark stands whatever the field's standings say about the car inside it" <|
            \_ ->
                cars at180 "LMGT3"
                    |> List.map ClassStandings.laneWord
                    |> Expect.equal
                        [ ""
                        , ""
                        , "OUT"
                        , ""
                        , ""
                        , ""
                        , ""
                        , ""
                        , ""
                        , ""
                        , ""
                        , ""
                        , ""
                        , ""
                        , ""
                        , "OUT"
                        , ""
                        , ""
                        , ""
                        , ""
                        , "OUT"
                        , "Retired"
                        , "Retired"
                        , "Retired"
                        ]
        , test "before the first lap is done nobody is measured against anybody, no class has a reference, and the lane is blank" <|
            \_ ->
                Expect.all
                    [ \_ -> List.map (\name -> intervalsOf atStart name |> List.head) [ "HYPERCAR", "LMP2", "LMGT3" ] |> Expect.equal [ Just "", Just "", Just "" ]
                    , \_ -> List.map (\name -> ClassStandings.reference (cars atStart name)) [ "HYPERCAR", "LMP2", "LMGT3" ] |> Expect.equal [ Nothing, Nothing, Nothing ]
                    , \_ -> cars atStart "LMGT3" |> List.map ClassStandings.laneWord |> Expect.equal (List.repeat 24 "")
                    ]
                    ()
        , test "every car the class has out, leader first, and the class goes on following them as the race runs" <|
            \_ ->
                Expect.all
                    [ \_ -> List.map (\name -> List.length (cars at180 name)) [ "HYPERCAR", "LMP2", "LMGT3" ] |> Expect.equal [ 21, 17, 24 ]
                    , \_ -> cars at180 "HYPERCAR" |> carNumbers |> List.take 6 |> Expect.equal [ "6", "83", "8", "51", "50", "15" ]
                    , \_ ->
                        List.map (\name -> cars atStart name |> List.head |> Maybe.map (.metadata >> .carNumber)) [ "HYPERCAR", "LMP2", "LMGT3" ]
                            |> Expect.equal [ Just "5", Just "29", Just "27" ]
                    , \_ ->
                        List.map (\name -> cars at180 name |> List.head |> Maybe.map (.metadata >> .carNumber)) [ "HYPERCAR", "LMP2", "LMGT3" ]
                            |> Expect.equal [ Just "6", Just "48", Just "92" ]
                    ]
                    ()
        ]
