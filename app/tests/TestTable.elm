module TestTable exposing (wec2025)

{-| The class table the 2025 season runs on, read out of the compiled one rather than
repeated. Read this with the season covered by no table and every class here is
`none`, which is what the app's standings and column tests then fail on.

@docs wec2025

-}

import Generated.Wec.Class
import Motorsport.Class as Class exposing (Class)


wec2025 : Class.Table
wec2025 =
    Maybe.withDefault [] (Class.tableForSeason Generated.Wec.Class.tables 2025)
