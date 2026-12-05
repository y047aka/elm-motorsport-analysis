module Fixture.Class exposing (wec2025)

{-| The class grid the 2025 season runs on, read off the compiled table rather
than repeated, so a class a fixture carries is one the served grid lists.

@docs wec2025

-}

import Generated.Wec.Class
import Motorsport.Class as Class exposing (Class)


wec2025 : Class.Grid
wec2025 =
    Maybe.withDefault [] (Class.gridForSeason Generated.Wec.Class.grids 2025)
