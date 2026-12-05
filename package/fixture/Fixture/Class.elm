module Fixture.Class exposing (wec2025)

{-| The class grid the 2025 season runs on, read off the compiled table rather
than repeated. `ClassGridTest` is what says the season has a grid at all: read
this with none, every class here is `none`.

@docs wec2025

-}

import Generated.Wec.Class
import Motorsport.Class as Class exposing (Class)


wec2025 : Class.Grid
wec2025 =
    Maybe.withDefault [] (Class.gridForSeason Generated.Wec.Class.grids 2025)
