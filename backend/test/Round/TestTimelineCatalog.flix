/// What `Round.TimelineFeed` writes, held to the catalog it is written for: `data/a2ui/timeline.catalog.json`.
///
/// The catalog names the A2UI `common_types.json` for a component's id and its children, as the spec requires; those references are resolved against `commonTypes`, the three of them the catalog names.
///
/// The check is the JSON Schema the catalog uses and no more -- `$ref`, `type`, `const`, `enum`, `properties`, `required`, `additionalProperties`, `items`, `minimum`, `dependentRequired`, `oneOf`, `allOf` and `not` -- and refuses a schema keyword it does not know, so the catalog cannot grow past what is checked without a test failing.
/// A component is checked as the A2UI envelope checks one: against the catalog's schema for it, with no property beside `id` that the schema does not declare.
pub mod Round.TestTimelineCatalog {

    use Motorsport.Flag.Flag
    use Motorsport.MiniSector.MiniSectorId
    use Motorsport.Sector.Sector
    use Motorsport.Timeline.{CarEvent, EventType}
    use Round.Render
    use Round.TimelineDetail.{Detail, Detailed, Rated}
    use Round.TimelineFeed
    use Util.Duration.Duration
    use Util.Files
    use Util.Json.Json

    // ------------------------------------------------------------ the schemas

    type alias Schemas = { catalog = Json, common = Json }

    def readJson(path: String): Json \ IO =
        match Files.readLines(path) {
            case Err(e)    => bug!("${path}: ${e}")
            case Ok(lines) =>
                match Util.Json.parse(List.join("\n", lines)) {
                    case Ok(json) => json
                    case Err(e)   => bug!("${path}: ${e}")
                }
        }

    def schemas(): Schemas \ IO =
        { catalog = readJson("../data/a2ui/timeline.catalog.json"), common = commonTypes() }

    /// A component id is a string, a child is one id, and a list of children is a list of ids or a template over the data model.
    def commonTypes(): Json =
        let text = List.join("", (
            "{ \"$defs\": {" ::
            "  \"ComponentId\": { \"type\": \"string\" }," ::
            "  \"Child\": { \"$ref\": \"#/$defs/ComponentId\" }," ::
            "  \"ChildList\": { \"oneOf\": [" ::
            "    { \"type\": \"array\", \"items\": { \"$ref\": \"#/$defs/ComponentId\" } }," ::
            "    { \"type\": \"object\"," ::
            "      \"properties\": { \"componentId\": { \"$ref\": \"#/$defs/ComponentId\" }, \"path\": { \"type\": \"string\" } }," ::
            "      \"required\": [\"componentId\", \"path\"], \"additionalProperties\": false }" ::
            "  ] }" ::
            "} }" :: Nil));
        match Util.Json.parse(text) {
            case Ok(json) => json
            case Err(e)   => bug!("commonTypes: ${e}")
        }

    def field(name: String, json: Json): Option[Json] =
        match json {
            case Json.JObject(fields) => Map.get(name, fields)
            case _                    => None
        }

    def keys(json: Json): List[String] =
        match json {
            case Json.JObject(fields) => Map.keysOf(fields) |> Set.toList
            case _                    => Nil
        }

    def strings(json: Option[Json]): List[String] =
        match json {
            case Some(Json.JArray(v)) =>
                Vector.toList(v) |> List.filterMap(j -> match j {
                    case Json.JString(s) => Some(s)
                    case _               => None
                })
            case _ => Nil
        }

    /// A pointer into one of the two documents: `#/...` is the document the reference is made in, `common_types.json#/...` the common types.
    def resolve(s: Schemas, inCommon: Bool, ref: String): (Bool, Json) =
        let (toCommon, pointer) = match String.splitOn({substr = "#"}, ref) {
            case "" :: p :: Nil                  => (inCommon, p)
            case "common_types.json" :: p :: Nil => (true, p)
            case _                               => bug!("a reference this check cannot follow: ${ref}")
        };
        let doc = if (toCommon) s#common else s#catalog;
        let found = String.splitOn({substr = "/"}, pointer)
            |> List.filter(segment -> segment != "")
            |> List.foldLeft((acc, segment) -> Option.flatMap(field(segment), acc), Some(doc));
        match found {
            case Some(schema) => (toCommon, schema)
            case None         => bug!("no schema at ${ref}")
        }

