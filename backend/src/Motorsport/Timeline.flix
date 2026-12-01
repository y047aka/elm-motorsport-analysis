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
    /// the car that came in front of its class; `LeaderInPit` is about the car that
    /// led it, and says nothing about who took the lead in its place. `DriverChange`
    /// says the car's driver changed and not to whom: that is the car's own laps' to
    /// say. `LeadBattle` is the car closing on the one it names.
    pub enum CarEvent with Eq {
        case OvertakeForLead
        case LeaderInPit
        case LeadBattle(String)
        case FastestLap
        case DriverChange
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

    /// A car that took the lead by overtaking on track, and the crossing that did it --
    /// which is one of the car's own laps.
    pub type alias Overtake = {
        carNumber = String,
        elapsed   = Duration,
        lapNumber = Int32
    }

    /// The leader's crossing into the pit lane, and whose it was -- the in-lap, which
    /// is one of the car's own laps.
    pub type alias InPit = {
        carNumber = String,
        elapsed   = Duration,
        lapNumber = Int32
    }

    /// A car handed to another driver, and the crossing that did it: the last one
    /// the driver before made, which is one of the car's own laps.
    pub type alias DriverChange = {
        carNumber = String,
        elapsed   = Duration,
        lapNumber = Int32
    }

    /// The first lap of a run of laps a class's lead was held by a call, the car that
    /// was chasing, the car it was chasing, and the chasing car's own crossing of it.
    pub type alias LeadBattle = {
        carNumber = String,
        closingOn = String,
        elapsed   = Duration,
        lapNumber = Int32
    }

    /// A lap faster than any its class had run before it, the crossing that
    /// completed it, and which lap that was.
    pub type alias FastestLap = {
        carNumber = String,
        elapsed   = Duration,
        lapNumber = Int32
    }

    /// What the events of one round are gathered from, `cars` being each car's last
    /// crossing and the lap that made it. A change of the lead the leader's stop
    /// settled is no overtake: the stop is the event, and the car that stayed out in
    /// front is in none.
    pub type alias Readings = {
        timeLimit     = Duration,
        cars          = List[(String, Duration, Int32)],
        flags         = List[FlagShown],
        overtakes     = List[Overtake],
        inPits        = List[InPit],
        battles       = List[LeadBattle],
        fastestLaps   = List[FastestLap],
        driverChanges = List[DriverChange]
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
            leadersInPit(readings#inPits) ::
            leadBattles(readings#battles) ::
            fastestLaps(readings#fastestLaps) ::
            driverChanges(readings#driverChanges) ::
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
                eventType = EventType.Of(overtake#carNumber, CarEvent.OvertakeForLead),
                lap = Some(overtake#lapNumber)
            })

    def leadersInPit(inPits: List[InPit]): List[Event] =
        inPits |> List.map(inPit ->
            {
                elapsed = inPit#elapsed,
                eventType = EventType.Of(inPit#carNumber, CarEvent.LeaderInPit),
                lap = Some(inPit#lapNumber)
            })

    def leadBattles(battles: List[LeadBattle]): List[Event] =
        battles |> List.map(battle ->
            {
                elapsed = battle#elapsed,
                eventType = EventType.Of(battle#carNumber, CarEvent.LeadBattle(battle#closingOn)),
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

    def driverChanges(changes: List[DriverChange]): List[Event] =
        changes |> List.map(change ->
            {
                elapsed = change#elapsed,
                eventType = EventType.Of(change#carNumber, CarEvent.DriverChange),
                lap = Some(change#lapNumber)
            })

    /// A car still running when the race was scheduled to end took the flag;
    /// one whose last lap fell short of it retired. The rows say when each car
    /// stopped and not why, and the time limit is `Metadata`'s estimate rather
    /// than anything the feed states.
    def terminals(timeLimit: Duration, cars: List[(String, Duration, Int32)]): List[Event] =
        cars |> List.map(match (carNumber, last, lastLap) ->
            let ended = if (last < timeLimit) CarEvent.Retired else CarEvent.Finished;
            { elapsed = last,
              eventType = EventType.Of(carNumber, ended),
              lap = Some(lastLap) })

    /// What an event is called, and whose it is. `otherCar` is the second car of the
    /// two a `LeadBattle` is between, and nobody else's.
    pub type alias Kind = {
        event     = String,
        carNumber = Option[String],
        otherCar  = Option[String]
    }

    /// What an event is made of, in the words the file spells it in. The line
    /// written out and the row `Db.TimelineEvents` holds are two writings of
    /// this, so which fields an event carries is settled here rather than
    /// beside either of them.
    pub type alias Parts = {
        event     = String,
        carNumber = Option[String],
        otherCar  = Option[String],
        lap       = Option[Int32]
    }

    /// The names an event goes by, which is what the column holding one is
    /// checked against.
    pub def names(): List[String] =
        ("raceStart" :: List.map(Motorsport.Flag.toString, Motorsport.Flag.all())) ++ (
            "overtakeForLead" ::
            "leaderInPit" ::
            "leadBattle" ::
            "fastestLap" ::
            "driverChange" ::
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
            case CarEvent.OvertakeForLead   => named("overtakeForLead")
            case CarEvent.LeaderInPit       => named("leaderInPit")
            case CarEvent.LeadBattle(ahead) => { otherCar = Some(ahead) | named("leadBattle") }
            case CarEvent.FastestLap        => named("fastestLap")
            case CarEvent.DriverChange      => named("driverChange")
            case CarEvent.Retired           => named("retired")
            case CarEvent.Finished          => named("finished")
        }

    def named(event: String): Kind =
        { event = event, carNumber = None, otherCar = None }

    pub def eventTypeOf(p: Kind): Option[EventType] =
        match (p#event, p#carNumber, p#otherCar) {
            case ("raceStart", None, _)      => Some(EventType.RaceStart)
            case (_, None, _)                => Motorsport.Flag.fromString(p#event) |> Option.map(EventType.Flag)
            case (_, Some(carNumber), other) =>
                carEventOf(p#event, other)
                    |> Option.map(carEvent -> EventType.Of(carNumber, carEvent))
        }

    /// A `leadBattle` naming no car to chase is no event: the two are the event.
    def carEventOf(event: String, otherCar: Option[String]): Option[CarEvent] =
        match (event, otherCar) {
            case ("overtakeForLead", _)      => Some(CarEvent.OvertakeForLead)
            case ("leaderInPit", _)          => Some(CarEvent.LeaderInPit)
            case ("leadBattle", Some(ahead))  => Some(CarEvent.LeadBattle(ahead))
            case ("fastestLap", _)           => Some(CarEvent.FastestLap)
            case ("driverChange", _)         => Some(CarEvent.DriverChange)
            case ("retired", _)              => Some(CarEvent.Retired)
            case ("finished", _)             => Some(CarEvent.Finished)
            case _                           => None
        }

}
