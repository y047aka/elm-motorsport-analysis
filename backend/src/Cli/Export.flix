/// The rounds written out as files, read back out of the rows a run sent.
pub mod Cli.Export {
    use Sqlitefx.DbError
    use Sqlitefx.DbRead
    use Sqlitefx.RawSql
    use Sqlitefx.SqlRead

    use Sys.Console
    use Util.Files
    use Cli.Errors.CliError
    use Cli.FileTask
    use Round.Index
    use Round.Laps
    use Round.Render
    use Round.Summary
    use Round.Timeline
    use Round.TimelineDetail

    type alias RunSummary = {
        exported = Int32,
        errors   = Int32
    }

    /// The three files' worth of a round, held together so the count reported
    /// is the count of what was written. Nothing outside the export wants all
    /// three at once: an answer carrying the summary has no use for the laps.
    pub type alias Rendered = {
        lapCount     = Int32,
        metadataJson = String,
        lapsJsonl    = String,
        timelineJsonl = String
    }

    pub def runAll(calendar: Motorsport.Calendar.Calendar, root: String, rounds: FileTask.Rounds): Int32 \ {IO, Console, SqlRead, RawSql} =
        let tasks = FileTask.outputs(calendar, root, rounds);
        let summary = List.foldLeft(
            (acc, task) -> match exportRound(task) {
                case Ok(rendered) =>
                    Console.println("${FileTask.label(task)}: Wrote ${rendered#lapCount} laps");
                    Console.println("${FileTask.label(task)}: Metadata -> ${task#outputPath}");
                    Console.println("${FileTask.label(task)}: Laps     -> ${task#lapsPath}");
                    Console.println("${FileTask.label(task)}: Timeline -> ${task#timelinePath}");
                    { exported = acc#exported + 1 | acc }
                case Err(e) =>
                    Console.eprintln("${FileTask.label(task)}: ${e}");
                    { errors = acc#errors + 1 | acc }
            },
            { exported = 0, errors = 0 },
            tasks
        );
        Console.println("Export completed: ${summary#exported} exported, ${summary#errors} errors");
        if (summary#errors == 0) 0 else 1

    def exportRound(task: FileTask.Output): Result[CliError, Rendered] \ {IO, SqlRead, RawSql} =
        match DbError.runWithFailure(() -> read(task)) {
            case Err(cause)  => Err(CliError.Database(cause))
            case Ok(outcome) => outcome |> Result.flatMap(rendered ->
                writeRound(task, rendered) |> Result.map(_ -> rendered)
            )
        }

    /// A round the rows hold none of reads as a race that never ran rather than
    /// as a failure, and written out it would replace the round's files with an
    /// empty one.
    ///
    /// `pub` reaches no further than `Cli.TestExport`, which drives it without
    /// a directory to write into.
    pub def read(task: FileTask.Output): Result[CliError, Rendered] \ DbRead + RawSql =
        if (not Round.loaded(task#entry))
            Err(CliError.RoundNotLoaded)
        else
            let seats = Round.Drivers.read(task#entry);
            let metadata = Summary.read(task#entry, seats);
            let index = Index.read(task#entry, seats);
            Ok(render(
                metadata,
                index,
                TimelineDetail.detailed(task#entry, seats, index),
                Laps.read(task#entry, seats)
            ))

    def render(
        metadata: Motorsport.Metadata.Metadata,
        index: Motorsport.Index.Index,
        timeline: List[Round.TimelineDetail.Detailed],
        laps: List[Laps.Placed]
    ): Rendered =
        {
            lapCount      = List.length(laps),
            metadataJson  = Render.renderSummary(metadata, index),
            lapsJsonl     = Render.renderJsonl(laps),
            timelineJsonl = Render.renderTimelineJsonl(Round.TimelineFeed.posts(Round.TimelineFeed.lapFacts(laps), timeline))
        }

    def writeRound(task: FileTask.Output, rendered: Rendered): Result[CliError, Unit] \ IO =
        forM(
            _ <- Files.mkDirs(task#directory) |> Result.mapErr(CliError.File);
            _ <- Files.write(task#outputPath, rendered#metadataJson) |> Result.mapErr(CliError.File);
            _ <- Files.write(task#lapsPath, rendered#lapsJsonl) |> Result.mapErr(CliError.File);
            _ <- Files.write(task#timelinePath, rendered#timelineJsonl) |> Result.mapErr(CliError.File)
        ) yield ()

}