    def known(): List[String] =
        "$ref" :: "type" :: "const" :: "enum" :: "properties" :: "required" :: "additionalProperties" ::
        "items" :: "minimum" :: "dependentRequired" :: "oneOf" :: "allOf" :: "not" :: "description" :: Nil

    // ------------------------------------------------------------- the check

    /// Every way `value` falls short of `schema`; none is a value the schema takes.
    def check(s: Schemas, inCommon: Bool, schema: Json, value: Json, at: String): List[String] =
        match List.find(k -> not List.memberOf(k, known()), keys(schema)) {
            case Some(k) => bug!("a schema keyword this check does not know: ${k}")
            case None    =>
                List.flatten(
                    refOf(s, inCommon, schema, value, at) ::
                    typeOf(schema, value, at) ::
                    constOf(schema, value, at) ::
                    enumOf(schema, value, at) ::
                    objectOf(s, inCommon, schema, value, at) ::
                    itemsOf(s, inCommon, schema, value, at) ::
                    minimumOf(schema, value, at) ::
                    combinedOf(s, inCommon, schema, value, at) :: Nil
                )
        }

    def refOf(s: Schemas, inCommon: Bool, schema: Json, value: Json, at: String): List[String] =
        match field("$ref", schema) {
            case Some(Json.JString(ref)) =>
                let (refInCommon, target) = resolve(s, inCommon, ref);
                check(s, refInCommon, target, value, at)
            case _ => Nil
        }

    def typeOf(schema: Json, value: Json, at: String): List[String] =
        match (field("type", schema), value) {
            case (None, _)                                       => Nil
            case (Some(Json.JString("string")), Json.JString(_)) => Nil
            case (Some(Json.JString("object")), Json.JObject(_)) => Nil
            case (Some(Json.JString("array")), Json.JArray(_))   => Nil
            case (Some(Json.JString("number")), Json.JNumber(_)) => Nil
            case (Some(Json.JString("integer")), Json.JNumber(n)) =>
                if (String.contains({substr = "."}, BigDecimal.toPlainString(n))) "${at}: not a whole number" :: Nil else Nil
            case (Some(Json.JString(t)), _) => "${at}: not a ${t}" :: Nil
            case (Some(_), _)               => bug!("a type this check cannot read")
        }

    def constOf(schema: Json, value: Json, at: String): List[String] =
        match (field("const", schema), value) {
            case (None, _)                                       => Nil
            case (Some(Json.JString(c)), Json.JString(v)) if c == v => Nil
            case (Some(Json.JString(c)), _)                      => "${at}: not ${c}" :: Nil
            case (Some(_), _)                                    => bug!("a const this check cannot read")
        }

    def enumOf(schema: Json, value: Json, at: String): List[String] =
        match (field("enum", schema), value) {
            case (None, _)                 => Nil
            case (e, Json.JString(v)) if List.memberOf(v, strings(e)) => Nil
            case _                         => "${at}: not one of the enum" :: Nil
        }

