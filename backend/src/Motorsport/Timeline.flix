/// The race as a list of things that happened, in the order they happened.
///
/// The mirror of `Motorsport.Race.TimelineEvent` on the Elm side, which reads
/// these back a line at a time. What is decided here is what the rows do not
/// say -- whether a car's last lap was the flag or a retirement -- and the
/// counting that finds each event is `Round.Timeline`'s.
pub mod Motorsport.Timeline {

    use Motorsport.Flag.Flag
    use Motorsport.Flag.FlagShown
    use Util.Duration.Duration

    /// What one car did. The lead is the car's class's. `OvertakeForLead` is about
    /// the car that came in front of its class, and names the car it took the lead from. `PitStop` is one car turning down the
    /// pit lane, whichever place it held -- the driver a stop handed the car to is the
    /// car's own laps' to say, and is said on the stop's post.
    /// `Battle` is the car closing on the one it names, at the rate it is closing at -- milliseconds per lap.
    pub enum CarEvent with Eq {
        case OvertakeForLead(String)
        case PitStop
        case Battle(String, Int32)
        case FastestLap
        case Retired
        case Finished
    }

    pub enum EventType with Eq {
        case RaceStart
        case Flag(Flag)
        case Of(String, CarEvent)
    }

    /// `lap` is the lap the event fell on. The field's own events -- a flag, the
    /// start -- are on no car's lap and carry none.
    pub type alias Event = {
        elapsed   = Duration,
        eventType = EventType,
        lap       = Option[Int32]
    }

    /// A car that took the lead by overtaking on track, the car it took it from, the lap
    /// it was taken on, and the crossing that took it -- which is one of the car's own laps.
    pub type alias Overtake = {
        carNumber = String,
        lostBy    = String,
        elapsed   = Duration,
        lapNumber = Int32
    }

    /// A car's crossing into the pit lane, and whose it was -- the in-lap, which
    /// is one of the car's own laps.
    pub type alias PitStop = {
        carNumber = String,
        elapsed   = Duration,
        lapNumber = Int32
    }

    /// A battle at the lap it was posted at, and `carNumber`'s own crossing of it.
    pub type alias Battle = {
        carNumber       = String,
        closingOn       = String,
        closingMsPerLap = Int32,
        elapsed         = Duration,
        lapNumber       = Int32
    }

    /// A lap faster than any its class had run before it, the crossing that
    /// completed it, and which lap that was.
    pub type alias FastestLap = {
        carNumber = String,
        elapsed   = Duration,
        lapNumber = Int32
    }

    /// A car's last crossing of the line, the lap that made it, and how long a lap of it
    /// took then.
    pub type alias LastCrossing = {
        carNumber = String,
        elapsed   = Duration,
        lapNumber = Int32,
        lapTime   = Duration
    }

    /// What the events of one round are gathered from, `cars` being each car's last
    /// crossing. A change of the lead the leader's stop
    /// settled is no overtake: the stop is the event, and the car that stayed out in
    /// front is in none.
    pub type alias Readings = {
        timeLimit     = Duration,
        cars          = List[LastCrossing],
        flags         = List[FlagShown],
        overtakes     = List[Overtake],
        pitStops      = List[PitStop],
        battles       = List[Battle],
        fastestLaps   = List[FastestLap]
    }

