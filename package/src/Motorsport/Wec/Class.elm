module Motorsport.Wec.Class exposing (grid)

{-|

@docs grid

-}

import Generated.Wec.Class as Generated
import Motorsport.Class as Class
import Motorsport.Wec.Era exposing (Era)


{-| Every class that era ran, in the order a classification lists them, each
with the color it is drawn in.

The table is `data/wec/classes.json`, which `app/codegen` compiles into
`Generated.Wec.Class`.

The colors follow the places and not the categories, which is why 2023's LMGTE
Am is third in the order and orange all the same -- green belongs to the place
LMGTE Pro left, and that place stood empty.

-}
grid : Era -> Class.Grid
grid =
    Generated.grid
