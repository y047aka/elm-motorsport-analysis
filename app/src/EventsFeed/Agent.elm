module EventsFeed.Agent exposing (surfaceId, feed, messages)

{-| The events column's surface, said in A2UI messages: the side of the protocol a remote agent would speak, run here in the app over the round's own timeline.

The surface is the whole race at once. The clock is not the agent's: the catalog's `Feed` reveals its posts by their `elapsed`, so the messages are sent once per round and never again as the race runs.

Which events are posted, what each is called and how each post is arranged out of the catalog's components are decided here; how a component looks is the renderer's.

@docs surfaceId, feed, messages

-}

import A2ui exposing (Message)
import Array
import Dict exposing (Dict)
import EventsFeed.Catalog as Catalog exposing (Node(..), Segments(..))
import Motorsport.Driver as Driver
import Motorsport.Duration as Duration
import Motorsport.Instant as Instant
import Motorsport.Lap.Performance as Performance exposing (PerformanceLevel(..))
import Motorsport.MiniSector as MiniSector
import Motorsport.Race.Car exposing (Car)
import Motorsport.Race.Timeline as Timeline exposing (Timeline)
import Motorsport.Race.TimelineEvent as TimelineEvent exposing (CarEventType(..), EventType(..), TimelineEvent)
import Motorsport.Sector as Sector


surfaceId : String
surfaceId =
    "events"


{-| The surface, created whole in one message.
-}
messages : List Car -> Timeline -> List Message
messages cars timeline =
    [ A2ui.CreateSurface
        { surfaceId = surfaceId
        , catalogId = Catalog.catalogId
        , components = Catalog.components (feed cars timeline)
        , dataModel = Nothing
        }
    ]


{-| The posts, one per event, oldest first.

A post's key is the event's place in the timeline, so a post keeps its key however far the clock has run.

-}
feed : List Car -> Timeline -> Catalog.Feed
feed cars timeline =
    let
        carsByNumber =
            List.foldr (\car -> Dict.insert car.metadata.carNumber car) Dict.empty cars
    in
    { head = "Race Timeline"
    , empty = "Nothing has happened yet"
    , end = "You have reached the start of the race"
    , posts =
        Timeline.toList timeline
            |> List.indexedMap (\id event -> post id event (named event carsByNumber))
            |> Array.fromList
    }


{-| Which car the event names. The field's own events -- a flag, the start -- name none, and are posted by race control.
-}
named : TimelineEvent -> Dict String Car -> Maybe Car
named event carsByNumber =
    case event.eventType of
        CarEvent carNumber _ ->
            Dict.get carNumber carsByNumber

        _ ->
            Nothing


post : Int -> TimelineEvent -> Maybe Car -> Catalog.Post
post id event theCar =
    { key = String.fromInt id
    , elapsed = Instant.toDuration event.elapsed
    , avatar = avatar event.eventType theCar
    , headline = headline theCar
    , author = Maybe.map (.metadata >> .team) theCar |> Maybe.withDefault "Race Control"
    , body = body event theCar
    , stamp = stamp event
    }


{-| Race control's avatar wears the flag it shows, and no flag for anything else it posts.
-}
avatar : EventType -> Maybe Car -> Node
avatar eventType theCar =
    case ( theCar, eventType ) of
        ( Just car, _ ) ->
            CarAvatar car.metadata.carNumber

        ( Nothing, Flag flag ) ->
            RaceControlAvatar (Just flag)

        ( Nothing, _ ) ->
            RaceControlAvatar Nothing


{-| The line that leads: the number, and the class it runs in.
-}
headline : Maybe Car -> Node
headline theCar =
    case theCar of
        Just car ->
            Row [ Text ("#" ++ car.metadata.carNumber), ClassMark car.metadata.carNumber ]

        Nothing ->
            Text "Field"


{-| What happened. A fastest lap is the class's, whether or not it is also the field's -- which is why the post says `Class Fastest Lap`.
-}
body : TimelineEvent -> Maybe Car -> Node
body event theCar =
    case ( event.eventType, theCar ) of
        -- The one arm that reads the car, for the two names the handover is between.
        -- With no car row it says the generic line.
        ( CarEvent _ DriverChange, Just car ) ->
            TimelineEvent.handover car event
                |> Maybe.map (\( handedOver, tookOver ) -> Driver.handover handedOver tookOver)
                |> Maybe.withDefault (TimelineEvent.describe event.eventType)
                |> Text

        ( CarEvent _ FastestLap, _ ) ->
            fastestLap event

        _ ->
            Text (TimelineEvent.describe event.eventType)


{-| The driver, the time, and the segments the lap ran, all off the lap the backend attached to the event, so a lap keeps its strip even where the field has no row for the car.

The segments are rated against the records as they stood when the lap was set, not as they stand at the clock: a post two hours old would otherwise be recoloured by a sector beaten since.

-}
fastestLap : TimelineEvent -> Node
fastestLap event =
    case event.lap of
        Nothing ->
            Text "Class Fastest Lap"

        Just lap ->
            Column
                [ Line
                    (Text ("Class Fastest Lap · " ++ Driver.initialsAndSurname lap.driver)
                        :: (case lap.lap.time of
                                Just time ->
                                    [ Text " · ", LapTime { time = time, rating = Fastest } ]

                                Nothing ->
                                    []
                           )
                    )
                , SegmentStrip
                    (case lap.miniSectors of
                        Just miniSectors ->
                            ByMiniSectors (MiniSector.map rate miniSectors)

                        Nothing ->
                            BySectors
                                (Sector.initialize (\sector -> rate (Sector.get sector lap.sectors)))
                    )
                ]


{-| `Nothing` where there is no time to rate, which is a segment the lap has none of.
-}
rate : TimelineEvent.Rated -> Catalog.Rating
rate rated =
    Performance.rateTime rated.fastest
        { time = rated.time, personalBest = rated.personalBest }


{-| The moment the event fell, and the lap it fell on -- one behind the lap a timing sheet has the car on, which is what the event's own line calls it.
-}
stamp : TimelineEvent -> String
stamp event =
    Duration.toStringToSeconds (Instant.toDuration event.elapsed)
        ++ (event.lapNumber
                |> Maybe.map (\lap -> " · Lap " ++ String.fromInt lap)
                |> Maybe.withDefault ""
           )
