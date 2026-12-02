/// The round's events said as an A2UI surface for the app's timeline column: one post per thing that happened -- the field's stops a window at a time, its finishes as the one chequered flag -- each arranged out of the components of the timeline catalog.
///
/// Which events are posted, what each is called and how each post is arranged are decided here; how a component looks is the app's.
/// A car is named by its number and a driver by the name the feed spells, and the app looks up the one and formats the other.
///
/// What may be written is `data/a2ui/timeline.catalog.json`'s, which `Round.TestTimelineCatalog` holds this to; the app's `TimelineFeed.Catalog` reads it.
pub mod Round.TimelineFeed {

    use oj::OrderedJson.Json
    use oj::OrderedJson.Json.{JObject, JArray, JNumber, JString}
    use Motorsport.Flag.Flag
    use Motorsport.Metadata.Metadata
    use Motorsport.Timeline.{CarEvent, EventType}
    use Round.Laps.Placed
    use Round.Timeline.{Detail, Detailed, Rated}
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

    /// The components a post's slots hold, as this side builds them.
    pub enum Node with Eq {
        case Text(String)
        case RaceControlAvatar(Option[Flag])
        case PitWindowAvatar
        case PitStop(Option[StopLaps])
        case Chasing(String, Int32)
        case FastestLap(String, Duration, Segments)
        case PitWindow(List[Stop])
        case FinishAvatar
        case Finish(List[Finisher])
    }

    /// A car taking the chequered flag: which car, and the crossing that did it.
    pub type alias Finisher = (String, Duration)

    /// What the two laps a stop ran between say: the lane's time, written on the lap the car
    /// came back out on, then who drove the lap before that one and who drove that lap. A
    /// name is absent where the feed left a lap unnamed, the time where the round wrote none.
    /// A tuple, as `Node` derives `Eq` and Flix derives none for a record.
    pub type alias StopLaps = (Option[Duration], Option[String], Option[String])

    /// One car's turn down the pit lane: which car, the crossing that did it, and what its
    /// two laps say. The app shows the stops its own clock has reached.
    pub type alias Stop = (String, Duration, Option[StopLaps])

    /// A lap's cells, each named and, where it was timed, rated.
    pub enum Segments with Eq {
        case Sectors(List[(String, Option[(Duration, Rating)])])
        case MiniSectors(List[(String, Option[(Duration, Rating)])])
    }

    /// Who posted: a car on the grid, which the app draws from its number alone, or anyone else, drawn from the avatar, the headline and the author given.
    pub enum By with Eq {
        case Car(String)
        case Frame(Node, Node, Node)
    }

    pub type alias Post = {
        elapsed  = Duration,
        by       = By,
        body     = Node,
        stamp    = String
    }

    /// What a post reads off the round beside its event: which cars are on the grid, who
    /// drove each of a car's laps, and how long the lane took on each of a car's out-laps.
    pub type alias Field = {
        teams   = Map[String, String],
        drivers = Map[(String, Int32), String],
        lanes   = Map[(String, Int32), Duration]
    }

