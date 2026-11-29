pub mod Cli.TestExport {

    use Db.TestLapRow
    use Cli.Errors.CliError
    use Cli.FileTask
    use Cli.Export
    use Cli.Export.Rendered
    use Round.TestSupport
    use Motorsport.Calendar.Entry

    def fuji(): Entry = {
        season  = 2025,
        id      = "fuji_6h",
        date    = "2025-09-28",
        name    = "6 Hours of Fuji",
        circuit = Some(Motorsport.Circuit.Circuit.Fuji)
    }

    def imola(): Entry = {
        season  = 2025,
        id      = "imola_6h",
        date    = "2025-04-20",
        name    = "6 Hours of Imola",
        circuit = Some(Motorsport.Circuit.Circuit.Imola)
    }

    /// The paths are never reached: `read` decides before anything is written.
    def task(entry: Entry): FileTask.Output =
        { directory = "", outputPath = "", lapsPath = "", timelinePath = "", entry = entry }

    def readBack(loaded: Entry, wanted: Entry): Result[CliError, Rendered] \ IO =
        TestSupport.onRound(loaded, TestLapRow.sampleLaps(), () -> Export.read(task(wanted)))

    def lines(jsonl: String): List[String] =
        String.splitOn({substr = "\n"}, jsonl) |> List.filter(line -> line != "")

    @Test
    def aRoundNoRunHasLoadedIsNotWrittenOut(): Unit \ {Assert, IO} =
        match readBack(fuji(), imola()) {
            case Err(CliError.RoundNotLoaded) => Assert.assertTrue(true)
            case _                            => Assert.assertTrue(false)
        }

    /// The count is of what was written, which is what the run reports; the two
    /// bodies are what `Round.Render` was asked for.
    @Test
    def aLoadedRoundIsWrittenOut(): Unit \ {Assert, IO} =
        match readBack(fuji(), fuji()) {
            case Ok(rendered) =>
                Assert.assertTrue(rendered#lapCount == 3);
                Assert.assertTrue(String.contains({substr = "\"6 Hours of Fuji\""}, rendered#metadataJson));
                Assert.assertTrue(List.length(lines(rendered#lapsJsonl)) == 3);
                // The surface and its feed, then a post for each of seven events: the
                // race's own start, two finishes, the class's first fastest lap car 12
                // set on lap 2, car 12 handed from its first driver to its second, and
                // the safety car car 12's lap 1 crossed under with the green its lap 2
                // did.
                Assert.assertTrue(List.length(lines(rendered#timelineJsonl)) == 2 + 7)
            case Err(_) => Assert.assertTrue(false)
        }

}
