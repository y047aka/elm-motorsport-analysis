module View.CarRow exposing (press, portrait)

{-| What a row naming one car shares wherever it is drawn: how it answers a press, and the car's photograph down its right edge.

@docs press, portrait

-}

import Html exposing (Html, img, text)
import Html.Attributes exposing (alt, attribute, class, src, style, title)
import Html.Events exposing (onClick)
import Motorsport.Class as Class
import Motorsport.Driver as Driver
import Motorsport.Race.Car exposing (CarNumber)
import Motorsport.Race.Snapshot exposing (CarAt)


{-| What a row answers a press with and carries for the reader who cannot see it: its name, its pressed state, and where the press goes -- a car with a column already is revealed, not opened twice.

`onSelect` and `onReveal` are held as they are handed over, so pass message constructors: a lambda built afresh per render rewrites every row's handler on every frame.

-}
press : { config | onSelect : CarNumber -> msg, onReveal : CarNumber -> msg } -> Bool -> CarAt -> List (Html.Attribute msg)
press config picked item =
    [ attribute "aria-label" ("Car #" ++ item.metadata.carNumber ++ " in " ++ Class.toString item.metadata.class)
    , attribute "aria-pressed"
        (if picked then
            "true"

         else
            "false"
        )
    , title (item.metadata.team ++ " · " ++ Driver.initialsAndSurname item.currentDriver)
    ]
        ++ (if picked then
                -- The same mark a row of the standings wears once its car is up.
                [ style "background-color"
                    ("color-mix(in oklch, " ++ item.metadata.manufacturer.color ++ " 25%, transparent)")
                , onClick (config.onReveal item.metadata.carNumber)
                ]

            else
                [ onClick (config.onSelect item.metadata.carNumber)
                , class "hover:bg-accent/40"
                ]
           )


{-| The car side on, as the car's own panel draws it, as tall as the row's two lines together and against the right edge of its fifth grid column -- and nothing where the round has no photograph for it, which is a missing row of `car-images.json`, not a car off the field.
-}
portrait : CarAt -> Html msg
portrait item =
    case item.metadata.imageUrl of
        Just url ->
            img
                [ src url
                , alt (item.metadata.carNumber ++ " " ++ item.metadata.team)
                , class "col-start-5 row-span-2 self-center justify-self-end h-7 w-[5.25rem] object-contain"
                ]
                []

        Nothing ->
            text ""