    def objectOf(s: Schemas, inCommon: Bool, schema: Json, value: Json, at: String): List[String] =
        match value {
            case Json.JObject(fields) =>
                let declared = keys(field("properties", schema) |> Option.getWithDefault(Json.JObject(Map.empty())));
                let present = Map.keysOf(fields) |> Set.toList;
                let properties = present |> List.flatMap(k ->
                    match field("properties", schema) |> Option.flatMap(field(k)) {
                        case Some(p) => check(s, inCommon, p, Map.get(k, fields) |> Option.getWithDefault(Json.JNull), "${at}.${k}")
                        case None    => Nil
                    });
                let required = strings(field("required", schema))
                    |> List.filter(k -> not List.memberOf(k, present))
                    |> List.map(k -> "${at}: ${k} is missing");
                let additional = match field("additionalProperties", schema) {
                    case Some(Json.JBool(false)) =>
                        present |> List.filter(k -> not List.memberOf(k, declared)) |> List.map(k -> "${at}: ${k} is not declared")
                    case None => Nil
                    case _    => bug!("an additionalProperties this check cannot read")
                };
                let dependent = keys(field("dependentRequired", schema) |> Option.getWithDefault(Json.JObject(Map.empty())))
                    |> List.filter(k -> List.memberOf(k, present))
                    |> List.flatMap(k -> strings(field("dependentRequired", schema) |> Option.flatMap(field(k)))
                        |> List.filter(d -> not List.memberOf(d, present))
                        |> List.map(d -> "${at}: ${k} without ${d}"));
                List.flatten(properties :: required :: additional :: dependent :: Nil)
            case _ => Nil
        }

    def itemsOf(s: Schemas, inCommon: Bool, schema: Json, value: Json, at: String): List[String] =
        match (field("items", schema), value) {
            case (Some(items), Json.JArray(v)) =>
                Vector.toList(v) |> List.zipWithIndex |> List.flatMap(match (i, item) -> check(s, inCommon, items, item, "${at}[${i}]"))
            case _ => Nil
        }

    def minimumOf(schema: Json, value: Json, at: String): List[String] =
        match (field("minimum", schema), value) {
            case (Some(Json.JNumber(m)), Json.JNumber(n)) =>
                if (BigDecimal.toPlainString(n) |> String.startsWith({prefix = "-"}) and not (BigDecimal.toPlainString(m) |> String.startsWith({prefix = "-"})))
                    "${at}: below the minimum" :: Nil
                else Nil
            case _ => Nil
        }

    def combinedOf(s: Schemas, inCommon: Bool, schema: Json, value: Json, at: String): List[String] =
        let branches = name -> match field(name, schema) {
            case Some(Json.JArray(v)) => Vector.toList(v)
            case _                    => Nil
        };
        let allOf = branches("allOf") |> List.flatMap(b -> check(s, inCommon, b, value, at));
        let oneOf = match branches("oneOf") {
            case Nil => Nil
            case bs  =>
                let passing = bs |> List.filter(b -> List.isEmpty(check(s, inCommon, b, value, at))) |> List.length;
                if (passing == 1) Nil else "${at}: matches ${passing} of the oneOf branches, not one" :: Nil
        };
        let not_ = match field("not", schema) {
            case Some(n) => if (List.isEmpty(check(s, inCommon, n, value, at))) "${at}: matches what is refused" :: Nil else Nil
            case None    => Nil
        };
        List.flatten(allOf :: oneOf :: not_ :: Nil)

    /// A component as the envelope checks it: one of the catalog's, and nothing beside `id` its schema does not declare.
    def checkComponent(s: Schemas, component: Json): List[String] =
        let id = match field("id", component) {
            case Some(Json.JString(i)) => i
            case _                     => "(no id)"
        };
        match (field("id", component), field("component", component)) {
            case (Some(Json.JString(_)), Some(Json.JString(name))) =>
                match field("components", s#catalog) |> Option.flatMap(field(name)) {
                    case None         => "${id}: ${name} is no component of the catalog" :: Nil
                    case Some(schema) =>
                        let rest = match component {
                            case Json.JObject(fields) => Json.JObject(Map.remove("id", fields))
                            case other                => other
                        };
                        let declared = keys(field("properties", schema) |> Option.getWithDefault(Json.JObject(Map.empty())));
                        let undeclared = keys(rest) |> List.filter(k -> not List.memberOf(k, declared)) |> List.map(k -> "${id}: ${k} is not a property of ${name}");
                        undeclared ::: check(s, false, Json.JObject(Map.singleton("$ref", Json.JString("#/$defs/anyComponent"))), rest, id)
                }
            case _ => "${id}: a component carries an id and a component" :: Nil
        }

