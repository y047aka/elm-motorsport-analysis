module View.CarNumberBadge exposing (view, viewCompact, viewRow)

{-| The maker's mark over the car's number, on the maker's colour.

What differs between these shapes is the box, and the ratio between the mark, the
number and the space left between them -- so a ratio here is read against the
others, not invented.

@docs view, viewCompact, viewRow

-}

import Html exposing (Html, div, img, text)
import Html.Attributes exposing (alt, class, src, style)
import Motorsport.Manufacturer exposing (Manufacturer)
import Motorsport.Race.Car as Car


{-| Small stacked badge: logo on top, car number below.
-}
view : Car.Metadata -> Html msg
view metadata =
    stacked
        { box = "gap-1.5 p-1 rounded w-[35px]"
        , logo = "max-w-[28px] h-4 object-contain opacity-90"
        , label = "text-xs font-bold leading-none"
        }
        metadata


{-| The stacked badge of a dense list: the maker's logo over the number on
their colour, at a third less bulk than the nameplate's. The colour is the
maker's own -- what keeps a sixty-two-row list from shouting is the size,
not a thinner wash of it.
-}
viewCompact : Car.Metadata -> Html msg
viewCompact metadata =
    stacked
        { box = "gap-[2px] p-[3px] rounded-[3px] w-[26px]"
        , logo = "max-w-[18px] h-[11px] object-contain"
        , label = "text-[10px] font-bold leading-none"
        }
        metadata


{-| Horizontal badge: the maker's logo on their colour, and the car number
beside it as plain text on nothing. Its `1.375rem` height is what the
timeline builds its lines on.
-}
viewRow : Car.Metadata -> Html msg
viewRow metadata =
    div [ class "h-[1.375rem] flex items-center gap-1" ]
        [ div
            [ class "w-5 grid place-items-center p-0.5 rounded-[3px]"
            , style "background-color" metadata.manufacturer.color
            ]
            [ manufacturerLogo "h-[14px] max-w-full object-contain" metadata.manufacturer ]
        , div [ class "w-[25px] text-center leading-none text-xs font-bold" ]
            [ text metadata.carNumber ]
        ]


{-| The mark over the number, in the box a plate is.
-}
stacked : { box : String, logo : String, label : String } -> Car.Metadata -> Html msg
stacked { box, logo, label } metadata =
    div
        [ class ("flex flex-col items-center justify-center " ++ box)
        , style "background-color" metadata.manufacturer.color
        ]
        [ manufacturerLogo logo metadata.manufacturer
        , div [ class label ] [ text metadata.carNumber ]
        ]


manufacturerLogo : String -> Manufacturer -> Html msg
manufacturerLogo logoClass manufacturer =
    case manufacturer.logoUrl of
        Just url ->
            img [ src url, alt manufacturer.name, class logoClass ] []

        Nothing ->
            div [ class logoClass ] []
