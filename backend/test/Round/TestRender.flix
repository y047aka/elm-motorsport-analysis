pub mod Round.TestRender {

    use Round.Index
    use Round.Laps
    use Round.Drivers
    use Round.Render
    use Round.Summary
    use Round.TestSupport
    use Round.Timeline
    use csv::Csv.Decode
    use csv::Csv.Decode.FieldNames
    use Motorsport.Calendar.Entry
    use Motorsport.Metadata
    use Motorsport.Wec
    use Motorsport.Wec.RawLap

    def leMans(): Entry = {
        season  = 2025,
        id      = "le_mans_24h",
        date    = "2025-06-14",
        name    = "24 Hours of Le Mans",
        circuit = Some(Motorsport.Circuit.Circuit.LeMans)
    }

    def header(): String =
        "NUMBER;DRIVER_NUMBER;LAP_NUMBER;LAP_TIME;LAP_IMPROVEMENT;CROSSING_FINISH_LINE_IN_PIT;S1;S1_IMPROVEMENT;S2;S2_IMPROVEMENT;S3;S3_IMPROVEMENT;KPH;ELAPSED;HOUR;S1_LARGE;S2_LARGE;S3_LARGE;TOP_SPEED;DRIVER_NAME;PIT_TIME;CLASS;GROUP;TEAM;MANUFACTURER;FLAG_AT_FL;S1_SECONDS;S2_SECONDS;S3_SECONDS"

    /// Three rows, semicolon-separated, 22 columns or more.
    def sampleRawLaps(): List[RawLap] =
        let csv =
            header() + "\n" +
            "12;1;1;1:35.365;0;;23.155;0;29.928;0;42.282;0;160.7;1:35.365;11:02:00.000;;;;310.5;Will STEVENS;;HYPERCAR;H;Hertz Team JOTA;Porsche;GF;;;\n" +
            "7;1;1;1:33.291;0;;23.119;0;29.188;0;40.984;0;175.0;1:33.291;11:02:00.000;;;;298.6;Kamui KOBAYASHI;;HYPERCAR;H;Toyota Gazoo Racing;Toyota;GF;;;\n" +
            "12;2;2;1:32.245;1;;22.500;1;29.100;1;40.645;1;165.2;3:07.610;11:03:32.000;;;;312.0;Robin FRIJNS;;HYPERCAR;H;Hertz Team JOTA;Porsche;GF;;;";
        match Decode.decodeCustom(
            {fieldSeparator = ';'},
            FieldNames.FieldNamesFromFirstRow,
            Wec.decoder(),
            csv
        ) {
            case Ok(rs) => rs
            case Err(_) => unreachable!()
        }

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
            Render.renderJsonl(Laps.read(leMans(), Drivers.read(leMans())), Timeline.read(leMans())))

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

    def lapLine(carNumber: String, lapNumber: Int32, jsonl: String): String =
        jsonl
            |> String.splitOn({substr = "\n"})
            |> List.find(l ->
                String.contains({substr = "\"carNumber\": \"${carNumber}\""}, l) and
                String.contains({substr = "\"lapNumber\": ${lapNumber},"}, l))
            |> Option.getWithDefault("")

    /// Car 12 changed driver on its first lap and set the class's first fastest lap on its second, which was its last.
    @Test
    def aLapCarriesWhatWasAnnouncedOnIt(): Unit \ {Assert, IO} =
        let jsonl = jsonlOf(sampleRawLaps());
        Assert.assertTrue(String.contains({substr = "\"announced\": [\"driverChange\"] }"}, lapLine("12", 1, jsonl)));
        Assert.assertTrue(String.contains({substr = "\"announced\": [\"fastestLap\", \"finished\"] }"}, lapLine("12", 2, jsonl)))

    /// The field's own events fall on no lap, and a lap nothing was announced on carries no `announced` at all.
    @Test
    def aLapNothingWasAnnouncedOnCarriesNoEvents(): Unit \ {Assert, IO} =
        let jsonl = jsonlOf(sampleRawLaps());
        Assert.assertTrue(not String.contains({substr = "raceStart"}, jsonl));
        Assert.assertTrue(List.length(String.splitOn({substr = "\"announced\""}, jsonl)) - 1 == 3)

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
