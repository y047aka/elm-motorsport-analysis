module Motorsport.Lap.Announcement exposing (Announcement(..), fromString, describe)

{-| What race control announced about one car on one of its laps: the timing feed's events are counted off the laps, and every one that names a car falls on one of that car's.

The field's own events -- a flag, the start -- fall on no car's lap, and are no announcement.

@docs Announcement, fromString, describe

-}


{-| The lead is the car's class's. `OvertakeForLead` is about the car that came in front of its class; `LeaderInPit` is about the car that led it, and says nothing about who took the lead in its place.
-}
type Announcement
    = OvertakeForLead
    | LeaderInPit
    | FastestLap
    | DriverChange
    | Retired
    | Finished


{-| An announcement as a laps file spells it, which is how the Flix `Motorsport.Timeline` names the event.

    fromString "fastestLap"
    --> Just FastestLap

    fromString "raceStart"
    --> Nothing

-}
fromString : String -> Maybe Announcement
fromString name =
    case name of
        "overtakeForLead" ->
            Just OvertakeForLead

        "leaderInPit" ->
            Just LeaderInPit

        "fastestLap" ->
            Just FastestLap

        "driverChange" ->
            Just DriverChange

        "retired" ->
            Just Retired

        "finished" ->
            Just Finished

        _ ->
            Nothing


{-| What happened, in the words a timing sheet prints it in.

    describe OvertakeForLead
    --> "Overtake for Lead"

-}
describe : Announcement -> String
describe announcement =
    case announcement of
        OvertakeForLead ->
            "Overtake for Lead"

        LeaderInPit ->
            "Leader In Pit"

        FastestLap ->
            "Fastest Lap"

        DriverChange ->
            "Driver Change"

        Retired ->
            "Retired"

        Finished ->
            "Finished"
