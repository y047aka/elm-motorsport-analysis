/// The round's events said as an A2UI surface for the app's timeline column: one post per event, each arranged out of the components of the timeline catalog.
///
/// Which events are posted, what each is called and how each post is arranged are decided here; how a component looks is the app's.
/// A car is named by its number and a driver by the name the feed spells, and the app looks up the one and formats the other.
///
/// What may be written is `data/a2ui/timeline.catalog.json`'s, which `Round.TestTimelineCatalog` holds this to; the app's `TimelineFeed.Catalog` reads it, and refuses a surface whole for one component or property it does not read, so a change to the catalog lands on both sides and under a new `catalogId`.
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

    /// The catalog's components, as this side builds them.
    pub enum Node with Eq {
        case Text(String)
        case Row(List[Node])
        case Column(List[Node])
        case Line(Option[String], List[Node])
        case CarAvatar(String)
        case RaceControlAvatar(Option[Flag])
        case CarLabel(String)
        case LapTime(Duration, Rating)
        case SegmentStrip(Segments)
        case DriverName(String)
        case Handover(String, String)
        case FastestLap(String, Option[Duration], Segments)
    }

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

    /// What a post reads off the round beside its event: the team each car on the grid runs for, and who drove each of a car's laps.
    pub type alias Field = {
        teams   = Map[String, String],
        drivers = Map[(String, Int32), String]
    }

    pub def field(metadata: Metadata, laps: List[Placed]): Field =
        {
            teams = metadata#startingGrid#entries
                |> List.foldLeft((acc, entry) -> Map.insert(entry#car#carNumber, entry#car#team, acc), Map.empty()),
            drivers = laps
                |> List.foldLeft((acc, placed) ->
                    Map.insert((placed#lap#car#carNumber, placed#lap#lapNumber), placed#lap#driver#name, acc), Map.empty())
        }

    /// One post per event, in the timeline's order.
    pub def posts(f: Field, timeline: List[Detailed]): List[Post] =
        timeline |> List.map(item -> post(f, item))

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

    /// A fastest lap is the class's, whether or not it is also the field's -- which is why the post says `Class Fastest Lap`.
    def body(f: Field, item: Detailed, onTheGrid: Bool): Node =
        match item#event#eventType {
            case EventType.Of(carNumber, CarEvent.DriverChange) if onTheGrid =>
                handover(f, carNumber, item#event#lap)
                    |> Option.getWithDefault(Node.Text(describe(item#event#eventType)))
            case EventType.Of(_, CarEvent.FastestLap) =>
                match item#detail {
                    case Some(d) => fastestLap(d)
                    case None    => Node.Text("Class Fastest Lap")
                }
            case other => Node.Text(describe(other))
        }

    /// The driver of the lap the change fell on, and of the car's next: the change is stamped on the last crossing the driver before made.
    /// Two laps one name drove are no handover, and the post says the generic line.
    def handover(f: Field, carNumber: String, lap: Option[Int32]): Option[Node] =
        forM(
            n        <- lap;
            before   <- Map.get((carNumber, n), f#drivers);
            after    <- Map.get((carNumber, n + 1), f#drivers);
            changed  <- if (before != after) Some(Node.Handover(before, after)) else None
        ) yield changed

    /// The segments are rated against the records as they stood when the lap was set, not as they stand at the app's clock: a post two hours old would otherwise be recoloured by a sector beaten since.
    def fastestLap(d: Detail): Node =
        let segments = match d#miniSectors {
            case Some(minis) =>
                Segments.MiniSectors(minis |> List.map(match (id, rated) -> (Motorsport.MiniSector.csvName(id), rate(rated))))
            case None =>
                Segments.Sectors(d#sectors |> List.map(match (sector, rated) -> (sectorName(sector), rate(rated))))
        };
        Node.FastestLap(d#driver, d#lap#time, segments)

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
            case EventType.Of(_, CarEvent.LeaderInPit)        => "Leader In Pit"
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
    /// A post's id is its place in the timeline, so a post keeps its id however far the app's clock has run.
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
                nodeComponents("${id}.body", p#body)
            case By.Frame(avatar, headline, author) =>
                component(id, "Post", moment ::: (
                    ("avatar", JString("${id}.avatar")) ::
                    ("headline", JString("${id}.headline")) ::
                    ("author", JString("${id}.author")) :: body)) ::
                nodeComponents("${id}.avatar", avatar) :::
                nodeComponents("${id}.headline", headline) :::
                nodeComponents("${id}.author", author) :::
                nodeComponents("${id}.body", p#body)
        }

    def nodeComponents(id: String, node: Node): List[Component] =
        match node {
            case Node.Text(s)               => component(id, "Text", ("text", JString(s)) :: Nil) :: Nil
            case Node.Row(children)         => container(id, "Row", Nil, children)
            case Node.Column(children)      => container(id, "Column", Nil, children)
            case Node.Line(separator, children) =>
                container(id, "Line", separator |> Option.map(s -> ("separator", JString(s))) |> Option.toList, children)
            case Node.CarAvatar(n)          => component(id, "CarAvatar", ("carNumber", JString(n)) :: Nil) :: Nil
            case Node.RaceControlAvatar(f)  =>
                component(id, "RaceControlAvatar", match f {
                    case Some(flag) => ("flag", JString(Motorsport.Flag.toString(flag))) :: Nil
                    case None       => Nil
                }) :: Nil
            case Node.CarLabel(n)           => component(id, "CarLabel", ("carNumber", JString(n)) :: Nil) :: Nil
            case Node.LapTime(t, r)         =>
                component(id, "LapTime", ("time", ms(t)) :: ("rating", JString(ratingName(r))) :: Nil) :: Nil
            case Node.SegmentStrip(segments) => component(id, "SegmentStrip", segmentsJson(segments)) :: Nil
            case Node.FastestLap(driver, time, segments) =>
                let timed = match time {
                    case Some(t) => ("time", ms(t)) :: Nil
                    case None    => Nil
                };
                component(id, "FastestLap", ("driver", JString(driver)) :: timed ::: segmentsJson(segments)) :: Nil
            case Node.DriverName(name)      => component(id, "DriverName", ("name", JString(name)) :: Nil) :: Nil
            case Node.Handover(before, after) =>
                component(id, "Handover", ("handedOver", JString(before)) :: ("tookOver", JString(after)) :: Nil) :: Nil
        }

    def container(id: String, name: String, properties: List[(String, Json)], children: List[Node]): List[Component] =
        let childIds = children |> List.zipWithIndex |> List.map(match (i, _) -> "${id}.${i}");
        component(id, name, List.append(properties, ("children", A2ui.ids(childIds)) :: Nil)) ::
        (List.zip(childIds, children) |> List.flatMap(match (childId, child) -> nodeComponents(childId, child)))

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
