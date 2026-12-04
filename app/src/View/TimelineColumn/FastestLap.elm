module View.TimelineColumn.FastestLap exposing (view)

{-| A class's fastest lap: who drove it, its time against the record it beat, the lap it was,
and its segments as they rated.
-}

import Html exposing (Html, div, span, text)
import Html.Attributes as Attributes
import Motorsport.Driver as Driver exposing (Driver)
import Motorsport.Duration as Duration exposing (Duration)
import Motorsport.Lap.Performance as Performance
import Motorsport.Lap.SegmentStrip as SegmentStrip
import TimelineFeed.Catalog as Catalog
import View.TimelineColumn.Common exposing (lapName)


view : { driver : Driver, time : Duration, lap : Int, beat : Maybe Duration, segments : Catalog.Segments } -> Html msg
view { driver, time, lap, beat, segments } =
    div [ Attributes.class "grid gap-y-1" ]
        [ span []
            (List.intersperse (text " · ") [ text (Driver.initialsAndSurname driver), fastestTime time ]
                ++ (beat |> Maybe.map (\record -> [ text " ", gain (time - record) ]) |> Maybe.withDefault [])
                ++ [ span [ Attributes.class "tabular-nums text-muted-foreground" ] [ text (" · " ++ lapName lap) ] ]
            )
        , case segments of
            Catalog.ByMiniSectors miniSectors ->
                SegmentStrip.miniSectorsRated miniSectors

            Catalog.BySectors sectors ->
                SegmentStrip.sectorsRated sectors
        ]


{-| How much a fastest lap took off the record it beat, signed as the time it moved the
record by.
-}
gain : Duration -> Html msg
gain delta =
    span [ Attributes.class "tabular-nums text-muted-foreground" ]
        [ text (Duration.toString delta) ]


fastestTime : Duration -> Html msg
fastestTime time =
    span [ Attributes.style "color" (Performance.textColorOf Performance.Fastest) ]
        [ text (Duration.toString time) ]
