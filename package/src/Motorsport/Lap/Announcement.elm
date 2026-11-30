module Motorsport.Lap.Announcement exposing (Announcement(..), fromString, describe)

{-| What race control announced about one car on one of its laps: the timing feed's events are counted off the laps, and every one that names a car falls on one of that car's.

The field's own events -- a flag, the start -- fall on no car's lap, and are no announcement; nor is what the laps say for themselves, a driver change or the leader's stop.

@docs Announcement, fromString, describe

-}


{-| The lead is the car's class's: `OvertakeForLead` is about the car that came in front of its class.
-}
type Announcement
    = OvertakeForLead
    | FastestLap
    | Retired
    | Finished


{-| An announcement as the summary's `index.announcements` spells it, which is how the Flix `Motorsport.Timeline` names the event.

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

        "fastestLap" ->
            Just FastestLap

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

        FastestLap ->
            "Fastest Lap"

        Retired ->
            "Retired"

        Finished ->
            "Finished"
