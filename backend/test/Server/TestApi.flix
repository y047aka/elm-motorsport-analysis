pub mod Server.TestApi {
    use Sqlitefx.DbError
    use Sqlitefx.DbError.DbErrorKind
    use Sqlitefx.DbTest
    use Sqlitefx.RawSql
    use Sqlitefx.SqlRead

    use Server.Api
    use Server.Api.Response
    use Server.Api.Route
    use Round.Index
    use Round.Render
    use Round.Summary
    use Motorsport.Metadata
    use Round.TestSupport
    use Db.TestLapRow
    use Motorsport.Calendar.Calendar
    use Motorsport.Calendar.Entry
    use Motorsport.TestCalendarSupport
    use Motorsport.Wec
    use Motorsport.Wec.RawLap
    use Util.Json.Extra

    def calendar(): Calendar =
        TestCalendarSupport.calendar()

    def fuji(): Entry = {
        season  = 2025,
        id      = "fuji_6h",
        date    = "2025-09-28",
        name    = "6 Hours of Fuji",
        circuit = Some(Motorsport.Circuit.Circuit.Fuji)
    }

    /// Answered with nothing behind it, which is how `Server` answers a route that reads nothing.
    def offline(route: Route): Response =
        RawSql.runWithAllow(() -> DbTest.runWithRows(Nil, () -> Api.respond(calendar(), route)))

    @Test
    def theHealthPathIsItsOwnRoute(): Unit \ Assert =
        Assert.assertTrue(Api.route(calendar(), "/api/health") == Route.Health)

    @Test
    def aRoundIsNamedAsTheExportNamesItsFiles(): Unit \ Assert =
        Assert.assertTrue(Api.route(calendar(), "/api/wec/2025/fuji_6h.json") == Route.Summary(2025, "fuji_6h"));
        Assert.assertTrue(Api.route(calendar(), "/api/wec/2025/fuji_6h_laps.jsonl") == Route.Laps(2025, "fuji_6h"));
        Assert.assertTrue(Api.route(calendar(), "/api/wec/2025/fuji_6h_timeline.jsonl") == Route.NotFound);
        Assert.assertTrue(Api.route(calendar(), "/api/wec/2025/fuji_6h_events.jsonl") == Route.Events(2025, "fuji_6h"))

    /// The calendar is what says a round exists, so a path naming one it does
    /// not list is no route at all.
    @Test
    def anUnlistedRoundIsNotFound(): Unit \ Assert =
        Assert.assertTrue(Api.route(calendar(), "/api/wec/2025/monza_6h.json") == Route.NotFound);
        Assert.assertTrue(Api.route(calendar(), "/api/wec/1999/fuji_6h.json") == Route.NotFound);
        Assert.assertTrue(Api.route(calendar(), "/api/wec/latest/fuji_6h.json") == Route.NotFound)

    @Test
    def anythingElseIsNotFound(): Unit \ Assert =
        Assert.assertTrue(Api.route(calendar(), "/api/wec/2025/fuji_6h") == Route.NotFound);
        Assert.assertTrue(Api.route(calendar(), "/api/wec") == Route.NotFound);
        Assert.assertTrue(Api.route(calendar(), "/static/wec/index.json") == Route.NotFound)

    /// The series segment admits one championship and answers every other word
    /// the same way no round does.
    @Test
    def anUnknownSeriesIsNotFound(): Unit \ Assert =
        Assert.assertTrue(Api.route(calendar(), "/api/f1/index.json") == Route.NotFound);
        Assert.assertTrue(Api.route(calendar(), "/api/f1/2025/fuji_6h.json") == Route.NotFound);
        Assert.assertTrue(Api.route(calendar(), "/api/WEC/2025/fuji_6h.json") == Route.NotFound)

    /// A database that is down is not a reason to be unable to list the
    /// rounds: the calendar is written down, not counted out of the rows.
    @Test
    def onlyARoundNeedsADatabase(): Unit \ Assert =
        Assert.assertTrue(not Api.needsDatabase(Route.Health));
        Assert.assertTrue(not Api.needsDatabase(Route.Calendar));
        Assert.assertTrue(not Api.needsDatabase(Route.NotFound));
        Assert.assertTrue(Api.needsDatabase(Route.Summary(2025, "fuji_6h")));
        Assert.assertTrue(Api.needsDatabase(Route.Laps(2025, "fuji_6h")));
        Assert.assertTrue(Api.needsDatabase(Route.Events(2025, "fuji_6h")))

    /// A database that answers, and answers with a failure. `offline` is the
    /// other kind -- nothing behind the request at all.
    def failing(error: DbErrorKind, route: Route): Response =
        RawSql.runWithAllow(() -> run { Api.respond(calendar(), route) } with handler SqlRead {
            def fetch(_sql, _params, resume) = resume(Err(error))
        })

    def unreachable(): DbErrorKind = DbErrorKind.Transient(DbError.TransientKind.ConnectionLost("no database"))

    /// A lock the database waited out is the same answer as one that could not
    /// be reached: the request is the caller's to make again.
    @Test
    def aLockedDatabaseIsA503(): Unit \ Assert =
        Assert.assertTrue(
            failing(DbErrorKind.Transient(DbError.TransientKind.Timeout(0)), Route.Summary(2025, "fuji_6h"))#status == 503)

    /// A statement the database refused is the round's fault and not the
    /// request's, and what it was refused for is the log's.
    @Test
    def aRefusedQueryIsA500WithoutTheDatabasesWords(): Unit \ Assert =
        let answered = failing(DbErrorKind.Other("no such table: laps"), Route.Laps(2025, "fuji_6h"));
        Assert.assertTrue(answered#status == 500);
        Assert.assertTrue(answered#body == "the round could not be read");
        Assert.assertTrue(answered#cause == Some("other no such table: laps"))

    /// The round is the calendar's; what is missing is the database.
    @Test
    def aRoundWithNoDatabaseBehindItIsA503(): Unit \ Assert =
        Assert.assertTrue(failing(unreachable(), Route.Summary(2025, "fuji_6h"))#status == 503);
        Assert.assertTrue(failing(unreachable(), Route.Laps(2025, "fuji_6h"))#status == 503)

    /// The database's own words name tables and files, so they are kept for
    /// the log and the caller is told what it can do about it.
    @Test
    def aFailureIsAnsweredWithoutTheDatabasesWords(): Unit \ Assert =
        let answered = failing(unreachable(), Route.Summary(2025, "fuji_6h"));
        Assert.assertTrue(answered#body == "the database could not be reached");
        Assert.assertTrue(answered#cause == Some("connectionLost no database"))

    @Test
    def notFoundIsAnsweredWithA404(): Unit \ Assert =
        Assert.assertTrue(offline(Route.NotFound)#status == 404)

    /// One path is the other with its root replaced, which is what the dev
    /// server's fallback and a bundle's own calendar are built on.
    @Test
    def theTwoRootsNameTheSameRounds(): Unit \ Assert =
        let served = offline(Route.Calendar)#body;
        let exported = Extra.render(Manifest.toJson(Cli.Export.urlRoot(calendar()), calendar()#seasons));
        Assert.assertTrue(
            String.replace({src = Api.urlRoot(calendar())}, {dst = Cli.Export.urlRoot(calendar())}, served) == exported
        )

    /// The calendar the server hands out points back at the server.
    @Test
    def theCalendarNamesTheApisOwnPaths(): Unit \ Assert =
        let body = offline(Route.Calendar)#body;
        Assert.assertTrue(String.contains({substr = "\"summary\": \"/api/wec/2025/fuji_6h.json\""}, body));
        Assert.assertTrue(String.contains({substr = "\"laps\": \"/api/wec/2025/fuji_6h_laps.jsonl\""}, body));
        Assert.assertTrue(String.contains({substr = "\"events\": \"/api/wec/2025/fuji_6h_events.jsonl\""}, body));
        Assert.assertTrue(not String.contains({substr = "/static/"}, body))

    /// The round the server answers with is the round the export would write,
    /// compared against `Round.Render`, which is what either side renders it
    /// with.
    @Test
    def aRoundIsTheRoundTheExportWouldHold(): Unit \ {IO, Assert} =
        let laps = TestLapRow.sampleLaps();
        match served(laps) {
            case (answers, exported) =>
                Assert.assertTrue(answers#summary#status == 200);
                Assert.assertTrue(answers#summary#body == exported#summary);
                Assert.assertTrue(String.contains({substr = "\"index\""}, answers#summary#body));
                Assert.assertTrue(answers#laps#status == 200);
                Assert.assertTrue(answers#laps#body == exported#laps);
                Assert.assertTrue(answers#events#status == 200);
                Assert.assertTrue(answers#events#body == exported#events);
                Assert.assertTrue(String.contains({substr = "\"text\": \"Race Start\""}, answers#events#body))
        }

    /// The three answers and, beside them, what `Cli.Export` would have written
    /// off the same rows -- rendered in the same run, a lap's place in the
    /// field being a reading of the round rather than of the laps in hand.
    def served(laps: List[RawLap]): (
        {summary = Response, laps = Response, events = Response},
        {summary = String, laps = String, events = String}
    ) \ IO =
        TestSupport.onRound(fuji(), laps, () -> (
            {
                summary  = Api.respond(calendar(), Route.Summary(2025, "fuji_6h")),
                laps     = Api.respond(calendar(), Route.Laps(2025, "fuji_6h")),
                events   = Api.respond(calendar(), Route.Events(2025, "fuji_6h"))
            },
            {
                summary  = Render.renderSummary(
                    Summary.read(fuji(), Round.Drivers.read(fuji())),
                    Index.read(fuji(), Round.Drivers.read(fuji()))
                ),
                laps     = Render.renderJsonl(Round.Laps.read(fuji(), Round.Drivers.read(fuji())), Round.Timeline.read(fuji())),
                events   = Render.renderEventsJsonl(Round.EventsFeed.posts(
                    Round.EventsFeed.field(
                        Summary.read(fuji(), Round.Drivers.read(fuji())),
                        Round.Laps.read(fuji(), Round.Drivers.read(fuji()))),
                    Round.Timeline.detailed(
                        fuji(),
                        Round.Drivers.read(fuji()),
                        Index.read(fuji(), Round.Drivers.read(fuji())))))
            }
        ))

    /// A round the calendar lists and the rows hold none of. Answered out of
    /// them it would be a race that never ran.
    @Test
    def aRoundNoRunHasLoadedIsNotFound(): Unit \ {IO, Assert} =
        match unloaded() {
            case (summary, lapsBody) =>
                Assert.assertTrue(summary#status == 404);
                Assert.assertTrue(lapsBody#status == 404)
        }

    def unloaded(): (Response, Response) \ IO =
        TestSupport.onRound(fuji(), TestLapRow.sampleLaps(), () -> (
            Api.respond(calendar(), Route.Summary(2025, "imola_6h")),
            Api.respond(calendar(), Route.Laps(2025, "imola_6h"))
        ))

}
