module TimelineFeed.AsOf exposing
    ( Post, Beside(..), Body(..), Stop, Lane(..), Spell(..)
    , asOf
    )

{-| A post as it stands at a moment of the race: what of it the clock has reached, and nothing
of what it has not.

The backend writes each post whole -- every stop of a window, every chase of a fight, when a
flag was lifted -- and the race clock decides how much of it is shown. That decision is made
here and nowhere else, so the column draws what this hands it and cannot show a part the clock
has not reached.

What a post's part is known from is its own moment, so it is kept back until then:

  - a stop, until its car turns into the lane; how long the lane took, until the car leaves it
  - a finisher, until it crosses the line
  - a chase, until the chasing car's crossing opens it
  - a neutralisation's end, until the next flag is shown

And from those, what is read off them: how many cars a post counts, the class beside its
headline, and a window's headline.

Some of what the backend wrote was read ahead of the clock to settle the present, not to say
what comes -- whether a lead was lost on track or to a stop, the lap a stop came in on, who
brought the car in and who takes it back out, the class of a fight's front car, a fight being
within one class -- and is shown as written. The driver a car goes back out under is in the
box waiting for it as it turns into the lane, so a change of driver is the stop's from its
start, not news of its end.

@docs Post, Beside, Body, Stop, Lane, Spell
@docs asOf

-}

import Motorsport.Driver exposing (Driver)
import Motorsport.Duration exposing (Duration)
import Motorsport.Race.Car exposing (CarNumber)
import TimelineFeed.Catalog as Catalog


{-| `now` is the moment the post stands at, and `beside` what stands beside its headline.
-}
type alias Post =
    { key : String
    , now : Int
    , elapsed : Duration
    , headline : String
    , beside : Beside
    , car : Maybe CarNumber
    , body : Maybe Body
    }


{-| What stands beside a post's headline: how many cars a post about the field holds by then,
which its headline counts; or the class of the car the post is about; or nothing. A post
counts its cars or names a class, never both.
-}
type Beside
    = CarCount Int
    | ClassOf CarNumber
    | Plain


{-| A post's part as it stands. `Battle` holds every chase of the fight and how many of them
the clock has reached, the earliest first: the column draws a fight lazily, keyed on the list
it was written with, and cuts it to that count itself.
-}
type Body
    = Text String
    | Lap Int
    | LeadTaken { from : CarNumber, lap : Int }
    | Neutralisation Spell
    | Battle { chases : List Catalog.Chase, reached : Int }
    | FastestLap { driver : Driver, time : Duration, lap : Int, beat : Maybe Duration, segments : Catalog.Segments }
    | PitWindow (List Stop)
    | Finish (List Catalog.Finisher)


{-| How long a flag that neutralised the race has held: so far while it holds, and in all once
it has been lifted.
-}
type Spell
    = SoFar Duration
    | Lasted Duration


{-| A stop the clock has reached: its car, the lap it came in on, whom it hands the car
between, and where the car is.
-}
type alias Stop =
    { carNumber : CarNumber
    , lap : Int
    , seat : Catalog.Seat
    , lane : Lane
    }


{-| A car still in the lane, or back out after how long the lane took.
-}
type Lane
    = InLane
    | Out Duration


{-| The post as it stands at `clock`, in race milliseconds.
-}
asOf : Int -> Catalog.Post -> Post
asOf clock p =
    let
        body =
            Maybe.map (bodyAt clock) p.body
    in
    { key = p.key
    , now = clock
    , elapsed = p.elapsed
    , headline = headlineAt body p.headline
    , beside =
        case ( countOf body, p.car ) of
            ( Just n, _ ) ->
                CarCount n

            ( Nothing, Just carNumber ) ->
                ClassOf carNumber

            ( Nothing, Nothing ) ->
                Maybe.andThen classCarOf body
                    |> Maybe.map ClassOf
                    |> Maybe.withDefault Plain
    , car = p.car
    , body = body
    }


bodyAt : Int -> Catalog.Node -> Body
bodyAt clock node =
    case node of
        Catalog.Text string ->
            Text string

        Catalog.Lap lap ->
            Lap lap

        Catalog.LeadTaken taken ->
            LeadTaken taken

        Catalog.Neutralisation { since, until } ->
            Neutralisation
                (case until of
                    Just end ->
                        if end <= clock then
                            Lasted (end - since)

                        else
                            SoFar (clock - since)

                    Nothing ->
                        SoFar (clock - since)
                )

        Catalog.Battle chases ->
            Battle { chases = chases, reached = List.length (List.filter (\c -> c.crossedAt <= clock) chases) }

        Catalog.FastestLap lap ->
            FastestLap lap

        Catalog.PitWindow stops ->
            PitWindow (List.filterMap (stopAt clock) stops)

        Catalog.Finish finishers ->
            Finish (List.filter (\f -> f.crossedAt <= clock) finishers)


stopAt : Int -> Catalog.Stop -> Maybe Stop
stopAt clock s =
    if s.enteredAt > clock then
        Nothing

    else
        Just
            { carNumber = s.carNumber
            , lap = s.lap
            , seat = s.seat
            , lane =
                if s.enteredAt + s.laneTime <= clock then
                    Out s.laneTime

                else
                    InLane
            }


{-| The headline as it stands. The backend heads every window as a stop, since it cannot know
how far the clock has run; a window the clock has reached more than one stop of is headed as
the window it has become.
-}
headlineAt : Maybe Body -> String -> String
headlineAt body headline =
    case body of
        Just (PitWindow (_ :: _ :: _)) ->
            "Pit Window"

        _ ->
            headline


{-| How many cars a post about the field holds -- a window of more than one stop, the flag's
finishers -- which its headline counts. A window of one stop is headed as that car's instead.
-}
countOf : Maybe Body -> Maybe Int
countOf body =
    case body of
        Just (PitWindow ((_ :: _ :: _) as stops)) ->
            Just (List.length stops)

        Just (Finish finishers) ->
            Just (List.length finishers)

        _ ->
            Nothing


{-| The car whose class stands beside the headline of a post about no one car: a fight's front
car, as a fight is within one class, or a window's one stop.
-}
classCarOf : Body -> Maybe CarNumber
classCarOf body =
    case body of
        Battle { chases } ->
            List.head chases |> Maybe.map .ahead

        PitWindow [ stop ] ->
            Just stop.carNumber

        _ ->
            Nothing
