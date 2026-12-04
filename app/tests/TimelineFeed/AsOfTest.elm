module TimelineFeed.AsOfTest exposing (suite)

import Expect
import Test exposing (Test, describe, test)
import TestDriver exposing (named)
import TimelineFeed.AsOf as AsOf exposing (Beside(..), Body(..), Lane(..), Spell(..), asOf)
import TimelineFeed.Catalog as Catalog


suite : Test
suite =
    describe "TimelineFeed.AsOf"
        [ describe "what the clock has not reached is kept back"
            [ test "a stop is not there before its car turns into the lane" <|
                \_ ->
                    (asOf 999 window).body
                        |> Expect.equal (Just (PitWindow []))
            , test "a car in the lane has no lane time, and its change of driver is there from the start" <|
                \_ ->
                    (asOf 1000 window).body
                        |> Expect.equal (Just (PitWindow [ { carNumber = "7", lap = 12, seat = conwayFromKobayashi, lane = InLane } ]))
            , test "the lane time arrives once the car leaves the lane" <|
                \_ ->
                    (asOf 31000 window).body
                        |> Expect.equal
                            (Just
                                (PitWindow
                                    [ { carNumber = "7", lap = 12, seat = conwayFromKobayashi, lane = LeftAfter 30000 }
                                    , { carNumber = "8", lap = 12, seat = { driver = named "Kévin ESTRE", handedOver = Nothing }, lane = InLane }
                                    ]
                                )
                            )
            , test "a window of one stop by the clock is headed as that car's, whatever is still to come" <|
                \_ ->
                    asOf 1000 window
                        |> (\p -> ( p.headline, p.beside ))
                        |> Expect.equal ( "Pit Stop", ClassOf "7" )
            , test "a window is headed as one once its second stop has come" <|
                \_ ->
                    asOf 20000 window
                        |> (\p -> ( p.headline, p.beside ))
                        |> Expect.equal ( "Pit Window", CarCount 2 )
            , test "a neutralisation holds so far until the clock reaches its end" <|
                \_ ->
                    (asOf 60000 yellow).body
                        |> Expect.equal (Just (Neutralisation (SoFar 50000)))
            , test "a neutralisation has lasted once the clock reaches its end" <|
                \_ ->
                    (asOf 200000 yellow).body
                        |> Expect.equal (Just (Neutralisation (Lasted 90000)))
            , test "a neutralisation the race ended under holds so far" <|
                \_ ->
                    (asOf 200000 (neutralised Nothing)).body
                        |> Expect.equal (Just (Neutralisation (SoFar 190000)))
            , test "the flag's cars arrive as they cross, and the headline counts them" <|
                \_ ->
                    asOf 1500 finish
                        |> (\p -> ( p.beside, p.body ))
                        |> Expect.equal ( CarCount 1, Just (Finish [ { carNumber = "7", crossedAt = 1000 } ]) )
            , test "a fight counts the chases opened by the clock, and keeps the list it was written with" <|
                \_ ->
                    (asOf 2500 fight).body
                        |> Expect.equal (Just (Battle { chases = chases, reached = 2 }))
            ]
        , describe "what stands beside the headline"
            [ test "a car's post names its car's class" <|
                \_ ->
                    (asOf 5000 (post 5000 (Just "8") "Retired" (Catalog.Lap 41))).beside
                        |> Expect.equal (ClassOf "8")
            , test "a post about no car and no cars of the field has nothing beside its headline" <|
                \_ ->
                    (asOf 200000 yellow).beside
                        |> Expect.equal Plain
            ]
        , describe "what was read ahead to settle the present is shown as written"
            [ test "a lead taken names whom it was taken from as soon as it is posted" <|
                \_ ->
                    (asOf 5000 (post 5000 (Just "8") "Overtake for Lead" (Catalog.LeadTaken { from = "7", lap = 41 }))).body
                        |> Expect.equal (Just (LeadTaken { from = "7", lap = 41 }))
            , test "a fight's class is its front car's before the front chase has opened" <|
                \_ ->
                    (asOf 2500 fight).beside
                        |> Expect.equal (ClassOf "50")
            ]
        ]


post : Int -> Maybe String -> String -> Catalog.Node -> Catalog.Post
post elapsed car headline body =
    { key = "p0", elapsed = elapsed, headline = headline, car = car, body = Just body }


conwayFromKobayashi : Catalog.Seat
conwayFromKobayashi =
    { driver = named "Mike CONWAY", handedOver = Just (named "Kamui KOBAYASHI") }


window : Catalog.Post
window =
    post 1000
        Nothing
        "Pit Stop"
        (Catalog.PitWindow
            [ { carNumber = "7", enteredAt = 1000, lap = 12, laneTime = 30000, seat = { driver = (named "Mike CONWAY"), handedOver = Just (named "Kamui KOBAYASHI") } }
            , { carNumber = "8", enteredAt = 20000, lap = 12, laneTime = 40000, seat = { driver = (named "Kévin ESTRE"), handedOver = Nothing } }
            ]
        )


neutralised : Maybe Int -> Catalog.Post
neutralised until =
    post 10000 Nothing "Full Course Yellow" (Catalog.Neutralisation { since = 10000, until = until })


yellow : Catalog.Post
yellow =
    neutralised (Just 100000)


finish : Catalog.Post
finish =
    post 1000 Nothing "Chequered Flag" (Catalog.Finish [ { carNumber = "7", crossedAt = 1000 }, { carNumber = "8", crossedAt = 2000 } ])


{-| A train front first: #46 closing on #50 opened last, behind the two chases that opened it.
-}
chases : List Catalog.Chase
chases =
    [ { carNumber = "46", driver = named "Driver A", ahead = "50", aheadDriver = named "Driver B", msPerLap = 300, crossedAt = 3000 }
    , { carNumber = "81", driver = named "Driver C", ahead = "46", aheadDriver = named "Driver A", msPerLap = 980, crossedAt = 1000 }
    , { carNumber = "54", driver = named "Driver D", ahead = "81", aheadDriver = named "Driver C", msPerLap = 590, crossedAt = 2000 }
    ]


fight : Catalog.Post
fight =
    post 1000 Nothing "Battle" (Catalog.Battle chases)
