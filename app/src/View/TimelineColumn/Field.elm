module View.TimelineColumn.Field exposing (finish, pitWindow)

{-| The posts about the field: a pit window's stops and the cars that took the flag, each
grouped by class.
-}

import Dict exposing (Dict)
import Html exposing (Html, div, span, text)
import Html.Attributes as Attributes
import List.Extra
import Motorsport.Class as Class
import Motorsport.Driver as Driver
import Motorsport.Race.Car exposing (Car)
import TimelineFeed.AsOf as AsOf
import TimelineFeed.Catalog as Catalog
import View.ClassMark as ClassMark
import View.TimelineColumn.Parts exposing (badge, driverNamed, minutesAndSeconds, shortName)


{-| A window's stops, a row each.
-}
pitWindow : Dict String Car -> List AsOf.Stop -> Html msg
pitWindow carsByNumber stops =
    byClass carsByNumber .carNumber (lone stops) stopRows carStop stops


{-| The cars that took the flag, side by side.
-}
finish : Dict String Car -> List Catalog.Finisher -> Html msg
finish carsByNumber finishers =
    byClass carsByNumber .carNumber False finishRows carFinish finishers


{-| The driver the stop's post stands under, and the one it came in under where that was
someone else. Each name is shortened the way the app spells a driver.
-}
seatText : Catalog.Seat -> String
seatText { driver, handedOver } =
    case handedOver of
        Just before ->
            Maybe.map2 Driver.handover (driverNamed before) (driverNamed driver)
                |> Maybe.withDefault (before ++ " → " ++ driver)

        Nothing ->
            shortName driver


{-| Whether a window holds a single stop by the clock.
It is drawn as that car's, with no class above its row: the headline names it.
-}
lone : List a -> Bool
lone items =
    List.length items == 1


{-| The cars of a post about the field, grouped by class in the order the grid lists them,
each class named once above its cars, which `arrange` lays out. Within a class the cars keep
the order the post lists them in, which is the order the clock reached them. A car the field
has no row for stands in the last group, under no name.

A post that holds one car `alone` names no class above it: its headline names it.

-}
byClass : Dict String Car -> (a -> String) -> Bool -> String -> (Maybe Car -> a -> Html msg) -> List a -> Html msg
byClass carsByNumber carNumberOf alone arrange draw items =
    let
        carOf item =
            Dict.get (carNumberOf item) carsByNumber

        classOf item =
            carOf item
                |> Maybe.map (.metadata >> .class)
                |> Maybe.withDefault Class.none

        group class_ =
            div [ Attributes.class "grid gap-y-0.5" ]
                [ if alone || class_ == Class.none then
                    text ""

                  else
                    ClassMark.name class_
                , div [ Attributes.class arrange ]
                    (items |> List.filter (\item -> classOf item == class_) |> List.map (\item -> draw (carOf item) item))
                ]
    in
    div [ Attributes.class "grid gap-y-1.5" ]
        (items
            |> List.map classOf
            |> List.Extra.unique
            |> List.sortWith Class.compare
            |> List.map group
        )


{-| The flag's cars stand side by side, as many to a row as the body is wide.
-}
finishRows : String
finishRows =
    "flex flex-wrap gap-x-2.5 gap-y-0.5"


{-| A window's stops stand one to a row, in four columns every row of the class shares: the
car, the lap it came in on, the lane's time, and the driver.
-}
stopRows : String
stopRows =
    "grid grid-cols-[auto_auto_auto_minmax(0,1fr)] items-center gap-x-2 gap-y-0.5"


{-| A car that took the flag: its maker's badge beside its number. Its class is the group it
stands in.
-}
carFinish : Maybe Car -> Catalog.Finisher -> Html msg
carFinish car f =
    badge car f.carNumber


{-| A stop of the window, a row of `stopRows`: its car's badge, the lap it came in on, how long
the lane took, and to its right the driver it goes back out under -- with the one it came
in under, where the stop changed driver. Its class is the group it stands in.

A car still in the lane is in the lane, under the driver who brought it in.

-}
carStop : Maybe Car -> AsOf.Stop -> Html msg
carStop car s =
    div [ Attributes.class "col-span-4 grid grid-cols-subgrid items-center" ]
        (badge car s.carNumber
            :: span [ Attributes.class "text-right tabular-nums text-muted-foreground" ]
                [ text (lapShort s.lap) ]
            :: (case s.lane of
                    AsOf.Out { laneTime, seat } ->
                        [ span [ Attributes.class "tabular-nums text-muted-foreground" ]
                            [ text (minutesAndSeconds laneTime) ]
                        , span [ Attributes.class "truncate text-[11px] text-muted-foreground" ]
                            [ text (seatText seat) ]
                        ]

                    AsOf.InLane { cameInUnder } ->
                        [ span [ Attributes.class "text-[11px] italic text-muted-foreground" ]
                            [ text "In lane" ]
                        , span [ Attributes.class "truncate text-[11px] text-muted-foreground" ]
                            [ text (shortName cameInUnder) ]
                        ]
               )
        )


{-| A lap as a row of a window names it, where every row says one: `L23`.
-}
lapShort : Int -> String
lapShort lap =
    "L" ++ String.fromInt lap
