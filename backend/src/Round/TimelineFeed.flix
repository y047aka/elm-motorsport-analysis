/// The round's events said as an A2UI surface for the app's timeline column: one post per thing that happened -- the field's stops a window at a time -- each arranged out of the components of the timeline catalog.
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
        case Handover(String, String)
        case FastestLap(String, Duration, Segments)
        case PitWindow(List[Stop])
    }

    /// One car's turn down the pit lane: which car, the crossing that did it, the lane's
    /// time where the round timed the stop, and the pair the stop handed the car to. The app
    /// shows the stops its own clock has reached.
    pub type alias Stop = (String, Duration, Option[Duration], Option[(String, String)])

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
    /// The field's stops are the exception: they are posted a window at a time. A window's
    /// post stands at its first stop's crossing and holds every stop of the wave; which of
    /// them the app shows, its race clock decides.
    pub def posts(f: Field, timeline: List[Detailed]): List[Post] =
        let items = List.zipWithIndex(timeline);
        let windows = groupStops(List.filterMap(stopOf, items));
        let posted =
            List.map(windowPost(f), List.filter(several, windows)) :::
            List.filterMap(eventPost(f, List.filterMap(one, windows)), items);
        List.map(snd, List.sortBy(fst, posted))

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
    /// window took is no post of its own, and `solo` names the stops no window took.
    def eventPost(f: Field, solo: List[Int32], item: (Int32, Detailed)): Option[(Int32, Post)] =
        match snd(item)#event#eventType {
            case EventType.Of(_, CarEvent.PitStop) =>
                if (List.exists(place -> place == fst(item), solo)) Some((fst(item), post(f, snd(item)))) else None
            case _                                 => Some((fst(item), post(f, snd(item))))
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
                    (car, at, laneTimeOf(f, car, eventLap), handoverOf(f, car, eventLap))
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

    /// The lane's time of the stop whose in-lap was `lap`: the out-lap is the one the
    /// feed wrote `pit_time` on, and where the stop has no in-lap of its own the event
    /// names the out-lap.
    def laneTimeOf(f: Field, carNumber: String, lap: Option[Int32]): Option[Duration] =
        match lap {
            case None    => None
            case Some(n) =>
                match Map.get((carNumber, n + 1), f#lanes) {
                    case Some(t) => Some(t)
                    case None    => Map.get((carNumber, n), f#lanes)
                }
        }

    def post(f: Field, item: Detailed): Post =
        let event = item#event;
        let onTheGrid = carOf(event#eventType) |> Option.flatMap(n -> Map.get(n, f#teams)) |> Option.nonEmpty;
        {
            elapsed  = event#elapsed,
            by       = by(event#eventType, onTheGrid),
            body     = body(f, item, onTheGrid),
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

    def body(f: Field, item: Detailed, onTheGrid: Bool): Node =
        match (item#event#eventType, item#detail) {
            case (EventType.Of(carNumber, CarEvent.DriverChange), _) if onTheGrid =>
                handover(f, carNumber, item#event#lap)
                    |> Option.getWithDefault(Node.Text(describe(item#event#eventType)))
            case (EventType.Of(_, CarEvent.FastestLap), Some(d)) => fastestLap(d)
            case (EventType.Of(carNumber, CarEvent.PitStop), _) =>
                Node.Text("${describe(item#event#eventType)}${laneSuffix(f, carNumber, item#event#lap)}")
            case (other, _) => Node.Text(describe(other))
        }

    /// A stop the round wrote no lane time for says only what it is: a stop the car never came
    /// out of has no out-lap to read the time off.
    def laneSuffix(f: Field, carNumber: String, lap: Option[Int32]): String =
        Option.map(t -> " · ${Util.Duration.format(t)}", laneTimeOf(f, carNumber, lap))
            |> Option.getWithDefault("")

    /// The driver of the lap the change fell on, and of the car's next: the change is stamped on the last crossing the driver before made.
    /// Two laps one name drove are no handover, and the post says the generic line.
    def handover(f: Field, carNumber: String, lap: Option[Int32]): Option[Node] =
        Option.map(match (before, after) -> Node.Handover(before, after), handoverOf(f, carNumber, lap))

    /// The pair a handover is, read off the two laps either side of the crossing the event
    /// stands at. A stop and a driver change name the same lap, which is how a window knows
    /// which of its stops handed the car over.
    def handoverOf(f: Field, carNumber: String, lap: Option[Int32]): Option[(String, String)] =
        forM(
            n       <- lap;
            before  <- Map.get((carNumber, n), f#drivers);
            after   <- Map.get((carNumber, n + 1), f#drivers);
            changed <- if (before != after) Some((before, after)) else None
        ) yield changed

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
            case EventType.Of(_, CarEvent.FastestLap)         => "Fastest Lap"
            case EventType.Of(_, CarEvent.DriverChange)       => "Driver Change"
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
            case Node.RaceControlAvatar(f)  =>
                component(id, "RaceControlAvatar", match f {
                    case Some(flag) => ("flag", JString(Motorsport.Flag.toString(flag))) :: Nil
                    case None       => Nil
                })
            case Node.Handover(before, after) =>
                component(id, "Handover", ("handedOver", JString(before)) :: ("tookOver", JString(after)) :: Nil)
            case Node.FastestLap(driver, time, segments) =>
                component(id, "FastestLap", ("driver", JString(driver)) :: ("time", ms(time)) :: segmentsJson(segments))
        }

    /// The window's stops, each with the instant its car turned down the lane, which the
    /// app reads its clock against. The lane's time is absent where the round wrote none: a
    /// stop the car never came out of has no lane time. The pair is absent where the stop
    /// kept its driver.
    def stopsJson(stops: List[Stop]): Json =
        JArray(stops |> List.map(s -> {
            let (car, at, lane, handover) = s;
            let crossed = ("carNumber", JString(car)) :: ("enteredAt", ms(at)) ::
                (match lane {
                    case None    => Nil
                    case Some(t) => ("laneTime", ms(t)) :: Nil
                });
            let handed = match handover {
                case None                  => Nil
                case Some((before, after)) =>
                    ("handedOver", JString(before)) :: ("tookOver", JString(after)) :: Nil
            };
            JObject(List.append(crossed, handed))
        }) |> List.toVector)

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
