module Fixture.Class exposing (wec2025)

{-| The class table the 2025 season runs on, read out of the compiled one rather
than repeated. `ClassTableTest` is what says the season has a table at all: read
this with none, every class here is `none`.

@docs wec2025

-}

import Generated.Wec.Class
import Motorsport.Class as Class exposing (Class)


wec2025 : Class.Table
wec2025 =
    Maybe.withDefault [] (Class.tableForSeason Generated.Wec.Class.tables 2025)