    /// Every event the readings make, in time order.
    ///
    /// Events sharing an instant keep the order the phases are gathered in.
    /// `List.sortBy` is not stable, so that order is carried in the key rather
    /// than left to the sort -- two events one millisecond holds are a report
    /// the load counted, and it has to read back in the order it was written.
    pub def fromReadings(readings: Readings): List[Event] =
        List.flatten(
            (raceStart() :: Nil) ::
            flagsShown(readings#flags) ::
            overtakesForLead(readings#overtakes) ::
            pitStops(readings#pitStops) ::
            battles(readings#battles) ::
            fastestLaps(readings#fastestLaps) ::
            terminals(readings#timeLimit, readings#cars) ::
            Nil
        )
            |> List.zipWithIndex
            |> List.sortBy(match (gathered, event) -> (event#elapsed, gathered))
            |> List.map(snd)

    def raceStart(): Event =
        { elapsed = Util.Duration.zero(), eventType = EventType.RaceStart, lap = None }

    def overtakesForLead(overtakes: List[Overtake]): List[Event] =
        overtakes |> List.map(overtake ->
            {
                elapsed = overtake#elapsed,
                eventType = EventType.Of(overtake#carNumber, CarEvent.OvertakeForLead(overtake#lostBy)),
                lap = Some(overtake#lapNumber)
            })

    def pitStops(stops: List[PitStop]): List[Event] =
        stops |> List.map(stop ->
            {
                elapsed = stop#elapsed,
                eventType = EventType.Of(stop#carNumber, CarEvent.PitStop),
                lap = Some(stop#lapNumber)
            })

    def battles(battles: List[Battle]): List[Event] =
        battles |> List.map(battle ->
            {
                elapsed = battle#elapsed,
                eventType = EventType.Of(
                    battle#carNumber,
                    CarEvent.Battle(battle#closingOn, battle#closingMsPerLap)),
                lap = Some(battle#lapNumber)
            })

    def flagsShown(flags: List[FlagShown]): List[Event] =
        flags |> List.map(shown ->
            { elapsed = shown#elapsed, eventType = EventType.Flag(shown#flag), lap = None })

    def fastestLaps(laps: List[FastestLap]): List[Event] =
        laps |> List.map(lap ->
            {
                elapsed = lap#elapsed,
                eventType = EventType.Of(lap#carNumber, CarEvent.FastestLap),
                lap = Some(lap#lapNumber)
            })

    /// A car still running when the race was scheduled to end took the flag;
    /// one whose last lap fell short of it retired. The rows say when each car
    /// stopped and not why, and the time limit is `Metadata`'s estimate rather
    /// than anything the feed states.
    ///
    /// A car that took the flag did so at its last crossing. A car that retired did
    /// not do it there -- it was still running -- so its retirement stands where it
    /// would have been known: once the car was `overdue()` its last lap's time, or
    /// at the field's last crossing, when the race was over, if that came first.
    /// Standing at its last crossing, it would say a running car would not finish.
    def terminals(timeLimit: Duration, cars: List[LastCrossing]): List[Event] =
        let over = cars
            |> List.map(car -> Util.Duration.millis(car#elapsed))
            |> List.maximum
            |> Option.getWithDefault(0);
        cars |> List.map(car ->
            let ms = Util.Duration.millis(car#elapsed);
            if (car#elapsed < timeLimit)
                { elapsed = Util.Duration.fromMillis(Int32.min(ms + overdue() * Util.Duration.millis(car#lapTime), over)),
                  eventType = EventType.Of(car#carNumber, CarEvent.Retired),
                  lap = Some(car#lapNumber) }
            else
                { elapsed = car#elapsed,
                  eventType = EventType.Of(car#carNumber, CarEvent.Finished),
                  lap = Some(car#lapNumber) })

    /// How many of its last lap's time a car has to be gone before it is missed:
    /// twice, so a lap slowed behind a safety car that came out after it is not taken
    /// for a car that stopped.
    def overdue(): Int32 = 2

    /// What an event is called, and whose it is.
    /// `otherCar` is the car a `Battle` closes on or an `OvertakeForLead` took the
    /// lead from; `closingMs` is a `Battle`'s alone.
    pub type alias Kind = {
        event     = String,
        carNumber = Option[String],
        otherCar  = Option[String],
        closingMs = Option[Int32]
    }

    /// What an event is made of, in the words the file spells it in. The line
    /// written out and the row `Db.TimelineEvents` holds are two writings of
    /// this, so which fields an event carries is settled here rather than
    /// beside either of them.
    pub type alias Parts = {
        event     = String,
        carNumber = Option[String],
        otherCar  = Option[String],
        closingMs = Option[Int32],
        lap       = Option[Int32]
    }

    /// The names an event goes by, which is what the column holding one is
    /// checked against.
    pub def names(): List[String] =
        ("raceStart" :: List.map(Motorsport.Flag.toString, Motorsport.Flag.all())) ++ (
            "overtakeForLead" ::
            "pitStop" ::
            "battle" ::
            "fastestLap" ::
            "retired" ::
            "finished" ::
            Nil
        )

    pub def parts(event: Event): Parts =
        let kind = kindOf(event#eventType);
        { +lap = event#lap | kind }

    def kindOf(eventType: EventType): Kind =
        match eventType {
            case EventType.RaceStart               => named("raceStart")
            case EventType.Flag(flag)              => named(Motorsport.Flag.toString(flag))
            case EventType.Of(carNumber, carEvent) =>
                { carNumber = Some(carNumber) | carParts(carEvent) }
        }

    def carParts(carEvent: CarEvent): Kind =
        match carEvent {
            case CarEvent.OvertakeForLead(lostBy) => { otherCar = Some(lostBy) | named("overtakeForLead") }
            case CarEvent.PitStop             => named("pitStop")
            case CarEvent.Battle(ahead, ms)   => {
                otherCar = Some(ahead),
                closingMs = Some(ms) | named("battle")
            }
            case CarEvent.FastestLap          => named("fastestLap")
            case CarEvent.Retired             => named("retired")
            case CarEvent.Finished            => named("finished")
        }

    def named(event: String): Kind =
        { event = event, carNumber = None, otherCar = None, closingMs = None }

    pub def eventTypeOf(p: Kind): Option[EventType] =
        match (p#event, p#carNumber, p#otherCar, p#closingMs) {
            case ("raceStart", None, _, _)              => Some(EventType.RaceStart)
            case (_, None, _, _)                        => Motorsport.Flag.fromString(p#event) |> Option.map(EventType.Flag)
            case (_, Some(carNumber), other, closingMs) =>
                carEventOf(p#event, other, closingMs)
                    |> Option.map(carEvent -> EventType.Of(carNumber, carEvent))
        }

    /// A `battle` missing either the car it is closing on or the rate is no event, and
    /// nor is an `overtakeForLead` missing the car it took the lead from.
    def carEventOf(event: String, otherCar: Option[String], closingMs: Option[Int32]): Option[CarEvent] =
        match (event, otherCar, closingMs) {
            case ("overtakeForLead", Some(lostBy), _)  => Some(CarEvent.OvertakeForLead(lostBy))
            case ("pitStop", _, _)                     => Some(CarEvent.PitStop)
            case ("battle", Some(ahead), Some(ms))     => Some(CarEvent.Battle(ahead, ms))
            case ("fastestLap", _, _)                  => Some(CarEvent.FastestLap)
            case ("retired", _, _)                     => Some(CarEvent.Retired)
            case ("finished", _, _)                    => Some(CarEvent.Finished)
            case _                                     => None
        }

}
