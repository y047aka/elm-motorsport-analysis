pub mod Round.TestRender {

    use Round.Index
    use Round.Laps
    use Round.Drivers
    use Round.Render
    use Round.Summary
    use Round.TestSupport
    use Round.TestRows
    use Motorsport.Calendar.Entry
    use Motorsport.Metadata
    use Motorsport.Wec.RawLap

    def leMans(): Entry = {
        season  = 2025,
        id      = "le_mans_24h",
        date    = "2025-06-14",
        name    = "24 Hours of Le Mans",
        circuit = Some(Motorsport.Circuit.Circuit.LeMans)
    }

    /// `Round.TestRows`'s three sample laps, decoded.
    def sampleRawLaps(): List[RawLap] =
        TestRows.lap(TestRows.stevens()) :: TestRows.lap(TestRows.kobayashi()) :: TestRows.lap(TestRows.frijns()) :: Nil

    def summaryOf(laps: List[RawLap]): String \ IO =
        TestSupport.onRound(leMans(), laps, () ->
            Render.renderSummary(
                Summary.read(leMans(), Drivers.read(leMans())),
                Index.read(leMans(), Drivers.read(leMans()))
            ))

    /// Read back rather than rendered from the laps in hand: a lap's place in
    /// the field is counted over the round's rows, so the reader is the only
    /// thing that has one.
    def jsonlOf(laps: List[RawLap]): String \ IO =
        TestSupport.onRound(leMans(), laps, () ->
            Render.renderJsonl(Laps.read(leMans(), Drivers.read(leMans()))))

    @Test
    def testRenderSummaryRendersTheRoundsSummary(): Unit \ {Assert, IO} =
        let json = summaryOf(sampleRawLaps());
        Assert.assertTrue(String.contains({substr = "\"24 Hours of Le Mans\""}, json));
        Assert.assertTrue(String.contains({substr = "\"startingGrid\""}, json));
        Assert.assertTrue(String.contains({substr = "\"carNumber\": \"7\""}, json));
        Assert.assertTrue(String.contains({substr = "\"carNumber\": \"12\""}, json))

    /// The indices are written into the summary rather than beside it.
    @Test
    def testRenderSummaryCarriesTheIndices(): Unit \ {Assert, IO} =
        let json = summaryOf(sampleRawLaps());
        Assert.assertTrue(String.contains({substr = "\"index\""}, json));
        Assert.assertTrue(String.contains({substr = "{ \"lap\": 1, \"elapsed\": \"1:33.291\" }"}, json));
        Assert.assertTrue(String.contains({substr = "\"fastestLapTime\""}, json));
        Assert.assertTrue(String.contains({substr = "\"bestTimeChanges\""}, json))

    /// The timeline's events are a file of their own, and none of them is in the
    /// summary.
    @Test
    def testTheTimelineIsNotInTheSummary(): Unit \ {Assert, IO} =
        Assert.assertTrue(not String.contains({substr = "\"event\""}, summaryOf(sampleRawLaps())))

    /// A round with no laps still has a summary, and it still renders.
    @Test
    def testRenderSummaryOfARoundWithNoLaps(): Unit \ {Assert, IO} =
        let json = summaryOf(Nil);
        Assert.assertTrue(String.contains({substr = "\"basis\": \"unknown\""}, json));
        Assert.assertTrue(String.contains({substr = "\"entries\": []"}, json));
        Assert.assertTrue(String.contains({substr = "\"lapCompletions\": []"}, json))

    @Test
    def testRenderJsonlRendersEveryLap(): Unit \ {Assert, IO} =
        let jsonl = jsonlOf(sampleRawLaps());
        Assert.assertTrue(String.contains({substr = "\"lapNumber\": 1"}, jsonl));
        Assert.assertTrue(String.contains({substr = "\"driverName\": \"Will STEVENS\""}, jsonl));
        Assert.assertTrue(String.contains({substr = "\"driverName\": \"Kamui KOBAYASHI\""}, jsonl));
        Assert.assertTrue(String.contains({substr = "\"driverName\": \"Robin FRIJNS\""}, jsonl))

    /// Car 7 crossed the line first on lap 1 and car 12 second; car 12 had
    /// lap 2 to itself.
    @Test
    def testRenderJsonlCarriesTheFieldsOrder(): Unit \ {Assert, IO} =
        let lines = jsonlOf(sampleRawLaps()) |> String.splitOn({substr = "\n"});
        let placeOf = car -> lines
            |> List.filter(line -> String.contains({substr = "\"carNumber\": \"${car}\""}, line))
            |> List.map(line -> String.contains({substr = "\"position\": 0"}, line));
        Assert.assertTrue(placeOf("7") == true :: Nil);
        Assert.assertTrue(placeOf("12") == false :: true :: Nil)

    @Test
    def testEveryLapIsOneLine(): Unit \ {Assert, IO} =
        let jsonl = jsonlOf(sampleRawLaps());
        let lines = String.splitOn({substr = "\n"}, jsonl) |> List.filter(line -> line != "");
        Assert.assertTrue(String.endsWith({suffix = "\n"}, jsonl));
        Assert.assertTrue(List.length(lines) == 3);
        Assert.assertTrue(List.forAll(
            line -> String.startsWith({prefix = "{ "}, line) and String.endsWith({suffix = " }"}, line),
            lines
        ))

    @Test
    def testRenderJsonlOfNoLapsIsEmpty(): Unit \ {Assert, IO} =
        Assert.assertTrue(jsonlOf(Nil) == "")

}
