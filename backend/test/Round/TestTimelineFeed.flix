pub mod Round.TestTimelineFeed {

    use Motorsport.Calendar.Entry
    use Motorsport.Flag.Flag
    use Motorsport.Timeline.{CarEvent, EventType}
    use Motorsport.Wec.RawLap
    use Round.Drivers
    use Round.TimelineFeed
    use Round.TimelineFeed.Node
    use oj::OrderedJson.Json
    use Round.Index
    use Round.Laps
    use Round.Render
    use Round.TestSupport
    use Round.TestRows
    use Round.Timeline
    use Round.TimelineDetail
    use Util.Duration.Duration

    /// The race lap counter of a field running `lapMillis` a lap from the start, far
    /// enough to reach every moment the tests post at. The window thresholds are read
    /// off it, so a test's seconds mean what they mean against a lap.
    def lapsRunning(lapMillis: Int32): List[(Duration, Duration)] =
        List.map(n -> (Util.Duration.fromMillis(n * lapMillis), Util.Duration.fromMillis(lapMillis)),
            List.range(0, 120))

    def noField(): TimelineFeed.LapFacts =
        { drivers = Map.empty(), lanes = Map.empty(), classes = Map.empty(), raceLaps = lapsRunning(60 * 1000) }

    /// A post's body as it is written, which is what two bodies are compared by: see `Node`.
    def written(body: Option[Node]): Option[Json] =
        Option.map(TimelineFeed.nodeJson, body)

    def writtenAll(bodies: List[Option[Node]]): List[Option[Json]] =
        List.map(written, bodies)

    def ms(n: Int32): Duration = Util.Duration.fromMillis(n)

    def at(ms: Int32, eventType: EventType, lap: Option[Int32]): TimelineDetail.Detailed =
        { event = { elapsed = Util.Duration.fromMillis(ms), eventType = eventType, lap = lap }, detail = None }

    /// A post's id is its place among the posts, so it is the same however far the clock has run.
    @Test
    def aPostIsNamedByItsPlaceInTheTimeline(): Unit \ Assert =
        let lines = TimelineFeed.posts(noField(), at(0, EventType.RaceStart, None) :: at(1, EventType.Flag(Flag.SafetyCar), None) :: Nil)
            |> Render.renderTimelineJsonl
            |> String.splitOn({substr = "\n"});
        Assert.assertTrue(lineHolding("{ \"id\": \"p0\", \"component\": \"Post\"", lines));
        Assert.assertTrue(lineHolding("{ \"id\": \"p1\", \"component\": \"Post\"", lines))

    /// The start and the green flag are headed by their names, and the name is all there is:
    /// no car, no body.
    @Test
    def theStartAndTheGreenFlagAreTheirNamesAlone(): Unit \ Assert =
        let posts = TimelineFeed.posts(noField(), at(0, EventType.RaceStart, None) :: at(1, EventType.Flag(Flag.GreenFlag), None) :: Nil);
        Assert.assertTrue(List.map(p -> (p#headline, p#car, written(p#body)), posts) ==
            ("Race Start", None, None) :: ("Green Flag", None, None) :: Nil)

    /// A flag that neutralised the race holds from when it was shown until the next flag,
    /// whichever that was: a full course yellow a safety car took over from ends there.
    @Test
    def aNeutralisationHoldsUntilTheNextFlag(): Unit \ Assert =
        let posts = TimelineFeed.posts(noField(),
            at(1000, EventType.Flag(Flag.FullCourseYellow), None) ::
            at(2000, EventType.Of("7", CarEvent.FastestLap), Some(3)) ::
            at(3000, EventType.Flag(Flag.SafetyCar), None) ::
            at(9000, EventType.Flag(Flag.GreenFlag), None) :: Nil);
        Assert.assertTrue(writtenAll(List.map(p -> p#body, posts)) == writtenAll(
            Some(Node.Neutralisation({ since = ms(1000), until = Some(ms(3000)) })) ::
            None ::
            Some(Node.Neutralisation({ since = ms(3000), until = Some(ms(9000)) })) ::
            None :: Nil))

    /// A flag the race ended under was never lifted.
    @Test
    def aNeutralisationTheRaceEndedUnderHasNoEnd(): Unit \ Assert =
        let posts = TimelineFeed.posts(noField(), at(1000, EventType.Flag(Flag.RedFlag), None) :: Nil);
        Assert.assertTrue(writtenAll(List.map(p -> p#body, posts)) ==
            writtenAll(Some(Node.Neutralisation({ since = ms(1000), until = None })) :: Nil))

    /// A retirement is its car's post, and says the lap the car got no further than: how far
    /// it got is the news.
    @Test
    def aRetirementIsTheCarsPostAndTheLapItStoppedOn(): Unit \ Assert =
        match TimelineFeed.posts(noField(), at(0, EventType.Of("7", CarEvent.Retired), Some(3)) :: Nil) {
            case p :: Nil =>
                Assert.assertTrue(p#car == Some("7"));
                Assert.assertTrue(p#headline == "Retired");
                Assert.assertTrue(written(p#body) == written(Some(Node.Lap(3))))
            case _ => Assert.assertTrue(false)
        }

    /// An overtake for the lead says whom the car took it from, and on which lap.
    @Test
    def anOvertakeForLeadSaysWhomFromAndItsLap(): Unit \ Assert =
        match TimelineFeed.posts(noField(), at(0, EventType.Of("7", CarEvent.OvertakeForLead("8")), Some(41)) :: Nil) {
            case p :: Nil =>
                Assert.assertTrue((p#headline, p#car) == ("Overtake for Lead", Some("7")));
                Assert.assertTrue(written(p#body) == written(Some(Node.LeadTaken({ takenFrom = "8", lap = 41 }))))
            case _ => Assert.assertTrue(false)
        }

    /// A stop the two laps either side name one driver for still names that driver: the post
    /// stands under whoever drives the car next.
    @Test
    def aStopThatKeptItsDriverNamesTheDriverItKept(): Unit \ Assert =
        let f = {
            drivers = Map.insert(("7", 1), "Kamui KOBAYASHI", Map.insert(("7", 2), "Kamui KOBAYASHI", Map.empty())),
            lanes   = Map.insert(("7", 2), { time = ms(30000), crossedAt = ms(30000) }, Map.empty()),
            classes = Map.empty(),
            raceLaps = lapsRunning(60 * 1000)
        };
        match TimelineFeed.posts(f, stopAt(0, "7", 1) :: Nil) {
            case p :: Nil => Assert.assertTrue(written(p#body) == written(Some(Node.PitWindow(
                stop("7", 0, { lap = 1, laneTime = ms(30000), cameInUnder = Some("Kamui KOBAYASHI"), driver = "Kamui KOBAYASHI" }) :: Nil))))
            case _        => Assert.assertTrue(false)
        }

    // ------------------------------------------------------------ pit windows

    def stopAt(ms: Int32, car: String, lap: Int32): TimelineDetail.Detailed =
        at(ms, EventType.Of(car, CarEvent.PitStop), Some(lap))

    def stop(carNumber: String, enteredAt: Int32, laps: TimelineFeed.StopLaps): TimelineFeed.Stop =
        { carNumber = carNumber, enteredAt = ms(enteredAt), laps = laps }

    /// A field whose cars 5 to 9 name a driver and a lane's time on every lap up to the
    /// twentieth, as the feed names the driver of every lap and the round times every stop: a
    /// stop reads its out-lap. The field runs `lapMillis` a lap.
    ///
    /// Each of `turns` says where a car turns into the lane and how long the lane keeps it --
    /// the pair the stop's instant is read from, the car coming back over the line at the one
    /// plus the other. A stop whose car is not listed stands at its own lap's end.
    def drivenLapping(lapMillis: Int32, turns: List[(String, Int32, Int32, Int32)]): TimelineFeed.LapFacts =
        let laps = List.range(5, 10) |> List.flatMap(car -> List.range(1, 21) |> List.map(lap -> ("${car}", lap)));
        {
            drivers = laps |> List.map(at -> (at, "Driver ${fst(at)}")) |> List.toMap,
            lanes   = List.foldLeft((acc, t) -> match t {
                          case (car, lap, turnsAt, laneMillis) => Map.insert((car, lap + 1),
                              { time = ms(laneMillis), crossedAt = ms(turnsAt + laneMillis) }, acc)
                      },
                      laps |> List.map(at -> (at, { time = ms(30000), crossedAt = ms(snd(at) * lapMillis) })) |> List.toMap,
                      turns),
            classes = Map.empty(),
            raceLaps = lapsRunning(lapMillis)
        }

    /// `drivenLapping` at the field's ordinary minute a lap.
    def driven(turns: List[(String, Int32, Int32, Int32)]): TimelineFeed.LapFacts =
        drivenLapping(60 * 1000, turns)

    def stopsOf(posts: List[TimelineFeed.Post]): List[Int32] =
        posts |> List.map(p -> match p#body {
            case Some(Node.PitWindow(stops)) => List.length(stops)
            case _                           => 0
        })

    /// A stop turning in while a car is still down the lane joins its window, and the window
    /// stands at the first of them: when the wave began is the news.
    @Test
    def stopsWhileTheLaneIsHeldAreOneWindowAtTheirFirstTurn(): Unit \ Assert =
        let posts = TimelineFeed.posts(driven(("5", 12, 600000, 30000) :: ("6", 12, 620000, 30000) :: ("8", 12, 645000, 30000) :: Nil),
            stopAt(600000, "5", 12) :: stopAt(620000, "6", 12) :: stopAt(645000, "8", 12) :: Nil);
        Assert.assertTrue(List.length(posts) == 1);
        Assert.assertTrue(List.map(p -> p#elapsed, posts) == Util.Duration.fromMillis(600000) :: Nil);
        Assert.assertTrue(stopsOf(posts) == 3 :: Nil)

    /// A stop turning in after the lane is free opens its own window. A window is headed alike
    /// however many stops it holds, so its headline says nothing of the stops still to come.
    @Test
    def aStopAfterTheLaneIsFreeOpensAWindowHeadedAlike(): Unit \ Assert =
        let posts = TimelineFeed.posts(driven(("5", 12, 600000, 30000) :: ("6", 12, 620000, 30000) :: ("8", 12, 680000, 30000) :: Nil),
            stopAt(600000, "5", 12) :: stopAt(620000, "6", 12) :: stopAt(680000, "8", 12) :: Nil);
        Assert.assertTrue(List.map(p -> p#elapsed, posts) == Util.Duration.fromMillis(600000) :: Util.Duration.fromMillis(680000) :: Nil);
        Assert.assertTrue(stopsOf(posts) == 2 :: 1 :: Nil);
        Assert.assertTrue(List.map(p -> (p#headline, p#car), posts) ==
            ("Pit Stop", None) :: ("Pit Stop", None) :: Nil)

    /// It is the lane that gathers the wave, and no reading of how fast the field laps: the same
    /// three stops are two waves however long the field's lap is, and the third joins as soon as
    /// a car is still down the lane when it turns in.
    @Test
    def theLaneIsWhatGathersTheWave(): Unit \ Assert =
        let stops = stopAt(600000, "5", 12) :: stopAt(620000, "6", 12) :: stopAt(680000, "8", 12) :: Nil;
        let quiet = ("5", 12, 600000, 30000) :: ("6", 12, 620000, 30000) :: ("8", 12, 680000, 30000) :: Nil;
        Assert.assertTrue(stopsOf(TimelineFeed.posts(driven(quiet), stops)) == 2 :: 1 :: Nil);
        Assert.assertTrue(stopsOf(
            TimelineFeed.posts(drivenLapping(3 * 60 * 1000, quiet), stops)) == 2 :: 1 :: Nil);
        // Car 6 keeps the lane until 11:20, so car 8 turns into a lane still held.
        let held = ("5", 12, 600000, 30000) :: ("6", 12, 620000, 80000) :: ("8", 12, 680000, 30000) :: Nil;
        Assert.assertTrue(stopsOf(
            TimelineFeed.posts(drivenLapping(2 * 60 * 1000, held), stops)) == 3 :: Nil)

    /// The lane gathers the wave, not the crossing that opened the pit lap: two cars a lap of
    /// crossings apart turn in together and are one wave, standing at the turn they share, while
    /// two cars that cross together and turn a gap apart are two waves.
    @Test
    def theLaneGathersTheWaveNotTheCrossing(): Unit \ Assert =
        let together = TimelineFeed.posts(driven(("5", 12, 660000, 30000) :: ("6", 13, 665000, 30000) :: Nil),
            stopAt(600000, "5", 12) :: stopAt(660000, "6", 13) :: Nil);
        Assert.assertTrue(List.map(p -> p#elapsed, together) == Util.Duration.fromMillis(660000) :: Nil);
        Assert.assertTrue(stopsOf(together) == 2 :: Nil);
        let apart = TimelineFeed.posts(driven(("5", 12, 660000, 30000) :: ("6", 12, 720000, 30000) :: Nil),
            stopAt(600000, "5", 12) :: stopAt(605000, "6", 12) :: Nil);
        Assert.assertTrue(List.map(p -> p#elapsed, apart) ==
            Util.Duration.fromMillis(660000) :: Util.Duration.fromMillis(720000) :: Nil);
        Assert.assertTrue(stopsOf(apart) == 1 :: 1 :: Nil)

    /// A stop the lane kept longer than the field took a lap is the car's own delay: it stands
    /// as a post of its own, headed as what it was, and the wave closes over it.
    @Test
    def aStopTheLaneKeepsStandsApartFromTheWave(): Unit \ Assert =
        let f = {
            drivers = Map.insert(("5", 13), "Driver 5",
                Map.insert(("6", 13), "Driver 6",
                    Map.insert(("8", 13), "Driver 8", Map.empty()))),
            lanes   = Map.insert(("5", 13), { time = ms(30000), crossedAt = ms(630000) },
                Map.insert(("6", 13), { time = ms(90000), crossedAt = ms(705000) },
                    Map.insert(("8", 13), { time = ms(30000), crossedAt = ms(655000) }, Map.empty()))),
            classes = Map.empty(),
            raceLaps = lapsRunning(60 * 1000)
        };
        let posts = TimelineFeed.posts(f,
            stopAt(600000, "5", 12) :: stopAt(615000, "6", 12) :: stopAt(625000, "8", 12) :: Nil);
        Assert.assertTrue(List.map(p -> p#elapsed, posts) ==
            Util.Duration.fromMillis(600000) :: Util.Duration.fromMillis(615000) :: Nil);
        Assert.assertTrue(List.map(p -> p#headline, posts) == "Pit Stop" :: "Long Stop" :: Nil);
        Assert.assertTrue(stopsOf(posts) == 2 :: 1 :: Nil);
        Assert.assertTrue(writtenAll(List.map(p -> p#body, posts)) == writtenAll(
            Some(Node.PitWindow(stop("5", 600000, { lap = 12, laneTime = ms(30000), cameInUnder = None, driver = "Driver 5" }) ::
                stop("8", 625000, { lap = 12, laneTime = ms(30000), cameInUnder = None, driver = "Driver 8" }) :: Nil)) ::
            Some(Node.PitWindow(stop("6", 615000, { lap = 12, laneTime = ms(90000), cameInUnder = None, driver = "Driver 6" }) :: Nil)) ::
            Nil))

    /// A window closes when the lane falls quiet, or when it has run a lap and a half --
    /// and a lap and a half of a field that laps in three minutes holds the five stops a
    /// stint end arrives over.
    @Test
    def aWaveTheFieldKeepsJoiningStaysOneWindow(): Unit \ Assert =
        let posts = TimelineFeed.posts(drivenLapping(3 * 60 * 1000,
                ("5", 3, 0, 30000) :: ("6", 3, 29000, 30000) :: ("7", 4, 58000, 30000) ::
                ("8", 4, 87000, 30000) :: ("9", 4, 95000, 30000) :: Nil),
            stopAt(0, "5", 3) :: stopAt(29000, "6", 3) :: stopAt(58000, "7", 4) ::
            stopAt(87000, "8", 4) :: stopAt(95000, "9", 4) :: Nil);
        Assert.assertTrue(stopsOf(posts) == 5 :: Nil)

    /// A lone stop carries the lane's time as any window's stop does.
    @Test
    def aLoneStopCarriesTheLanesTime(): Unit \ Assert =
        let f = {
            drivers = Map.insert(("8", 13), "Antonio FUOCO", Map.empty()),
            lanes   = Map.insert(("8", 13), { time = ms(41121), crossedAt = ms(721121) }, Map.empty()),
            classes = Map.empty(),
            raceLaps = lapsRunning(60 * 1000)
        };
        let posts = TimelineFeed.posts(f, stopAt(680000, "8", 12) :: Nil);
        Assert.assertTrue(writtenAll(List.map(p -> p#body, posts)) == writtenAll(Some(Node.PitWindow(
            stop("8", 680000, { lap = 12, laneTime = ms(41121), cameInUnder = None, driver = "Antonio FUOCO" }) :: Nil)) :: Nil))

    /// A stop whose event names the out-lap -- the in-lap carried no mark of the pits -- is read
    /// a lap back, and so keeps its in-lap, its lane's time and both of its names.
    @Test
    def aStopWhoseEventNamesTheOutLapIsReadALapBack(): Unit \ Assert =
        let f = {
            drivers = Map.insert(("12", 1), "Will STEVENS",
                Map.insert(("12", 2), "Robin FRIJNS", Map.empty())),
            lanes   = Map.insert(("12", 2), { time = ms(63000), crossedAt = ms(158365) }, Map.empty()),
            classes = Map.empty(),
            raceLaps = lapsRunning(60 * 1000)
        };
        let posts = TimelineFeed.posts(f, stopAt(95365, "12", 2) :: Nil);
        Assert.assertTrue(writtenAll(List.map(p -> p#body, posts)) == writtenAll(Some(Node.PitWindow(
            stop("12", 95365, { lap = 1, laneTime = ms(63000), cameInUnder = Some("Will STEVENS"), driver = "Robin FRIJNS" }) :: Nil)) :: Nil))

    /// Every stop of a window names the two drivers it ran between, the two one name where the
    /// stop kept its driver: the wave is drawn as one post, and a stop has nowhere else to say
    /// whom it goes back out under.
    @Test
    def aWindowNamesTheDriversEveryStopRanBetween(): Unit \ Assert =
        let f = {
            drivers = Map.insert(("5", 12), "Tom VAN ROMPUY",
                Map.insert(("5", 13), "Rui ANDRADE",
                    Map.insert(("6", 12), "Norman NATO", Map.insert(("6", 13), "Norman NATO", Map.empty())))),
            lanes   = Map.insert(("5", 13), { time = ms(41000), crossedAt = ms(641000) }, Map.insert(("6", 13), { time = ms(42000), crossedAt = ms(662000) }, Map.empty())),
            classes = Map.empty(),
            raceLaps = lapsRunning(60 * 1000)
        };
        let stops = TimelineFeed.posts(f, stopAt(600000, "5", 12) :: stopAt(620000, "6", 12) :: Nil)
            |> List.flatMap(p -> match p#body {
                case Some(Node.PitWindow(s)) => s
                case _                       => Nil
            });
        Assert.assertTrue(List.map(s -> (s#laps#lap, s#laps#laneTime, s#laps#cameInUnder, s#laps#driver), stops) ==
            (12, ms(41000), Some("Tom VAN ROMPUY"), "Rui ANDRADE") ::
            (12, ms(42000), Some("Norman NATO"), "Norman NATO") :: Nil)

    // -------------------------------------------------------- chequered flag

    def finishAt(ms: Int32, car: String, lap: Int32): TimelineDetail.Detailed =
        at(ms, EventType.Of(car, CarEvent.Finished), Some(lap))

    /// The field's finishes are one post, standing at the first car's crossing and holding
    /// every car in the order it crossed, however far apart they cross: a car on a slow last
    /// lap still took the same flag.
    @Test
    def theFinishesAreOnePostAtTheFirstCrossing(): Unit \ Assert =
        let posts = TimelineFeed.posts(noField(),
            finishAt(21600500, "7", 380) :: at(21601000, EventType.Of("8", CarEvent.FastestLap), Some(379)) ::
            finishAt(21605000, "8", 380) :: finishAt(21900000, "99", 300) :: Nil);
        Assert.assertTrue(List.map(p -> p#elapsed, posts) == Util.Duration.fromMillis(21600500) :: Util.Duration.fromMillis(21601000) :: Nil);
        Assert.assertTrue(List.map(p -> (p#headline, p#car), posts) ==
            ("Chequered Flag", None) :: ("Fastest Lap", Some("8")) :: Nil);
        Assert.assertTrue(List.map(p -> written(p#body), posts) |> List.head == Some(written(Some(Node.Finish(
            { carNumber = "7", crossedAt = ms(21600500) } ::
            { carNumber = "8", crossedAt = ms(21605000) } ::
            { carNumber = "99", crossedAt = ms(21900000) } :: Nil)))))

    def battle(ms: Int32, chasing: String, ahead: String, rate: Int32): TimelineDetail.Detailed =
        at(ms, EventType.Of(chasing, CarEvent.Battle(ahead, rate)), Some(1))

    def chase(ms: Int32, chasing: String, ahead: String, rate: Int32): TimelineFeed.Chase =
        { carNumber = chasing, ahead = ahead, msPerLap = rate, crossedAt = Util.Duration.fromMillis(ms), driver = driverOf(chasing), aheadDriver = driverOf(ahead) }

    def driverOf(carNumber: String): String = "Driver ${carNumber}"

    /// The battles' cars, each with a driver on lap 1, the lap every battle here falls on.
    def racing(): TimelineFeed.LapFacts =
        let cars = "7" :: "8" :: "9" :: "46" :: "50" :: "51" :: "54" :: "81" :: Nil;
        { drivers = cars |> List.map(c -> ((c, 1), driverOf(c))) |> List.toMap, lanes = Map.empty(), classes = Map.empty(), raceLaps = lapsRunning(60 * 1000) }

    def bodies(events: List[TimelineDetail.Detailed]): List[Option[Json]] =
        TimelineFeed.posts(racing(), events) |> List.map(p -> written(p#body))

    /// A battle is between two cars and the post says which, who drove each on the lap, and
    /// how fast the one behind is closing. It is the field's post, as a fight a third car joins is no one car's.
    @Test
    def aBattleNamesBothCarsAndTheRate(): Unit \ Assert =
        match TimelineFeed.posts(racing(), battle(0, "8", "7", 150) :: Nil) {
            case p :: Nil =>
                Assert.assertTrue((p#headline, p#car) == ("Battle", None));
                Assert.assertTrue(written(p#body) == written(Some(Node.Battle(chase(0, "8", "7", 150) :: Nil))))
            case _ => Assert.assertTrue(false)
        }

    /// A car closing on a battle's rear car, or the front car closing on a car ahead, joins
    /// that fight: the post is one train, front first, standing at its first chase.
    @Test
    def aCarClosingOnABattleJoinsItsTrain(): Unit \ Assert =
        let posts = TimelineFeed.posts(racing(),
            battle(1000, "81", "46", 980) :: battle(3000, "54", "81", 590) :: battle(200000, "46", "50", 300) :: Nil);
        match posts {
            case p :: Nil =>
                Assert.assertTrue(p#elapsed == Util.Duration.fromMillis(1000));
                Assert.assertTrue(written(p#body) == written(Some(Node.Battle(
                    chase(200000, "46", "50", 300) :: chase(1000, "81", "46", 980) :: chase(3000, "54", "81", 590) :: Nil))))
            case _ => Assert.assertTrue(false)
        }

    /// A chase opened long after the fight's latest is a fight of its own, and so is one
    /// that adds no car at either end of the train.
    @Test
    def aChaseThatLengthensNoTrainIsAFightOfItsOwn(): Unit \ Assert =
        Assert.assertTrue(bodies(
            battle(0, "8", "7", 150) :: battle(400000, "9", "8", 200) :: battle(401000, "8", "9", 100) :: battle(402000, "51", "50", 100) :: Nil) == writtenAll(
            Some(Node.Battle(chase(0, "8", "7", 150) :: Nil)) ::
            Some(Node.Battle(chase(400000, "9", "8", 200) :: Nil)) ::
            Some(Node.Battle(chase(401000, "8", "9", 100) :: Nil)) ::
            Some(Node.Battle(chase(402000, "51", "50", 100) :: Nil)) :: Nil))

    /// A fastest lap says the record it beat: its class's fastest lap before it. Each class
    /// keeps its own record, and the first timed lap a class completed beat nothing.
    @Test
    def aFastestLapSaysTheRecordItBeat(): Unit \ Assert =
        let f = {
            drivers = Map.empty(),
            lanes   = Map.empty(),
            classes = List.toMap(("7", "HYPERCAR") :: ("8", "HYPERCAR") :: ("92", "LMGT3") :: Nil),
            raceLaps = lapsRunning(60 * 1000)
        };
        let beats = TimelineFeed.posts(f,
            timedFastestLap(1000, "7", 90000) ::
            timedFastestLap(2000, "92", 100000) ::
            timedFastestLap(3000, "8", 89500) ::
            timedFastestLap(4000, "7", 89100) ::
            Nil)
            |> List.map(p -> match p#body {
                case Some(Node.FastestLap(lap)) => lap#beat
                case _                                    => bug!("a fastest lap's post holds its lap")
            });
        Assert.assertTrue(beats ==
            None :: None :: Some(Util.Duration.fromMillis(90000)) :: Some(Util.Duration.fromMillis(89500)) :: Nil)

    def timedFastestLap(ms: Int32, carNumber: String, time: Int32): TimelineDetail.Detailed =
        let rated = t -> { time = Some(Util.Duration.fromMillis(t)), fastest = Some(Util.Duration.fromMillis(t)), personalBest = Some(Util.Duration.fromMillis(t)) };
        {
            event  = { elapsed = Util.Duration.fromMillis(ms), eventType = EventType.Of(carNumber, CarEvent.FastestLap), lap = Some(2) },
            detail = Some({ driver = "Kamui KOBAYASHI", lap = rated(time), sectors = Nil, miniSectors = None })
        }

    // THROUGH THE ROWS

    def leMans(): Entry = {
        season  = 2025,
        id      = "le_mans_24h",
        date    = "2025-06-14",
        name    = "24 Hours of Le Mans",
        circuit = Some(Motorsport.Circuit.Circuit.LeMans)
    }

    /// `Round.TestRender`'s three rows, with the lane's time on the lap out: the stop that
    /// `PIT_TIME` makes a stop.
    def sampleRawLaps(): List[RawLap] =
        TestRows.lap(TestRows.stevens()) ::
        TestRows.lap(TestRows.kobayashi()) ::
        TestRows.lap(List.append(TestRows.frijns(), ("PIT_TIME", "1:03.000") :: Nil)) ::
        Nil

    /// Read off the rows the way `Cli.Export` and `Server.Api` read them.
    def eventsOf(laps: List[RawLap]): List[String] \ IO =
        TestSupport.onRound(leMans(), laps, () ->
            let seats = Drivers.read(leMans());
            let facts = TimelineFeed.lapFacts(Laps.read(leMans(), seats));
            Render.renderTimelineJsonl(TimelineFeed.posts(facts, TimelineDetail.detailed(leMans(), seats, Index.read(leMans(), seats)))))
            |> String.splitOn({substr = "\n"})
            |> List.filter(l -> l != "")

    def lineHolding(fragment: String, lines: List[String]): Bool =
        List.exists(l -> String.contains({substr = fragment}, l), lines)

    /// The surface, its feed, and a line per post: five events, two of them the finishes the
    /// chequered flag's one post holds.
    @Test
    def theSurfaceComesFirstThenTheFeedThenAPostALine(): Unit \ {Assert, IO} =
        let lines = eventsOf(sampleRawLaps());
        Assert.assertTrue(List.length(lines) == 6);
        Assert.assertTrue(lineHolding("\"component\": \"Finish\"", lines));
        Assert.assertTrue(List.head(lines) == Some(
            "{ \"version\": \"1.0\", \"createSurface\": { \"surfaceId\": \"timeline\", \"catalogId\": \"urn:elm-motorsport-analysis:a2ui:catalog:timeline:1\" } }"));
        Assert.assertTrue(lines |> List.drop(1) |> List.forAll(l ->
            String.startsWith({prefix = "{ \"version\": \"1.0\", \"updateComponents\": { \"surfaceId\": \"timeline\", \"components\": ["}, l)));
        Assert.assertTrue(lineHolding("\"id\": \"root\", \"component\": \"Feed\"", lines))

    @Test
    def aCarOnTheGridIsPostedByItsNumberAlone(): Unit \ {Assert, IO} =
        let lines = eventsOf(sampleRawLaps());
        Assert.assertTrue(lineHolding("\"component\": \"CarPost\", \"elapsed\"", lines));
        Assert.assertTrue(lineHolding("\"carNumber\": \"12\", \"body\"", lines));
        Assert.assertTrue(not lineHolding("Hertz Team JOTA", lines))

    /// The two names travel as the feed spells them, on the stop that made the change: how a
    /// name is shortened is the app's.
    @Test
    def aStopNamesTheDriversItHandedTheCarBetween(): Unit \ {Assert, IO} =
        let lines = eventsOf(sampleRawLaps());
        Assert.assertTrue(lineHolding("\"component\": \"PitWindow\"", lines));
        Assert.assertTrue(lineHolding(
            "\"handedOver\": \"Will STEVENS\", \"driver\": \"Robin FRIJNS\"", lines))

    @Test
    def theFastestLapIsTheDriverTheTimeTheLapAndTheSegmentsRated(): Unit \ {Assert, IO} =
        let lines = eventsOf(sampleRawLaps());
        Assert.assertTrue(lineHolding("\"component\": \"FastestLap\", \"driver\": \"Robin FRIJNS\", \"time\": 92245, \"lap\": 2, \"grain\": \"sectors\"", lines));
        Assert.assertTrue(lineHolding("{ \"name\": \"S1\", \"time\": 22500, \"rating\": \"fastest\" }", lines))

    /// A round with no laps has no cars in it, and the race still started.
    @Test
    def aRoundWithNoLapsIsTheStartAlone(): Unit \ {Assert, IO} =
        let lines = eventsOf(Nil);
        Assert.assertTrue(List.length(lines) == 3);
        Assert.assertTrue(lineHolding("\"text\": \"Race Start\"", lines))

}
