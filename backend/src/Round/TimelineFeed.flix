/// The round's events said as an A2UI surface for the app's timeline column: one post per thing that happened -- the field's stops a window at a time, its battles a train at a time, its finishes as the one chequered flag -- each arranged out of the components of the timeline catalog.
///
/// Which events are posted, what each is called and how each post is arranged are decided here; how a component looks is the app's.
/// A car is named by its number and a driver by the name the feed spells, and the app looks up the one and formats the other.
///
/// What may be written is `data/a2ui/timeline.catalog.json`'s, which `Round.TestTimelineCatalog` holds this to; the app's `TimelineFeed.Catalog` reads it.
pub mod Round.TimelineFeed {

    use oj::OrderedJson.Json
    use oj::OrderedJson.Json.{JObject, JArray, JNumber, JString}
    use Motorsport.Flag.Flag
    use Motorsport.Timeline.{CarEvent, EventType}
    use Round.Laps.Placed
    use Round.TimelineDetail.{Detail, Detailed, Rated}
    use Util.A2ui
    use Util.A2ui.Component
    use Util.Duration.Duration

    pub def surfaceId(): String = "timeline"

    pub def catalogId(): String = "urn:elm-motorsport-analysis:a2ui:catalog:timeline:1"

    /// How a time reads against the record and the car's own best when it was set.
    pub enum Rating with Eq {
        case Fastest
        case PersonalBest
        case Standard
    }

    /// The components a post's slots hold, as this side builds them. A part is a record
    /// named field by field, as the catalog names it, and so `Node` derives no `Eq`: Flix
    /// derives none for a record. Two nodes are compared by what they write, `nodeJson`.
    pub enum Node {
        case Text(String)
        case Lap(Int32)
        case LeadTaken(LeadTaken)
        case Neutralisation(Neutralisation)
        case Battle(List[Chase])
        case FastestLap(FastestLap)
        case PitWindow(List[Stop])
        case Finish(List[Finisher])
    }

    /// The lead a car took: the car it took it from, and the lap it was taken on.
    pub type alias LeadTaken = {
        takenFrom = String,
        lap       = Int32
    }

    /// A flag that neutralised the race: when it was shown, and when the next flag lifted it.
    /// A flag the race ended under was never lifted.
    pub type alias Neutralisation = {
        since = Duration,
        until = Option[Duration]
    }

    /// A lap faster than its class had run: who drove it, its time, which lap it was, the
    /// record it beat -- absent for its class's first timed lap -- and its segments rated.
    pub type alias FastestLap = {
        driver   = String,
        time     = Duration,
        lap      = Int32,
        beat     = Option[Duration],
        segments = Segments
    }

    /// One car closing on the car ahead of it: the car chasing, the car ahead, the milliseconds
    /// a lap it is taking out of the gap, the chasing car's crossing that opened the chase, and
    /// who drove each car on that lap.
    pub type alias Chase = {
        carNumber   = String,
        ahead       = String,
        msPerLap    = Int32,
        crossedAt   = Duration,
        driver      = String,
        aheadDriver = String
    }

    /// A car taking the chequered flag: which car, and the crossing that did it.
    pub type alias Finisher = {
        carNumber = String,
        crossedAt = Duration
    }

    /// What the two laps a stop ran between say: the lap the car came in on, the lane's time,
    /// written on the lap the car came back out on, then who drove the lap the car came in on
    /// and who drove the lap it went back out on. The name before is absent where there was no
    /// lap before; the round times every stop and the feed names the driver of every lap.
    pub type alias StopLaps = {
        lap         = Int32,
        laneTime    = Duration,
        cameInUnder = Option[String],
        driver      = String
    }

    /// One car's turn down the pit lane: which car, the crossing into the lane that did it, and
    /// what its two laps say. The app shows the stops its own clock has reached.
    pub type alias Stop = {
        carNumber = String,
        enteredAt = Duration,
        laps      = StopLaps
    }

    /// A lap's cells, each named and, where it was timed, rated.
    pub enum Segments {
        case Sectors(List[(String, Option[(Duration, Rating)])])
        case MiniSectors(List[(String, Option[(Duration, Rating)])])
    }

    /// A post is headed by the name of what happened. A post about one car names it, and the
    /// app draws the car from its number alone at the head of the body. The body holds what
    /// the headline leaves unsaid, and is absent where it says all there is.
    pub type alias Post = {
        elapsed  = Duration,
        headline = String,
        car      = Option[String],
        body     = Option[Node]
    }

    /// What a post reads off the round beside its event: who drove each of a car's laps, what
    /// each of a car's out-laps says about the lane, which class each car runs in, and how long a
    /// lap of the field took.
    pub type alias LapFacts = {
        drivers  = Map[(String, Int32), String],
        lanes    = Map[(String, Int32), Lane],
        classes  = Map[String, String],
        raceLaps = List[(Duration, Duration)]
    }

