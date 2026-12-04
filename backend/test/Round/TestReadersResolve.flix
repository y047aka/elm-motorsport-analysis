/// Every reader of a round, named, sent against the schema the round was created in, and each made to answer with a row: a reader that answers with nothing never runs the projection it reads with.
/// Which statements are written, and what a name that drifted off a table is answered with, is `backend/README.md`'s.
pub mod Round.TestReadersResolve {

    use Motorsport.Calendar.Entry
    use Motorsport.Timeline
    use Motorsport.Wec.RawLap
    use Round.TestSupport
    use Round.TestRows

    def entry(): Entry =
        { season = 2025, id = "test", date = "2025-01-01", name = "test", circuit = None }

    /// The feed's `DRIVER_NUMBER` column, which is what the pipeline reads the seat by -- the name is read by the app, the number by the pipeline.
    def driverNumberOf(name: String): String = match name {
        case "Driver B" => "2"
        case "Driver C" => "3"
        case _          => "1"
    }

    def lap(num: String, driver: String, lapNumber: Int32, lapTime: String, elapsed: String, flag: String, crossing: String, pit: String): RawLap =
        TestRows.lap(("NUMBER", num) :: ("DRIVER_NUMBER", driverNumberOf(driver)) :: ("LAP_NUMBER", "${lapNumber}") ::
            ("LAP_TIME", lapTime) :: ("ELAPSED", elapsed) :: ("CROSSING_FINISH_LINE_IN_PIT", crossing) ::
            ("PIT_TIME", pit) :: ("DRIVER_NAME", driver) :: ("FLAG_AT_FL", flag) :: Nil)

    /// Two cars, three laps each, and one event of every kind the timeline counts: a car that boxes, a fastest lap, and a lead that changes hands on the track.
    /// The car that loses the lead crosses that lap on track, which is what makes the overtake one rather than a car that simply stopped.
    def laps(): List[RawLap] =
        lap("7", "Driver A", 1, "60.000", "1:00.000", "GF", "", "") ::
        lap("8", "Driver B", 1, "62.000", "1:02.000", "GF", "", "") ::
        lap("7", "Driver C", 2, "61.000", "2:01.000", "GF", "B", "10.000") ::
        lap("8", "Driver B", 2, "63.000", "2:03.000", "GF", "", "") ::
        lap("7", "Driver C", 3, "64.000", "3:05.000", "FCY", "", "") ::
        lap("8", "Driver B", 3, "60.500", "3:03.500", "FCY", "", "") ::
        Nil

    /// How many events of one kind the round made.
    ///
    /// A reader that answers with no rows never runs the projection it reads with, so the fixture has to make one event of every kind the timeline counts: the count is what says each of those three readers was sent, answered, and read.
    def countOf(kind: Timeline.CarEvent -> Bool, events: List[Timeline.Event]): Int32 =
        List.filter(event -> match event#eventType {
            case Timeline.EventType.Of(_, one) => kind(one)
            case _                             => false
        }, events) |> List.length

    def isOvertake(e: Timeline.CarEvent): Bool =
        match e {
            case Timeline.CarEvent.OvertakeForLead(_) => true
            case _                                    => false
        }

    /// The readers, in the order the round is assembled.
    @Test
    def everyReaderResolvesAgainstTheSchemaItReads(): Unit \ Assert + IO =
        let seen = TestSupport.onRound(entry(), laps(), () -> {
            let seats = Round.Drivers.read(entry());
            let index = Round.Index.read(entry(), seats);
            discard Round.Cars.loaded(entry());
            discard Round.Laps.loaded(entry());
            discard Round.Summary.read(entry(), seats);
            discard Round.Summary.particulars(entry());
            discard Round.TimelineDetail.detailed(entry(), seats, index);
            discard Cli.Load.Validation.detect(entry());
            {
                cars   = Map.size(Round.Cars.read(entry())),
                laps   = List.length(Round.Laps.read(entry(), seats)),
                flags  = List.length(Round.Index.flags(entry())),
                events = Round.Timeline.read(entry())
            }
        });
        let events = seen#events;
        Assert.assertTrue(seen#cars == 2 and seen#laps == 6);
        Assert.assertTrue(seen#flags == 1 and List.length(events) == 8);
        Assert.assertTrue(
            countOf(isOvertake, events) >= 1
                and countOf(e -> e == Timeline.CarEvent.PitStop, events) >= 1
                and countOf(e -> e == Timeline.CarEvent.FastestLap, events) >= 1)

}
