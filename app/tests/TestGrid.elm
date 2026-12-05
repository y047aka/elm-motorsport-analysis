module TestGrid exposing (wec2025)

{-| The class grid the 2025 season runs on, read off the compiled table rather
than repeated. Read this with the season covered by no grid and every class here
is `none`, which is what the app's standings and column tests then fail on.

@docs wec2025

-}

import Generated.Wec.Class
import Motorsport.Class as Class exposing (Class)


wec2025 : Class.Grid
wec2025 =
    Maybe.withDefault [] (Class.gridForSeason Generated.Wec.Class.grids 2025)