    /// What the pits say of one lap: how long the lane kept the car, and the crossing it came
    /// back over the line at -- the end of the lap whose row carries the lane's time. The two
    /// together are the lap the car spent down the lane: it turned in at the one less the other.
    pub type alias Lane = {
        time      = Duration,
        crossedAt = Duration
    }

    pub def lapFacts(laps: List[Placed]): LapFacts =
        {
            drivers = laps
                |> List.foldLeft((acc, placed) ->
                    Map.insert((placed#lap#car#carNumber, placed#lap#lapNumber), placed#lap#driver#name, acc), Map.empty()),
            lanes = laps
                |> List.foldLeft((acc, placed) ->
                    match placed#lap#pitTime {
                        case None     => acc
                        case Some(t)  => Map.insert((placed#lap#car#carNumber, placed#lap#lapNumber),
                            { time = t, crossedAt = placed#lap#elapsed }, acc)
                    }, Map.empty()),
            classes = laps
                |> List.foldLeft((acc, placed) ->
                    Map.insert(placed#lap#car#carNumber, placed#lap#car#class, acc), Map.empty()),
            raceLaps = raceLaps(laps)
        }

    /// The race lap counter: each lap's first crossing beside how long that lap took.
    /// The counter reads the leading car's laps, so a step is how long a lap of the field
    /// takes where it stands. A step is held to twice the round's median step, as
    /// `Round.Timeline.cars` holds a last lap to twice its car's quickest; the last lap
    /// takes the median, its next crossing never having come.
    def raceLaps(laps: List[Placed]): List[(Duration, Duration)] =
        let begins =
            List.foldLeft((acc, placed) ->
                let at = Util.Duration.millis(placed#lap#elapsed);
                match Map.get(placed#lap#lapNumber, acc) {
                    case Some(earlier) => Map.insert(placed#lap#lapNumber, Int32.min(earlier, at), acc)
                    case None          => Map.insert(placed#lap#lapNumber, at, acc)
                }, Map.empty(), laps)
            |> Map.toList
            |> List.map(snd);
        let steps = List.zip(begins, List.drop(1, begins)) |> List.map(match (a, b) -> b - a);
        let middle = median(steps);
        let held = List.map(step -> Int32.min(step, 2 * middle), steps);
        List.zip(
            List.map(Util.Duration.fromMillis, begins),
            List.map(Util.Duration.fromMillis, held ::: middle :: Nil))

    /// The middle of the sorted readings, either middle of an even list counting as one.
    def median(steps: List[Int32]): Int32 =
        let sorted = List.sortBy(x -> x, steps);
        List.nth(List.length(sorted) / 2, sorted) |> Option.getWithDefault(0)

    /// How long a lap of the field took at `at`: the step of the race lap the moment falls
    /// on. A moment before the counter opens takes the first lap's step.
    def fieldLapMillis(f: LapFacts, at: Int32): Int32 =
        let reached = List.takeWhile(each -> Util.Duration.millis(fst(each)) <= at, f#raceLaps);
        let step = match (List.last(reached), List.head(f#raceLaps)) {
            case (Some((_, d)), _)    => d
            case (None, Some((_, d))) => d
            case (None, None)         => bug!("no race lap reaches ${at}: the round's laps open the counter")
        };
        Util.Duration.millis(step)

    /// How long the lane may stay quiet and still be the same wave, and how wide a wave
    /// may get -- both off the lap the field was running where the stop falls.
    def gapMillis(lap: Int32): Int32 =
        lap / 2

    def spanMillis(lap: Int32): Int32 =
        lap + lap / 2

    /// One post per thing that happened, in the timeline's order.
    ///
    /// The field's stops, its battles and its finishes are the exceptions. The stops are posted
    /// a window at a time: a window's post stands at its earliest turn into the lane and holds
    /// every stop of the wave, a lone stop being a window of one, and a stop the lane kept longer
    /// than the field took a lap standing as a post of its own. The battles are posted a train at
    /// a time, the same way. The finishes are one post, the chequered flag's, standing at the
    /// first car's crossing and holding every car that took the flag. Which of them the app
    /// shows, its race clock decides.
    pub def posts(f: LapFacts, timeline: List[Detailed]): List[Post] =
        let items = List.zipWithIndex(timeline);
        let postings = List.map(postingOf(f), items);
        let asides = asidesOf(f, items);
        let stops = List.filterMap(inWindow, postings) |> List.sortBy(inTurn);
        let posted =
            List.filterMap(windowPost(f), groupStops(f, stops)) :::
            List.filterMap(trainPost, groupChases(List.filterMap(inTrain, postings))) :::
            Option.toList(flagPost(List.filterMap(atFlag, postings))) :::
            List.filterMap(alonePost(f, asides), postings);
        // `TimelineFeed.elm` refuses a feed whose posts are not in the order of their elapsed
        // time, and counts the ones the clock has reached by binary search on it.
        List.map(snd, List.sortBy(standingOf, posted))

    def standingOf(item: (Int32, Post)): (Duration, Int32) =
        let (seq, post) = item;
        (post#elapsed, seq)

    /// Which post an event is part of, decided once for every event: a stop is its window's,
    /// unless the lane kept it, a battle its train's and a finish the chequered flag's, and
    /// every other event is a post of its own. Each is read off the event here, beside its
    /// `seq`, the order it holds in the timeline.
    enum Posting {
        case Alone(Int32, Detailed)
        case InWindow(SeqStop)
        case Delayed(SeqStop)
        case InTrain(SeqChase)
        case AtFlag(Int32, Finisher)
    }

    def postingOf(f: LapFacts, item: (Int32, Detailed)): Posting =
        let (seq, detailed) = item;
        let event = detailed#event;
        match event#eventType {
            case EventType.Of(carNumber, CarEvent.PitStop) =>
                let stop = seqStop(f, seq, carNumber, event#lap);
                if (isDelay(f, stop)) Posting.Delayed(stop) else Posting.InWindow(stop)
            case EventType.Of(chasing, CarEvent.Battle(ahead, ms)) =>
                Posting.InTrain({ seq = seq, chase = {
                    carNumber   = chasing,
                    ahead       = ahead,
                    msPerLap    = ms,
                    crossedAt   = event#elapsed,
                    driver      = battleDriver(f, chasing, event#lap),
                    aheadDriver = battleDriver(f, ahead, event#lap)
                } })
            case EventType.Of(carNumber, CarEvent.Finished) =>
                Posting.AtFlag(seq, { carNumber = carNumber, crossedAt = event#elapsed })
            case _ => Posting.Alone(seq, detailed)
        }

    def inWindow(posting: Posting): Option[SeqStop] =
        match posting {
            case Posting.InWindow(stop) => Some(stop)
            case _               => None
        }

    def inTrain(posting: Posting): Option[SeqChase] =
        match posting {
            case Posting.InTrain(chase) => Some(chase)
            case _                 => None
        }

    def atFlag(posting: Posting): Option[(Int32, Finisher)] =
        match posting {
            case Posting.AtFlag(seq, finisher) => Some((seq, finisher))
            case _                            => None
        }

    def alonePost(f: LapFacts, asides: Map[Int32, Aside], posting: Posting): Option[(Int32, Post)] =
        match posting {
            case Posting.Alone(seq, item)  => Some((seq, post(Map.get(seq, asides), item)))
            case Posting.Delayed(stop)     => Some((stop#seq, delayPost(f, stop)))
            case _                         => None
        }

    /// The post a stop the lane kept is: headed as what it was rather than as a stop the field
    /// made, and holding the one stop, so the app draws the car's class and the lane's time the
    /// way it draws a window of one.
    def delayPost(f: LapFacts, stop: SeqStop): Post =
        {
            elapsed  = stop#laneFrom,
            headline = "Long Stop",
            car      = None,
            body     = Some(Node.PitWindow(stopOf(f, stop) :: Nil))
        }

    /// What an event posted on its own reads off the events around it, which its own row does
    /// not say: the record a fastest lap beat, or when a flag that neutralised the race was
    /// lifted.
    enum Aside {
        case Beat(Duration)
        case Lifted(Duration)
    }

    /// The asides, by the `seq` of the event each is about. A fastest lap and a flag are
    /// never the same event, so the two never share a `seq`.
    def asidesOf(f: LapFacts, items: List[(Int32, Detailed)]): Map[Int32, Aside] =
        Map.union(
            Map.map(Aside.Beat, beaten(f, items)),
            Map.map(Aside.Lifted, liftedAt(items)))

    /// The record each class's fastest lap beat, by the lap's `seq` in the timeline: the
    /// time of the class's fastest lap before it. Every lap faster than its class had run is
    /// an event, so the one before is the record as it stood. The class's first timed lap
    /// beat nothing, and is absent. The classes are read off the same laps as the fastest laps
    /// are, so a fastest lap of a car with no class is a bug.
    def beaten(f: LapFacts, items: List[(Int32, Detailed)]): Map[Int32, Duration] =
        let step = (acc, item) -> {
            let (standing, beat) = acc;
            let timed = snd(item)#detail |> Option.flatMap(d -> d#lap#time);
            match (snd(item)#event#eventType, timed) {
                case (EventType.Of(carNumber, CarEvent.FastestLap), Some(time)) =>
                    let class = match Map.get(carNumber, f#classes) {
                        case Some(c) => c
                        case None    => bug!("car ${carNumber} set a fastest lap and has no class: both are read off its laps")
                    };
                    let record = match Map.get(class, standing) {
                        case Some(before) => Map.insert(fst(item), before, beat)
                        case None         => beat
                    };
                    (Map.insert(class, time, standing), record)
                case _ => acc
            }
        };
        snd(List.foldLeft(step, (Map.empty(), Map.empty()), items))

    /// When each flag that neutralised the race was lifted, by the flag's `seq` in the
    /// timeline: the next flag shown, whichever it was. A Safety Car the race ended under was
    /// never lifted, and is absent.
    def liftedAt(items: List[(Int32, Detailed)]): Map[Int32, Duration] =
        let flags = items |> List.filter(item -> match snd(item)#event#eventType {
            case EventType.Flag(_) => true
            case _                 => false
        });
        List.zip(flags, List.drop(1, flags))
            |> List.map(match ((seq, _), (_, next)) -> (seq, next#event#elapsed))
            |> List.toMap

    /// The post the field's finishes are: the first car's crossing, and every car that took
    /// the flag in the order it crossed. The order is not the classification: a car laps
    /// down takes the flag wherever it crosses.
    def flagPost(finishes: List[(Int32, Finisher)]): Option[(Int32, Post)] =
        groupPost("Chequered Flag", fst, finish -> snd(finish)#crossedAt,
            all -> Node.Finish(List.map(snd, all)), finishes)

    /// The post a group of the field's events is: it stands at the group's earliest event -- the
    /// timeline's own order breaking a tie -- and holds every event of the group, whichever the
    /// app's clock has reached. It is the field's, and names no car. A group of none is no
    /// post -- a race no car finished took no flag -- and the windows and the trains are
    /// never one, as each is opened by an event.
    def groupPost(
        headline: String,
        seqOf: a -> Int32,
        momentOf: a -> Duration,
        body: List[a] -> Node,
        group: List[a]
    ): Option[(Int32, Post)] =
        List.minimumBy((x, y) -> (momentOf(x), seqOf(x)) <=> (momentOf(y), seqOf(y)), group)
            |> Option.map(first ->
                (
                    seqOf(first),
                    { elapsed = momentOf(first), headline = headline, car = None, body = Some(body(group)) }
                ))

    // ---------------------------------------------------------------- trains

    /// How long after a train's latest chase another chase may open and still be the same
    /// fight: about a lap of Le Mans. A battle is posted once a bout, so a third car closing
    /// in a lap after the first two is still their fight.
    def trainGapMillis(): Int32 =
        5 * 60 * 1000

    /// A battle's event as the trains are gathered: its `seq`, the order it holds in the timeline, and the
    /// chase it opened.
    type alias SeqChase = {
        seq = Int32,
        chase = Chase
    }

    /// Who drove the car on the lap a battle was posted at. The car ahead is on that lap too:
    /// a car a lap back is in no battle with it. A battle names the lap it fell on, and the
    /// feed names the driver of every lap, so a battle with no lap or a lap nobody drove is a
    /// bug.
    def battleDriver(f: LapFacts, carNumber: String, lap: Option[Int32]): String =
        match lap {
            case None    => bug!("a battle with no lap: a car's event names the lap it fell on")
            case Some(n) =>
                match drivenBy(f, carNumber, n) {
                    case Some(driver) => driver
                    case None         => bug!("car ${carNumber}'s lap ${n} names no driver: the feed names the driver of every lap")
                }
        }

    /// The chases gathered into trains, each front first: cars of one class running nose to
    /// tail. Every battle is in a train, of one chase where no other joined it.
    def groupChases(chases: List[SeqChase]): List[List[SeqChase]] =
        List.foldLeft(gatherChase, Nil, chases)

    def gatherChase(trains: List[List[SeqChase]], chase: SeqChase): List[List[SeqChase]] =
        match attach(trains, chase) {
            case Some(joined) => joined
            case None         => (chase :: Nil) :: trains
        }

    /// The trains with the chase added to the newest it lengthens, if any does.
    def attach(trains: List[List[SeqChase]], chase: SeqChase): Option[List[List[SeqChase]]] =
        match trains {
            case Nil         => None
            case train :: up =>
                match lengthen(train, chase) {
                    case Some(longer) => Some(longer :: up)
                    case None         => attach(up, chase) |> Option.map(rest -> train :: rest)
                }
        }

    /// A chase lengthens a train when it opened soon enough after the train's latest and
    /// adds a car at either end: a car closing on the rear car, or the front car closing on
    /// a car ahead. A chase between two of the train's own cars is a new fight.
    def lengthen(train: List[SeqChase], event: SeqChase): Option[List[SeqChase]] =
        let c = event#chase;
        let latest = train |> List.map(e -> Util.Duration.millis(e#chase#crossedAt)) |> List.maximum |> Option.getWithDefault(0);
        let cars = trainCars(train);
        let holds = car -> List.exists(other -> other == car, cars);
        match (List.head(cars), List.last(cars)) {
            case (Some(front), Some(rear)) if (Util.Duration.millis(c#crossedAt) - latest <= trainGapMillis()) =>
                if (c#ahead == rear and not holds(c#carNumber)) Some(train ::: event :: Nil)
                else if (c#carNumber == front and not holds(c#ahead)) Some(event :: train)
                else None
            case _ => None
        }

    /// The train's cars, front first.
    def trainCars(train: List[SeqChase]): List[String] =
        match train {
            case Nil           => Nil
            case front :: _ => front#chase#ahead :: List.map(e -> e#chase#carNumber, train)
        }

    /// The post a train is: its first chase's instant, and every chase of the fight.
    def trainPost(train: List[SeqChase]): Option[(Int32, Post)] =
        groupPost("Battle", e -> e#seq, e -> e#chase#crossedAt,
            chases -> Node.Battle(List.map(e -> e#chase, chases)), train)

    // ----------------------------------------------------------- pit windows

    /// A stop the lane kept longer than the field took a lap is the car's own delay, not a stop
    /// the field made: it stands as a post of its own, and the wave closes over it.
    ///
    /// The lane's time is its own. A pit lap is the track part run at whatever the track is doing
    /// plus the lane's time, and a neutralisation shows in the track part: the twenty-one ordinary
    /// stops of Le Mans 2025's safety car wave ran 405 to 412 seconds of track over a lane of 181
    /// to 232, while under green the same split is 219 over 82. The lane doubles there because the
    /// field queues in it, and the field's lap doubles with the queue -- which is why the lap is
    /// the yardstick and no fixed number is.
    def isDelay(f: LapFacts, stop: SeqStop): Bool =
        let kept = Util.Duration.millis(stop#laneTo) - Util.Duration.millis(stop#laneFrom);
        kept > fieldLapMillis(f, Util.Duration.millis(stop#laneFrom))

    /// The stops gathered into windows, oldest window first.
    def groupStops(f: LapFacts, stops: List[SeqStop]): List[List[SeqStop]] =
        // The windows so far: newest window first, and within it newest stop first.
        List.foldLeft(gatherStop(f), Nil, stops) |> List.map(List.reverse) |> List.reverse

    /// A stop's event as the windows are gathered: its `seq`, the order it holds in the timeline,
    /// which car, the lap the event names, and the lane it occupies. The event stands at the
    /// crossing that opens the pit lap; the lane lies at the end of that lap, the car turning in
    /// one lane's time before it comes back over the line.
    type alias SeqStop = {
        seq       = Int32,
        carNumber = String,
        laneFrom  = Duration,
        laneTo    = Duration,
        lap       = Option[Int32]
    }

    def seqStop(f: LapFacts, seq: Int32, carNumber: String, lap: Option[Int32]): SeqStop =
        match lap {
            case None    => bug!("a stop with no lap: a car's event names the lap it fell on")
            case Some(n) =>
                let lane = snd(outLapOf(f, carNumber, n));
                {
                    seq = seq,
                    carNumber = carNumber,
                    laneFrom = Util.Duration.fromMillis(
                        Util.Duration.millis(lane#crossedAt) - Util.Duration.millis(lane#time)),
                    laneTo = lane#crossedAt,
                    lap = lap
                }
        }

    def gatherStop(f: LapFacts): (List[List[SeqStop]], SeqStop) -> List[List[SeqStop]] =
        (events, stop) -> match events {
            case Nil        => (stop :: Nil) :: Nil
            case open :: up =>
                if (joins(f, stop, open)) (stop :: open) :: up else (stop :: Nil) :: open :: up
        }

    def inTurn(stop: SeqStop): (Duration, Int32) =
        (stop#laneFrom, stop#seq)

    /// The stops arrive in the order of their turn into the lane -- a car whose event came first
    /// can turn in last -- so the open window's newest stop is the stop nearest the one being
    /// placed.
    def joins(f: LapFacts, stop: SeqStop, open: List[SeqStop]): Bool =
        match (List.head(open), List.last(open)) {
            case (Some(before), Some(since)) =>
                let at = Util.Duration.millis(stop#laneFrom);
                let lap = fieldLapMillis(f, at);
                at - Util.Duration.millis(before#laneFrom) <= gapMillis(lap)
                    and at - Util.Duration.millis(since#laneFrom) <= spanMillis(lap)
            case _                           => false
        }

    /// One stop of a window, as the post writes it.
    def stopOf(f: LapFacts, stop: SeqStop): Stop =
        { carNumber = stop#carNumber, enteredAt = stop#laneFrom, laps = stopBetween(f, stop#carNumber, stop#lap) }

    /// The post a window is: its earliest turn into the lane, and the whole wave, in the order
    /// the lane was used. Every window is headed alike, however many stops it holds: the app
    /// reveals the stops one by one, and a headline that said how many were coming would say it
    /// before they came.
    def windowPost(f: LapFacts, window: List[SeqStop]): Option[(Int32, Post)] =
        groupPost("Pit Stop", stop -> stop#seq, stop -> stop#laneFrom,
            stops -> Node.PitWindow(List.map(stopOf(f), stops)),
            window)

    /// The two laps a stop ran between, and what they say. The event stands at the crossing that
    /// opens the lap the car pitted on, while the lane lies a lap later: the car turns in some
    /// three minutes after that crossing, and the end of the lap it comes back over the line at
    /// is where its `pit_time` was written. Where that crossing's lap carries no mark of the pits
    /// the event names the out-lap instead. A stop read from the wrong lap loses its names
    /// silently, which is why the two laps are resolved here, once.
    ///
    /// A car's event names the lap it fell on, the round times every stop, and the feed names
    /// the driver of every lap the car drove, so a stop with no lap, no lane time or an out-lap
    /// nobody drove is a bug.
    def stopBetween(f: LapFacts, carNumber: String, lap: Option[Int32]): StopLaps =
        match lap {
            case None    => bug!("a stop with no lap: a car's event names the lap it fell on")
            case Some(n) =>
                let (out, lane) = outLapOf(f, carNumber, n);
                match drivenBy(f, carNumber, out) {
                    case Some(driver) => { lap = out - 1, laneTime = lane#time, cameInUnder = drivenBy(f, carNumber, out - 1), driver = driver }
                    case None         => bug!("car ${carNumber}'s out-lap ${out} names no driver: the feed names the driver of every lap")
                }
        }

    /// Which lap the stop's out-lap is, the event standing at `lap`, and what the pits say of it.
    /// The out-lap is `lap` itself where `lap` carries the lane's time and the lap after it does
    /// not -- the event named the out-lap -- and the lap after `lap` otherwise. The round times
    /// every stop, so a stop with neither is a bug.
    def outLapOf(f: LapFacts, carNumber: String, lap: Int32): (Int32, Lane) =
        match (Map.get((carNumber, lap + 1), f#lanes), Map.get((carNumber, lap), f#lanes)) {
            case (Some(t), _)    => (lap + 1, t)
            case (None, Some(t)) => (lap, t)
            case (None, None)    => bug!("car ${carNumber}'s stop at lap ${lap} has no lane time on either lap: the round times every stop")
        }

    def post(aside: Option[Aside], item: Detailed): Post =
        let event = item#event;
        {
            elapsed  = event#elapsed,
            headline = describe(event#eventType),
            car      = carOf(event#eventType),
            body     = detail(aside, item)
        }

    /// Which car the event names. The field's own events -- a flag, the start -- name none.
    def carOf(eventType: EventType): Option[String] =
        match eventType {
            case EventType.Of(carNumber, _) => Some(carNumber)
            case _                          => None
        }

    /// What the event holds beyond its name. An event that is its name alone holds nothing.
    /// The green flag lifts a neutralisation, and is its name alone. An aside is read for the
    /// event it is about, so a fastest lap holding a flag's or a flag holding a record is a bug.
    def detail(aside: Option[Aside], item: Detailed): Option[Node] =
        match (item#event#eventType, item#detail) {
            case (EventType.Flag(Flag.GreenFlag), _)               => None
            case (EventType.Flag(_), _)                            =>
                let until = match aside {
                    case None                    => None
                    case Some(Aside.Lifted(t))   => Some(t)
                    case Some(Aside.Beat(_))     => bug!("a flag holds a record beaten: a record is a fastest lap's")
                };
                Some(Node.Neutralisation({ since = item#event#elapsed, until = until }))
            case (EventType.Of(_, CarEvent.FastestLap), Some(d))   =>
                let beat = match aside {
                    case None                    => None
                    case Some(Aside.Beat(t))     => Some(t)
                    case Some(Aside.Lifted(_))   => bug!("a fastest lap holds a lifting: a lifting is a flag's")
                };
                Some(fastestLap(beat, lapOf(item), d))
            case (EventType.Of(_, CarEvent.Retired), _)            => Some(Node.Lap(lapOf(item)))
            case (EventType.Of(_, CarEvent.OvertakeForLead(takenFrom)), _) => Some(Node.LeadTaken({ takenFrom = takenFrom, lap = lapOf(item) }))
            case _ => None
        }

    /// The lap a car's event fell on. A car's event names the lap it fell on, so one with none
    /// is a bug.
    def lapOf(item: Detailed): Int32 =
        match item#event#lap {
            case Some(n) => n
            case None    => bug!("a car's event with no lap: a car's event names the lap it fell on")
        }

    /// Who drove the lap. A lap the car never drove -- the one before its first -- names
    /// nobody, and so does a name left empty.
    def drivenBy(f: LapFacts, carNumber: String, lap: Int32): Option[String] =
        Map.get((carNumber, lap), f#drivers) |> Option.filter(name -> not String.isEmpty(name))

    /// The segments are rated against the records as they stood when the lap was set, not as they stand at the app's clock: a post two hours old would otherwise be recoloured by a sector beaten since.
    def fastestLap(beat: Option[Duration], lap: Int32, d: Detail): Node =
        let segments = match d#miniSectors {
            case Some(minis) =>
                Segments.MiniSectors(minis |> List.map(match (id, rated) -> (Motorsport.MiniSector.csvName(id), rate(rated))))
            case None =>
                Segments.Sectors(d#sectors |> List.map(match (sector, rated) -> (sectorName(sector), rate(rated))))
        };
        match d#lap#time {
            case Some(time) => Node.FastestLap({ driver = d#driver, time = time, lap = lap, beat = beat, segments = segments })
            case None       => bug!("a fastest lap with no time: `Round.Timeline.fastestLaps` counts only timed laps")
        }

    /// `None` where there is no time to rate, which is a segment the lap has none of.
    def rate(rated: Rated): Option[(Duration, Rating)] =
        rated#time |> Option.map(t ->
            if (Some(t) == rated#fastest) (t, Rating.Fastest)
            else if (Some(t) == rated#personalBest) (t, Rating.PersonalBest)
            else (t, Rating.Standard))

    /// The name the app's `Motorsport.Sector.toString` gives a sector, which is what its catalog reads a sector's cell by.
    def sectorName(sector: Motorsport.Sector.Sector): String =
        match sector {
            case Motorsport.Sector.Sector.S1 => "S1"
            case Motorsport.Sector.Sector.S2 => "S2"
            case Motorsport.Sector.Sector.S3 => "S3"
        }

    /// What happened, in the words a timing sheet prints it in.
    def describe(eventType: EventType): String =
        match eventType {
            case EventType.RaceStart                          => "Race Start"
            case EventType.Flag(Flag.FullCourseYellow)        => "Full Course Yellow"
            case EventType.Flag(Flag.SafetyCar)               => "Safety Car"
            case EventType.Flag(Flag.RedFlag)                 => "Red Flag"
            case EventType.Flag(Flag.GreenFlag)               => "Green Flag"
            case EventType.Of(_, CarEvent.OvertakeForLead(_)) => "Overtake for Lead"
            case EventType.Of(_, CarEvent.PitStop)            => "Pit Stop"
            case EventType.Of(_, CarEvent.Battle(_, _))       => "Battle"
            case EventType.Of(_, CarEvent.FastestLap)         => "Fastest Lap"
            case EventType.Of(_, CarEvent.Retired)            => "Retired"
            case EventType.Of(_, CarEvent.Finished)           => "Finished"
        }

    // WRITING THE SURFACE OUT

    /// The surface as JSON Lines: the surface, its `Feed`, and one `updateComponents` per post, every property a literal.
    /// A post's id is its place among the posts, so a post keeps its id however far the app's clock has run.
    /// The events folded into a window post hold no id of their own.
    pub def messages(posts: List[Post]): List[Json] =
        let postIds = posts |> List.zipWithIndex |> List.map(match (i, _) -> "p${i}");
        A2ui.createSurface(surfaceId(), catalogId()) ::
        A2ui.updateComponents(surfaceId(), feed(postIds) :: Nil) ::
        (List.zip(postIds, posts) |> List.map(match (id, p) -> A2ui.updateComponents(surfaceId(), postComponents(id, p))))

    def feed(postIds: List[String]): Component =
        component("root", "Feed",
            ("empty", JString("Nothing has happened yet")) ::
            ("end", JString("You have reached the start of the race")) ::
            ("children", A2ui.ids(postIds)) :: Nil)

    def postComponents(id: String, p: Post): List[Component] =
        let moment = ("elapsed", ms(p#elapsed)) :: Nil;
        let body = p#body |> Option.map(_ -> ("body", JString("${id}.body"))) |> Option.toList;
        let bodyComponent = p#body |> Option.map(nodeComponent("${id}.body")) |> Option.toList;
        let headline = ("headline", JString("${id}.headline"));
        let post = match p#car {
            case Some(carNumber) =>
                component(id, "CarPost", moment ::: (headline :: ("carNumber", JString(carNumber)) :: body))
            case None =>
                component(id, "Post", moment ::: (headline :: body))
        };
        post :: nodeComponent("${id}.headline", Node.Text(p#headline)) :: bodyComponent

    def nodeComponent(id: String, node: Node): Component =
        let (name, properties) = nodeParts(node);
        component(id, name, properties)

    /// A node as it is written: the component it is and its properties.
    pub def nodeJson(node: Node): Json =
        let (name, properties) = nodeParts(node);
        JObject(("component", JString(name)) :: properties)

    def nodeParts(node: Node): (String, List[(String, Json)]) =
        match node {
            case Node.Text(s)               => ("Text", ("text", JString(s)) :: Nil)
            case Node.Lap(n)                => ("Lap", ("lap", lapJson(n)) :: Nil)
            case Node.LeadTaken(taken)      => ("LeadTaken", ("from", JString(taken#takenFrom)) :: ("lap", lapJson(taken#lap)) :: Nil)
            case Node.Neutralisation(n)     =>
                let until = match n#until {
                    case Some(t) => ("until", ms(t)) :: Nil
                    case None    => Nil
                };
                ("Neutralisation", ("since", ms(n#since)) :: until)
            case Node.PitWindow(stops)      => ("PitWindow", ("stops", stopsJson(stops)) :: Nil)
            case Node.Finish(finishers)     => ("Finish", ("finishers", finishersJson(finishers)) :: Nil)
            case Node.Battle(chases)        => ("Battle", ("chases", chasesJson(chases)) :: Nil)
            case Node.FastestLap(lap)       =>
                let beaten = match lap#beat {
                    case Some(record) => ("beat", ms(record)) :: Nil
                    case None         => Nil
                };
                ("FastestLap", ("driver", JString(lap#driver)) :: ("time", ms(lap#time)) :: ("lap", lapJson(lap#lap)) :: beaten ::: segmentsJson(lap#segments))
        }

    /// The window's stops, each with the instant its car turned down the lane, which the
    /// app reads its clock against, and what the stop says beside its car.
    def stopsJson(stops: List[Stop]): Json =
        JArray(stops |> List.map(s ->
            JObject(("carNumber", JString(s#carNumber)) :: ("enteredAt", ms(s#enteredAt)) :: stopJson(s#laps))
        ) |> List.toVector)

    /// A train's chases, front first, each with the chasing car's crossing that opened it,
    /// which the app reads its clock against.
    def chasesJson(chases: List[Chase]): Json =
        JArray(chases |> List.map(c ->
            JObject(("carNumber", JString(c#carNumber)) :: ("driver", JString(c#driver)) ::
                ("ahead", JString(c#ahead)) :: ("aheadDriver", JString(c#aheadDriver)) ::
                ("msPerLap", JNumber(Int32.toBigDecimal(c#msPerLap))) :: ("crossedAt", ms(c#crossedAt)) :: Nil)) |> List.toVector)

    /// The cars that took the flag, each with the crossing that did it, which the app reads
    /// its clock against.
    def finishersJson(finishers: List[Finisher]): Json =
        JArray(finishers |> List.map(f ->
            JObject(("carNumber", JString(f#carNumber)) :: ("crossedAt", ms(f#crossedAt)) :: Nil)) |> List.toVector)

    /// What a stop says beside its car: the lap it came in on, how long the lane took, and whom the post stands
    /// under -- the driver the car goes back out under, and the driver it came in under where
    /// that was someone else.
    def stopJson(laps: StopLaps): List[(String, Json)] =
        let time = ("lap", lapJson(laps#lap)) :: ("laneTime", ms(laps#laneTime)) :: Nil;
        let handed = match laps#cameInUnder {
            case Some(before) if (before != laps#driver) => ("handedOver", JString(before)) :: Nil
            case _                                       => Nil
        };
        time ::: handed ::: ("driver", JString(laps#driver)) :: Nil

    def segmentsJson(segments: Segments): List[(String, Json)] =
        match segments {
            case Segments.Sectors(cells)     => ("grain", JString("sectors")) :: ("cells", cellsJson(cells)) :: Nil
            case Segments.MiniSectors(cells) => ("grain", JString("miniSectors")) :: ("cells", cellsJson(cells)) :: Nil
        }

    def cellsJson(cells: List[(String, Option[(Duration, Rating)])]): Json =
        JArray(cells |> List.map(match (name, rated) ->
            JObject(("name", JString(name)) :: match rated {
                case Some((t, r)) => ("time", ms(t)) :: ("rating", JString(ratingName(r))) :: Nil
                case None         => Nil
            })) |> List.toVector)

    /// The app's `TimelineFeed.Catalog.ratingName`.
    def ratingName(r: Rating): String =
        match r {
            case Rating.Fastest      => "fastest"
            case Rating.PersonalBest => "personalBest"
            case Rating.Standard     => "standard"
        }

    def component(id: String, name: String, properties: List[(String, Json)]): Component =
        { id = id, component = name, properties = properties }

    def lapJson(n: Int32): Json =
        JNumber(Int32.toBigDecimal(n))

    def ms(d: Duration): Json =
        JNumber(Int32.toBigDecimal(Util.Duration.millis(d)))

}
