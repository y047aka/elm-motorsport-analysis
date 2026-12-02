module Motorsport.Chart.Tracker.Dominance exposing (Segment, segments, quickest)

{-| Track dominance: the lap cut into the stretches it is timed over, and in each, which of the cars compared is the quicker there.

The lap is cut as finely as the circuit and every car's reading allow: by mini-sector where the circuit has them and each car's [`SegmentPace`](Motorsport-Analysis-SegmentPace) recorded them, by sector everywhere else.

@docs Segment, segments, quickest

-}

import Motorsport.Analysis.SegmentPace exposing (SegmentPace)
import Motorsport.Chart.Tracker.Config exposing (MiniSectorShares(..), TrackConfig)
import Motorsport.Duration exposing (Duration)
import Motorsport.MiniSector as MiniSector
import Motorsport.Sector as Sector


{-| One stretch of the lap: its name, where it begins and how much of the lap it takes, as fractions of the whole, and each car's typical time over it, in the order the cars were given.
-}
type alias Segment =
    { name : String
    , start : Float
    , share : Float
    , times : List (Maybe Duration)
    }


{-| The stretches of the lap, in the order a car drives them.

The mini-sectors are matched to the cars' readings by name, which is all a mini-sector has: a car whose feed spells one differently reads as having no time there, and the stretch has no quicker car rather than a wrong one.

-}
segments : TrackConfig -> List SegmentPace -> List Segment
segments config paces =
    let
        bySector =
            Sector.toList config.sectors
                |> List.map
                    (\( sector, { start, share } ) ->
                        { name = Sector.toString sector
                        , start = start
                        , share = share
                        , times = List.map (.sectors >> Sector.get sector) paces
                        }
                    )
    in
    case ( config.miniSectors, List.map .miniSectors paces ) of
        ( MiniSectorShares shares, readings ) ->
            case allJust readings of
                Just ((_ :: _) as everyCar) ->
                    List.map
                        (\entry ->
                            { name = entry.name
                            , start = entry.value.start
                            , share = entry.value.share
                            , times = List.map (MiniSector.get entry.name >> Maybe.andThen identity) everyCar
                            }
                        )
                        shares

                _ ->
                    bySector

        ( NoMiniSectors, _ ) ->
            bySector


allJust : List (Maybe a) -> Maybe (List a)
allJust =
    List.foldr (Maybe.map2 (::)) (Just [])


{-| Which car is the quicker over the stretch, by its place in the order the cars were given, and by how much over the next quickest.

`Nothing` where fewer than two cars have a time there, or where the quickest two are level: a stretch nobody owns is drawn as nobody's.

    quickest { name = "S1", start = 0, share = 0.3, times = [ Just 31200, Just 31050, Nothing ] }
    --> Just { car = 1, by = 150 }

    quickest { name = "S1", start = 0, share = 0.3, times = [ Just 31200, Nothing ] }
    --> Nothing

-}
quickest : Segment -> Maybe { car : Int, by : Duration }
quickest segment =
    let
        timed =
            segment.times
                |> List.indexedMap (\car time -> Maybe.map (\t -> ( car, t )) time)
                |> List.filterMap identity
                |> List.sortBy Tuple.second
    in
    case timed of
        ( car, best ) :: ( _, next ) :: _ ->
            if best < next then
                Just { car = car, by = next - best }

            else
                Nothing

        _ ->
            Nothing
