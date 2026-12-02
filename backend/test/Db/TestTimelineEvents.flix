pub mod Db.TestTimelineEvents {

    use Db.Schema
    use Db.TimelineEvents
    use Db.TimelineEvents.EventRow
    use Motorsport.Timeline
    use Motorsport.Timeline.CarEvent
    use Motorsport.Timeline.Event
    use Motorsport.Timeline.EventType
    use Motorsport.Flag.Flag

    def at(ms: Int32, eventType: EventType): Event =
        { elapsed = Util.Duration.fromMillis(ms), eventType = eventType, lap = None }

    /// One of each, which is what the row has to carry between them.
    def oneOfEach(): List[Event] =
        at(0, EventType.RaceStart) ::
        at(600, EventType.Flag(Flag.FullCourseYellow)) ::
        at(800, EventType.Flag(Flag.SafetyCar)) ::
        at(850, EventType.Flag(Flag.RedFlag)) ::
        at(900, EventType.Flag(Flag.GreenFlag)) ::
        at(1000, EventType.Of("7", CarEvent.OvertakeForLead)) ::
        at(1200, EventType.Of("8", CarEvent.LeaderInPit)) ::
        at(1300, EventType.Of("7", CarEvent.Battle("8", 150))) ::
        at(1200, EventType.Of("8", CarEvent.FastestLap)) ::
        at(1200, EventType.Of("8", CarEvent.DriverChange)) ::
        at(4000, EventType.Of("8", CarEvent.Retired)) ::
        at(5000, EventType.Of("7", CarEvent.Finished)) ::
        Nil

    /// What an event is written as, comparable where the record is not.
    def line(event: Event): (Int32, String, Option[String], Option[String], Option[Int32], Option[Int32]) =
        let p = Timeline.parts(event);
        (Util.Duration.millis(event#elapsed), p#event, p#carNumber, p#otherCar, p#closingMs, p#lap)

    // ------------------------------------------------------------ the rows

    @Test
    def theEventsAreNumberedFromNoughtInOrder(): Unit \ Assert =
        let rows = TimelineEvents.fromEvents(3, oneOfEach());
        Assert.assertTrue(rows |> List.map(r -> r#seq) == List.range(0, 12));
        Assert.assertTrue(rows |> List.forAll(r -> r#roundId == 3))

    /// Compared as the parts the event is written out as.
    @Test
    def aRowReadsBackAsTheEventItWasMadeFrom(): Unit \ Assert =
        let readBack = TimelineEvents.fromEvents(1, oneOfEach())
            |> List.map(TimelineEvents.toEvent)
            |> List.sequence;
        match readBack {
            case Some(events) =>
                Assert.assertTrue(List.map(line, events) == List.map(line, oneOfEach()))
            case None => Assert.assertTrue(false)
        }

    @Test
    def onlyTheRaceStartAndTheFlagsCarryNoCar(): Unit \ Assert =
        let rows = TimelineEvents.fromEvents(1, oneOfEach());
        Assert.assertTrue(rows |> List.filter(r -> Option.isEmpty(r#carNumber))
            |> List.map(r -> r#event) ==
                "raceStart" :: "fullCourseYellow" :: "safetyCar" :: "redFlag" :: "greenFlag" :: Nil)

    /// What a row would read as had it got past the column's check, which is
    /// `Motorsport.Timeline.names`.
    @Test
    def aNameNoEventAnswersToSpellsNone(): Unit \ Assert =
        let row = {
            roundId = 1, seq = 0, elapsedMs = 0, event = "slowZone",
            carNumber = Some("7"), otherCar = None, closingMs = None, lapNumber = None
        };
        Assert.assertTrue(Option.isEmpty(TimelineEvents.toEvent(row)));
        Assert.assertTrue(not List.memberOf("slowZone", Timeline.names()))

    /// The lap an event fell on, written into the row by `parts` and read back
    /// by `toEvent`.
    @Test
    def theLapAnEventFellOnSurvivesTheRow(): Unit \ Assert =
        let event = {
            elapsed = Util.Duration.fromMillis(1200),
            eventType = EventType.Of("8", CarEvent.FastestLap),
            lap = Some(37)
        };
        let rows = TimelineEvents.fromEvents(1, event :: Nil);
        Assert.assertTrue(List.map(r -> r#lapNumber, rows) == Some(37) :: Nil);
        Assert.assertTrue(line(event) == (1200, "fastestLap", Some("8"), None, None, Some(37)));
        match List.head(rows) |> Option.flatMap(TimelineEvents.toEvent) {
            case Some(readBack) =>
                Assert.assertTrue(readBack#lap == Some(37));
                Assert.assertTrue(Util.Duration.format(readBack#elapsed) == "1.200")
            case None => Assert.assertTrue(false)
        }

    /// An event that fell on no lap carries no `lap` at all.
    @Test
    def anEventOnNoLapCarriesNoLap(): Unit \ Assert =
        Assert.assertTrue(line(at(600, EventType.Flag(Flag.FullCourseYellow))) == (600, "fullCourseYellow", None, None, None, None));
        Assert.assertTrue(List.forAll(r -> Option.isEmpty(r#lapNumber),
            TimelineEvents.fromEvents(1, oneOfEach())))

    /// The car a battle names and the rate it is closing at are the row's fifth and
    /// sixth fields, and come back: a row that lost them would spell no event at all.
    @Test
    def theCarABattleNamesSurvivesTheRow(): Unit \ Assert =
        let battle = at(1300, EventType.Of("7", CarEvent.Battle("8", 150)));
        let rows = TimelineEvents.fromEvents(1, battle :: Nil);
        Assert.assertTrue(List.map(r -> r#otherCar, rows) == Some("8") :: Nil);
        Assert.assertTrue(List.map(r -> r#closingMs, rows) == Some(150) :: Nil);
        Assert.assertTrue(line(battle) == (1300, "battle", Some("7"), Some("8"), Some(150), None));
        match List.head(rows) |> Option.flatMap(TimelineEvents.toEvent) {
            case Some(readBack) => Assert.assertTrue(line(readBack) == line(battle))
            case None           => Assert.assertTrue(false)
        }

    // --------------------------------------------------------------- schema

    @Test
    def theCheckAllowsExactlyTheNamesTheEventsGoBy(): Unit \ Assert =
        let written = TimelineEvents.fromEvents(1, oneOfEach()) |> List.map(r -> r#event);
        Assert.assertTrue(List.sort(written) == List.sort(Timeline.names()))

    @Test
    def theKeyIsOverColumnsTheTableDeclares(): Unit \ Assert =
        Assert.assertTrue(
            TimelineEvents.primaryKey()
                |> List.forAll(c -> List.memberOf(c#name, TimelineEvents.columnNames()))
        )

}