    pub def field(metadata: Metadata, laps: List[Placed]): Field =
        {
            teams = metadata#startingGrid#entries
                |> List.foldLeft((acc, entry) -> Map.insert(entry#car#carNumber, entry#car#team, acc), Map.empty()),
            drivers = laps
                |> List.foldLeft((acc, placed) ->
                    Map.insert((placed#lap#car#carNumber, placed#lap#lapNumber), placed#lap#driver#name, acc), Map.empty()),
            lanes = laps
                |> List.foldLeft((acc, placed) ->
                    match placed#lap#pitTime {
                        case None     => acc
                        case Some(t)  => Map.insert((placed#lap#car#carNumber, placed#lap#lapNumber), t, acc)
                    }, Map.empty())
        }

    /// How far behind the stop before it a stop may stand and still be the same window,
    /// and how wide a window may get. The field stops in waves.
    def gapMillis(): Int32 =
        30 * 1000

    def spanMillis(): Int32 =
        90 * 1000

    /// One post per thing that happened, in the timeline's order.
    ///
    /// The field's stops and its finishes are the exceptions. The stops are posted a window at
    /// a time: a window's post stands at its first stop's crossing and holds every stop of the
    /// wave. The finishes are one post, the chequered flag's, standing at the first car's
    /// crossing and holding every car that took the flag. Which of them the app shows, its
    /// race clock decides.
    pub def posts(f: Field, timeline: List[Detailed]): List[Post] =
        let items = List.zipWithIndex(timeline);
        let windows = groupStops(List.filterMap(stopOf, items));
        let finishes = List.filterMap(finishOf, items);
        let flag = if (List.length(finishes) > 1) chequeredFlag(finishes) else None;
        let solo = List.filterMap(one, windows) ::: (if (Option.isEmpty(flag)) List.map(fst, finishes) else Nil);
        let posted =
            List.map(windowPost(f), List.filter(several, windows)) :::
            Option.toList(flag) :::
            List.filterMap(eventPost(f, solo), items);
        List.map(snd, List.sortBy(fst, posted))

    /// A finish, beside the place its event holds in the timeline.
    def finishOf(item: (Int32, Detailed)): Option[(Int32, Detailed)] =
        match snd(item)#event#eventType {
            case EventType.Of(_, CarEvent.Finished) => Some(item)
            case _                                  => None
        }

    /// The post the field's finishes are: the first car's crossing, and every car that took
    /// the flag in the order it crossed. The order is not the classification: a car laps
    /// down takes the flag wherever it crosses.
    def chequeredFlag(finishes: List[(Int32, Detailed)]): Option[(Int32, Post)] =
        match finishes {
            case Nil                => None
            case (place, first) :: _ =>
                let finishers = finishes |> List.flatMap(match (_, item) -> match item#event#eventType {
                    case EventType.Of(carNumber, _) => (carNumber, item#event#elapsed) :: Nil
                    case _                          => Nil
                });
                Some((
                    place,
                    {
                        elapsed = first#event#elapsed,
                        by = By.Frame(Node.FinishAvatar, Node.Text("Chequered flag"), Node.Text("Race Control")),
                        body = Node.Finish(finishers),
                        stamp = stamp(first#event#elapsed, first#event#lap)
                    }
                ))
        }

    /// Whether the wave is one post. A lone stop is that car's own post.
    def several(window: List[StopEvent]): Bool =
        List.length(window) > 1

    /// The place in the timeline of the one stop a window of one holds.
    def one(window: List[StopEvent]): Option[Int32] =
        match window {
            case (place, _, _, _) :: Nil => Some(place)
            case _                        => None
        }

    /// A stop event, beside the place its event holds in the timeline.
    def stopOf(item: (Int32, Detailed)): Option[StopEvent] =
        let event = snd(item)#event;
        match event#eventType {
            case EventType.Of(carNumber, CarEvent.PitStop) => Some((fst(item), carNumber, event#elapsed, event#lap))
            case _                                         => None
        }

    /// An event posted as its own car's, beside its place in the timeline. A stop the
    /// window took, or a finish the chequered flag's post took, is no post of its own, and
    /// `solo` names the stops and finishes no other post took.
    def eventPost(f: Field, solo: List[Int32], item: (Int32, Detailed)): Option[(Int32, Post)] =
        let own = Some((fst(item), post(f, snd(item))));
        match snd(item)#event#eventType {
            case EventType.Of(_, CarEvent.PitStop)  => if (List.exists(place -> place == fst(item), solo)) own else None
            case EventType.Of(_, CarEvent.Finished) => if (List.exists(place -> place == fst(item), solo)) own else None
            case _                                  => own
        }

    /// The stops gathered into windows, oldest window first.
    def groupStops(stops: List[StopEvent]): List[List[StopEvent]] =
        // The windows so far: newest window first, and within it newest stop first.
        List.foldLeft(add, Nil, stops) |> List.map(List.reverse) |> List.reverse

    /// A stop's event as the windows are gathered: the place it holds in the timeline,
    /// which car, its crossing into the lane, and the lap the event names.
    type alias StopEvent = (Int32, String, Duration, Option[Int32])

    def add(events: List[List[StopEvent]], stop: StopEvent): List[List[StopEvent]] =
        match events {
            case Nil        => (stop :: Nil) :: Nil
            case open :: up =>
                if (joins(stop, open)) (stop :: open) :: up else (stop :: Nil) :: open :: up
        }

    /// A stop joins the window open before it, not the window of the stop nearest it.
    def joins(stop: StopEvent, open: List[StopEvent]): Bool =
        match (List.head(open), List.last(open)) {
            case (Some(before), Some(since)) =>
                let at = elapsedOf(stop);
                Util.Duration.millis(at) - Util.Duration.millis(elapsedOf(before)) <= gapMillis()
                    and Util.Duration.millis(at) - Util.Duration.millis(elapsedOf(since)) <= spanMillis()
            case _                           => false
        }

    def elapsedOf(stop: StopEvent): Duration =
        let (_, _, elapsed, _) = stop;
        elapsed

    /// The post a window is: its first stop's instant, and the whole wave.
    def windowPost(f: Field, window: List[StopEvent]): (Int32, Post) =
        match window {
            case Nil                => bug!("a window holds a stop: `groupStops` opens one only for a stop")
            case first :: _         =>
                let (place, _, elapsed, lap) = first;
                let stops = window |> List.map(stop -> {
                    let (_, car, at, eventLap) = stop;
                    (car, at, stopBetween(f, car, eventLap))
                });
                (
                    place,
                    {
                        elapsed = elapsed,
                        by = By.Frame(Node.PitWindowAvatar, Node.Text("Pit window"), Node.Text("Pit lane")),
                        body = Node.PitWindow(stops),
                        stamp = stamp(elapsed, lap)
                    }
                )
        }

    /// The two laps a stop ran between, and what they say. The event stands at the crossing
    /// the car turned into the lane; where that crossing's lap carries no mark of the pits the
    /// event names the out-lap instead. A stop read from the wrong lap loses its names
    /// silently, which is why the two laps are resolved here, once.
    def stopBetween(f: Field, carNumber: String, lap: Option[Int32]): Option[StopLaps] =
        match lap {
            case None    => None
            case Some(n) =>
                let out = outLapOf(f, carNumber, n);
                Some((Map.get((carNumber, out), f#lanes), drivenBy(f, carNumber, out - 1), drivenBy(f, carNumber, out)))
        }

    /// Which lap the stop's out-lap is, the event standing at `lap`. The out-lap is the one
    /// the feed wrote `pit_time` on, so it is `lap` itself where `lap` carries that time and
    /// the lap before it does not. Where neither does -- a stop no round timed -- the event
    /// names the in-lap, as it does whenever the in-lap is marked.
    def outLapOf(f: Field, carNumber: String, lap: Int32): Int32 =
        match (Map.get((carNumber, lap + 1), f#lanes), Map.get((carNumber, lap), f#lanes)) {
            case (Some(_), _)     => lap + 1
            case (None, Some(_))  => lap
            case (None, None)     => lap + 1
        }

    def post(f: Field, item: Detailed): Post =
        let event = item#event;
        let onTheGrid = carOf(event#eventType) |> Option.flatMap(n -> Map.get(n, f#teams)) |> Option.nonEmpty;
        {
            elapsed  = event#elapsed,
            by       = by(event#eventType, onTheGrid),
            body     = body(f, item),
            stamp    = stamp(event#elapsed, event#lap)
        }

    /// Which car the event names. The field's own events -- a flag, the start -- name none, and are posted by race control, as is an event of a car the grid has no row for.
    def carOf(eventType: EventType): Option[String] =
        match eventType {
            case EventType.Of(carNumber, _) => Some(carNumber)
            case _                          => None
        }

    def by(eventType: EventType, onTheGrid: Bool): By =
        match (eventType, onTheGrid) {
            case (EventType.Of(carNumber, _), true) => By.Car(carNumber)
            case (EventType.Flag(flag), _)          => raceControl(Some(flag))
            case _                                  => raceControl(None)
        }

    def raceControl(flag: Option[Flag]): By =
        By.Frame(Node.RaceControlAvatar(flag), Node.Text("Field"), Node.Text("Race Control"))

    def body(f: Field, item: Detailed): Node =
        match (item#event#eventType, item#detail) {
            case (EventType.Of(_, CarEvent.FastestLap), Some(d)) => fastestLap(d)
            case (EventType.Of(carNumber, CarEvent.PitStop), _) =>
                Node.PitStop(stopBetween(f, carNumber, item#event#lap))
            case (EventType.Of(_, CarEvent.Battle(ahead, ms)), _) => Node.Chasing(ahead, ms)
            case (other, _) => Node.Text(describe(other))
        }

    /// Who drove the lap. A lap the feed left no name on names nobody, and no pair is read
    /// across it.
    def drivenBy(f: Field, carNumber: String, lap: Int32): Option[String] =
        Map.get((carNumber, lap), f#drivers) |> Option.filter(name -> not String.isEmpty(name))

    /// The segments are rated against the records as they stood when the lap was set, not as they stand at the app's clock: a post two hours old would otherwise be recoloured by a sector beaten since.
    def fastestLap(d: Detail): Node =
        let segments = match d#miniSectors {
            case Some(minis) =>
                Segments.MiniSectors(minis |> List.map(match (id, rated) -> (Motorsport.MiniSector.csvName(id), rate(rated))))
            case None =>
                Segments.Sectors(d#sectors |> List.map(match (sector, rated) -> (sectorName(sector), rate(rated))))
        };
        match d#lap#time {
            case Some(time) => Node.FastestLap(d#driver, time, segments)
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
            case EventType.Of(_, CarEvent.OvertakeForLead)    => "Overtake for Lead"
            case EventType.Of(_, CarEvent.PitStop)            => "Pit Stop"
            case EventType.Of(_, CarEvent.Battle(_, _))       => "Battle"
            case EventType.Of(_, CarEvent.FastestLap)         => "Fastest Lap"
            case EventType.Of(_, CarEvent.Retired)            => "Retired"
            case EventType.Of(_, CarEvent.Finished)           => "Finished"
        }

    /// The moment the event fell, to the second, and the lap it fell on.
    def stamp(elapsed: Duration, lap: Option[Int32]): String =
        let lapPart = match lap {
            case Some(n) => " · Lap ${n}"
            case None    => ""
        };
        "${toSeconds(elapsed)}${lapPart}"

    /// `4`, `1:05`, `7:06:54`: the app's `Duration.toStringToSeconds`.
    def toSeconds(elapsed: Duration): String =
        let seconds = Util.Duration.millis(elapsed) / 1000;
        let h = seconds / 3600;
        let m = Int32.remainder(seconds, 3600) / 60;
        let s = Int32.remainder(seconds, 60);
        if (seconds < 60) "${seconds}"
        else if (seconds < 3600) "${seconds / 60}:${pad2(s)}"
        else "${h}:${pad2(m)}:${pad2(s)}"

    def pad2(n: Int32): String =
        if (n < 10) "0${n}" else "${n}"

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
        let moment = ("elapsed", ms(p#elapsed)) :: ("stamp", JString(p#stamp)) :: Nil;
        let body = ("body", JString("${id}.body")) :: Nil;
        match p#by {
            case By.Car(carNumber) =>
                component(id, "CarPost", List.append(moment, ("carNumber", JString(carNumber)) :: body)) ::
                nodeComponent("${id}.body", p#body) :: Nil
            case By.Frame(avatar, headline, author) =>
                component(id, "Post", moment ::: (
                    ("avatar", JString("${id}.avatar")) ::
                    ("headline", JString("${id}.headline")) ::
                    ("author", JString("${id}.author")) :: body)) ::
                nodeComponent("${id}.avatar", avatar) ::
                nodeComponent("${id}.headline", headline) ::
                nodeComponent("${id}.author", author) ::
                nodeComponent("${id}.body", p#body) :: Nil
        }

    def nodeComponent(id: String, node: Node): Component =
        match node {
            case Node.Text(s)               => component(id, "Text", ("text", JString(s)) :: Nil)
            case Node.PitWindowAvatar       => component(id, "PitWindowAvatar", Nil)
            case Node.PitWindow(stops)      => component(id, "PitWindow", ("stops", stopsJson(stops)) :: Nil)
            case Node.FinishAvatar          => component(id, "FinishAvatar", Nil)
            case Node.Finish(finishers)     => component(id, "Finish", ("finishers", finishersJson(finishers)) :: Nil)
            case Node.RaceControlAvatar(f)  =>
                component(id, "RaceControlAvatar", match f {
                    case Some(flag) => ("flag", JString(Motorsport.Flag.toString(flag))) :: Nil
                    case None       => Nil
                })
            case Node.PitStop(laps) =>
                component(id, "PitStop", stopJson(laps))
            case Node.Chasing(ahead, ms) =>
                component(id, "Chasing", ("ahead", JString(ahead)) ::
                    ("msPerLap", JNumber(Int32.toBigDecimal(ms))) :: Nil)
            case Node.FastestLap(driver, time, segments) =>
                component(id, "FastestLap", ("driver", JString(driver)) :: ("time", ms(time)) :: segmentsJson(segments))
        }

    /// The window's stops, each with the instant its car turned down the lane, which the
    /// app reads its clock against. The lane's time is absent where the round wrote none: a
    /// stop the car never came out of has no lane time. The pair is absent where the stop
    /// kept its driver.
    def stopsJson(stops: List[Stop]): Json =
        JArray(stops |> List.map(s -> {
            let (car, at, laps) = s;
            JObject(("carNumber", JString(car)) :: ("enteredAt", ms(at)) :: stopJson(laps))
        }) |> List.toVector)

    /// The cars that took the flag, each with the crossing that did it, which the app reads
    /// its clock against.
    def finishersJson(finishers: List[Finisher]): Json =
        JArray(finishers |> List.map(match (car, at) ->
            JObject(("carNumber", JString(car)) :: ("crossedAt", ms(at)) :: Nil)) |> List.toVector)

    /// What a stop says beside its car: how long the lane took, and whom the post stands
    /// under -- the driver the car goes back out under, and the driver it came in under where
    /// that was someone else.
    def stopJson(laps: Option[StopLaps]): List[(String, Json)] =
        match laps {
            case None                          => Nil
            case Some((lane, cameIn, wentOut)) =>
                let time = match lane {
                    case None    => Nil
                    case Some(t) => ("laneTime", ms(t)) :: Nil
                };
                let names = match wentOut {
                    case None    => Nil
                    case Some(driver) =>
                        let handed = match cameIn {
                            case Some(before) if (before != driver) => ("handedOver", JString(before)) :: Nil
                            case _                                   => Nil
                        };
                        List.append(handed, ("driver", JString(driver)) :: Nil)
                };
                List.append(time, names)
        }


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

    def ms(d: Duration): Json =
        JNumber(Int32.toBigDecimal(Util.Duration.millis(d)))

}