    /// Every component of every message of a JSON Lines surface, and the catalog every `createSurface` names.
    def checkJsonl(s: Schemas, jsonl: String): List[String] =
        jsonl
            |> String.splitOn({substr = "\n"})
            |> List.filter(l -> l != "")
            |> List.flatMap(line ->
                match Util.Json.parse(line) {
                    case Err(e)   => "not JSON: ${e}" :: Nil
                    case Ok(json) =>
                        let created = field("createSurface", json);
                        let catalog = match created |> Option.flatMap(field("catalogId")) {
                            case None                     => Nil
                            case Some(Json.JString(c)) if Some(Json.JString(c)) == field("catalogId", s#catalog) => Nil
                            case Some(_)                  => "a surface created under another catalog" :: Nil
                        };
                        let components = match (created, field("updateComponents", json)) {
                            case (Some(m), _) => field("components", m)
                            case (_, Some(m)) => field("components", m)
                            case _            => None
                        };
                        let checked = match components {
                            case Some(Json.JArray(v)) => Vector.toList(v) |> List.flatMap(checkComponent(s))
                            case _                    => Nil
                        };
                        catalog ::: checked
                })

    // ----------------------------------------------------------------- tests

    @Test
    def theCatalogIsTheOneTheFeedNames(): Unit \ {Assert, IO} =
        Assert.assertTrue(field("catalogId", schemas()#catalog) == Some(Json.JString(TimelineFeed.catalogId())));
        Assert.assertTrue(field("$id", schemas()#catalog) == Some(Json.JString(TimelineFeed.catalogId())))

    def rated(time: Int32, fastest: Int32, personalBest: Int32): Rated =
        {
            time = Some(Util.Duration.fromMillis(time)),
            fastest = Some(Util.Duration.fromMillis(fastest)),
            personalBest = Some(Util.Duration.fromMillis(personalBest))
        }

    def untimed(): Rated = { time = None, fastest = None, personalBest = None }

    def fastestLap(ms: Int32, carNumber: String, miniSectors: Option[List[(MiniSectorId, Rated)]]): Detailed =
        {
            event = { elapsed = Util.Duration.fromMillis(ms), eventType = EventType.Of(carNumber, CarEvent.FastestLap), lap = Some(2) },
            detail = Some({
                driver = "Kamui KOBAYASHI",
                lap = rated(90000, 90000, 90000),
                sectors = (Sector.S1, rated(30000, 30000, 30000)) :: (Sector.S2, rated(30000, 29000, 30000)) :: (Sector.S3, untimed()) :: Nil,
                miniSectors = miniSectors
            })
        }

    def at(ms: Int32, eventType: EventType, lap: Option[Int32]): Detailed =
        { event = { elapsed = Util.Duration.fromMillis(ms), eventType = eventType, lap = lap }, detail = None }

    /// The race lap counter of a field running a minute a lap, so the window's gap is
    /// the thirty seconds the stops below are written against.
    def lapsRunning(): List[(Duration, Duration)] =
        List.map(n -> (Util.Duration.fromMillis(n * 60 * 1000), Util.Duration.fromMillis(60 * 1000)),
            List.range(0, 120))

    /// One of every component the feed can write: the start, its name alone, a safety car the green flag lifted and a full course yellow the race ended under, a car on the grid and one off it, a car retiring and one taking the lead, a fastest lap timed to the sector and to the mini-sector, a battle three cars long, a pit window whose stop changed driver standing beside one that kept its driver, and windows of a lone stop, one that changed driver too and one that kept its driver.
    def everyKindOfPost(): List[TimelineFeed.Post] =
        let f = {
            drivers = Map.insert(("7", 1), "Kamui KOBAYASHI",
                Map.insert(("7", 2), "Mike CONWAY",
                    Map.insert(("7", 3), "Kamui KOBAYASHI",
                        Map.insert(("7", 4), "Mike CONWAY",
                            Map.insert(("7", 20), "Mike CONWAY",
                                Map.insert(("7", 21), "Mike CONWAY",
                                    Map.insert(("8", 4), "Kévin ESTRE",
                                        Map.insert(("8", 1), "Kévin ESTRE",
                                            Map.insert(("9", 1), "Nicklas NIELSEN", Map.empty()))))))))),
            lanes   = Map.insert(("7", 4), { time = Util.Duration.fromMillis(21000), crossedAt = Util.Duration.fromMillis(27000) },
                Map.insert(("8", 4), { time = Util.Duration.fromMillis(22000), crossedAt = Util.Duration.fromMillis(36000) },
                    Map.insert(("7", 21), { time = Util.Duration.fromMillis(23000), crossedAt = Util.Duration.fromMillis(83000) }, Map.empty()))),
            classes = Map.insert("7", "HYPERCAR", Map.empty()),
            raceLaps = lapsRunning()
        };
        TimelineFeed.posts(f,
            at(0, EventType.RaceStart, None) ::
            at(1000, EventType.Flag(Flag.SafetyCar), None) ::
            at(1500, EventType.Flag(Flag.GreenFlag), None) ::
            at(2500, EventType.Of("8", CarEvent.Battle("7", 150)), Some(1)) ::
            at(2800, EventType.Of("9", CarEvent.Battle("8", 90)), Some(1)) ::
            at(3000, EventType.Of("99", CarEvent.Retired), Some(1)) ::
            at(3500, EventType.Of("8", CarEvent.OvertakeForLead("7")), Some(1)) ::
            fastestLap(4000, "7", None) ::
            fastestLap(5000, "7", Some((MiniSectorId.SCL2, rated(8000, 8000, 8000)) :: (MiniSectorId.Z4, untimed()) :: Nil)) ::
            at(6000, EventType.Of("7", CarEvent.PitStop), Some(3)) ::
            at(14000, EventType.Of("8", CarEvent.PitStop), Some(3)) ::
            at(60000, EventType.Of("7", CarEvent.PitStop), Some(20)) ::
            at(90000, EventType.Of("7", CarEvent.Finished), Some(30)) ::
            at(92000, EventType.Of("8", CarEvent.Finished), Some(30)) ::
            at(93000, EventType.Flag(Flag.FullCourseYellow), None) ::
            Nil)

    @Test
    def everyComponentTheFeedWritesIsTheCatalogs(): Unit \ {Assert, IO} =
        let problems = checkJsonl(schemas(), Render.renderTimelineJsonl(everyKindOfPost()));
        Assert.assertTrue(problems == Nil)

    /// The kept rounds' files are what the app is tested against, so they are held to the catalog as they stand.
    @Test
    def theKeptRoundsAreWrittenInTheCatalog(): Unit \ {Assert, IO} =
        let s = schemas();
        let problems = ("le_mans_24h" :: "cota_6h" :: Nil) |> List.flatMap(id ->
            match Files.readLines("../app/static/wec/2025/${id}_timeline.jsonl") {
                case Ok(lines) => checkJsonl(s, List.join("\n", lines))
                case Err(e)    => "${id}: ${e}" :: Nil
            });
        Assert.assertTrue(problems == Nil)

    /// The check refuses what the catalog refuses, so a pass above is not a check that passes everything.
    @Test
    def theCatalogRefusesWhatTheAppRefuses(): Unit \ {Assert, IO} =
        let s = schemas();
        let refused = json -> match Util.Json.parse(json) {
            case Ok(c)  => not List.isEmpty(checkComponent(s, c))
            case Err(_) => false
        };
        Assert.assertTrue(refused("{ \"id\": \"a\", \"component\": \"Text\", \"text\": { \"@path\": \"/x\" } }"));
        Assert.assertTrue(refused("{ \"id\": \"a\", \"component\": \"Feed\", \"empty\": \"e\", \"end\": \"n\", \"children\": { \"componentId\": \"b\", \"path\": \"/p\" } }"));
        Assert.assertTrue(refused("{ \"id\": \"a\", \"component\": \"FastestLap\", \"driver\": \"d\", \"grain\": \"laps\", \"cells\": [] }"));
        Assert.assertTrue(refused("{ \"id\": \"a\", \"component\": \"FastestLap\", \"driver\": \"d\", \"grain\": \"sectors\", \"cells\": [{ \"name\": \"S1\", \"time\": 1 }] }"));
        Assert.assertTrue(refused("{ \"id\": \"a\", \"component\": \"RaceControlAvatar\" }"));
        Assert.assertTrue(refused("{ \"id\": \"a\", \"component\": \"Text\", \"text\": \"t\", \"colour\": \"red\" }"));
        Assert.assertTrue(refused("{ \"id\": \"a\", \"component\": \"PitWindow\", \"stops\": [{ \"carNumber\": \"7\", \"enteredAt\": 1, \"handedOver\": \"A\" }] }"));
        Assert.assertTrue(refused("{ \"id\": \"a\", \"component\": \"PitWindow\", \"stops\": [{ \"carNumber\": \"7\", \"enteredAt\": 1, \"driver\": \"B\" }] }"));
        Assert.assertTrue(not refused("{ \"id\": \"a\", \"component\": \"PitWindow\", \"stops\": [{ \"carNumber\": \"7\", \"enteredAt\": 1, \"lap\": 3, \"laneTime\": 39401, \"driver\": \"B\" }] }"));
        Assert.assertTrue(refused("{ \"id\": \"a\", \"component\": \"PitWindow\", \"stops\": [{ \"carNumber\": \"7\", \"enteredAt\": 1, \"lap\": 3, \"laneTime\": 39401 }] }"));
        Assert.assertTrue(refused("{ \"id\": \"a\", \"component\": \"PitWindow\", \"stops\": [{ \"carNumber\": \"7\", \"enteredAt\": 1, \"laneTime\": 39401, \"driver\": \"B\" }] }"));
        Assert.assertTrue(refused("{ \"id\": \"a\", \"component\": \"Lap\" }"));
        Assert.assertTrue(refused("{ \"id\": \"a\", \"component\": \"LeadTaken\", \"lap\": 1 }"));
        Assert.assertTrue(refused("{ \"id\": \"a\", \"component\": \"Neutralisation\", \"until\": 1 }"));
        Assert.assertTrue(refused("{ \"id\": \"a\", \"component\": \"PitStop\", \"laneTime\": 39401, \"driver\": \"B\" }"));
        Assert.assertTrue(refused("{ \"id\": \"a\", \"component\": \"PitWindow\", \"stops\": [{ \"carNumber\": \"7\", \"enteredAt\": 1 }] }"));
        Assert.assertTrue(not refused("{ \"id\": \"a\", \"component\": \"PitWindow\", \"stops\": [{ \"carNumber\": \"7\", \"enteredAt\": 1, \"lap\": 3, \"laneTime\": 39401, \"handedOver\": \"A\", \"driver\": \"B\" }] }"));
        Assert.assertTrue(refused("{ \"id\": \"a\", \"component\": \"PitWindow\", \"stops\": [{ \"carNumber\": \"7\", \"enteredAt\": 1, \"driver\": \"B\", \"tookOver\": \"A\" }] }"));
        Assert.assertTrue(refused("{ \"id\": \"a\", \"component\": \"Finish\", \"finishers\": [{ \"carNumber\": \"7\" }] }"));
        Assert.assertTrue(not refused("{ \"id\": \"a\", \"component\": \"Finish\", \"finishers\": [{ \"carNumber\": \"7\", \"crossedAt\": 1 }] }"));
        Assert.assertTrue(refused("{ \"id\": \"a\", \"component\": \"CarPost\", \"elapsed\": 1, \"carNumber\": \"7\", \"body\": \"b\" }"));
        Assert.assertTrue(not refused("{ \"id\": \"a\", \"component\": \"CarPost\", \"elapsed\": 1, \"headline\": \"h\", \"carNumber\": \"7\" }"));
        Assert.assertTrue(refused("{ \"id\": \"a\", \"component\": \"Marquee\" }"));
        Assert.assertTrue(not refused("{ \"id\": \"a\", \"component\": \"Text\", \"text\": \"t\" }"))

}
