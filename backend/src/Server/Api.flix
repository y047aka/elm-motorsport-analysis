/// The rounds, served rather than exported. An endpoint answers with what
/// `Cli.Export` writes to a file, byte for byte.
pub mod Server.Api {
    use Sqlitefx.DbErr
    use Sqlitefx.DbError
    use Sqlitefx.DbError.Failure
    use Sqlitefx.DbError.TransientKind
    use Sqlitefx.DbRead
    use Sqlitefx.RawSql
    use Sqlitefx.SqlRead
    use Sqlitefx.TransientDbErr

    use Round.Index
    use Round.Laps
    use Round.Render
    use Round.Summary
    use Round.Timeline
    use Motorsport.Calendar
    use Motorsport.Calendar.Calendar
    use Motorsport.Calendar.Entry
    use Motorsport.Wec
    use Util.Json.Extra

    /// `cause` is what went wrong, for the log rather than for the answer: a
    /// failure says what it says in the database's words, which name tables
    /// and files the caller was not offered.
    pub type alias Response = {
        status = Int32,
        contentType = String,
        body = String,
        cause = Option[String]
    }

    pub enum Route with Eq, ToString {
        case Health
        case Calendar
        case Summary(Int32, String)
        case Laps(Int32, String)
        case Timeline(Int32, String)
        case Events(Int32, String)
        case NotFound
    }

    /// Where the app reads the rounds from, as `/static/wec` is where it reads
    /// the exported files from. A round is named here the way the export names
    /// its files, so one path is the other with its root replaced.
    pub def urlRoot(calendar: Calendar): String =
        "/api/${Calendar.series(calendar)}"

    /// The series segment is read, not matched: a path under a series no
    /// calendar answers to is no one's round.
    pub def route(calendar: Calendar, path: String): Route =
        match String.splitOn({substr = "/"}, path) {
            case "" :: "api" :: "health" :: Nil => Route.Health
            case "" :: "api" :: series :: "index.json" :: Nil if series == Calendar.series(calendar) => Route.Calendar
            case "" :: "api" :: series :: season :: file :: Nil if series == Calendar.series(calendar) => roundRoute(calendar, season, file)
            case _ => Route.NotFound
        }

    def roundRoute(calendar: Calendar, season: String, file: String): Route =
        match Int32.fromString(season) {
            case None => Route.NotFound
            case Some(year) =>
                match (
                    String.stripSuffix({substr = "_laps.jsonl"}, file),
                    String.stripSuffix({substr = "_timeline.jsonl"}, file),
                    String.stripSuffix({substr = "_events.jsonl"}, file),
                    String.stripSuffix({substr = ".json"}, file)
                ) {
                    case (Some(id), _, _, _) => listed(calendar, year, id, Route.Laps(year, id))
                    case (_, Some(id), _, _) => listed(calendar, year, id, Route.Timeline(year, id))
                    case (_, _, Some(id), _) => listed(calendar, year, id, Route.Events(year, id))
                    case (_, _, _, Some(id)) => listed(calendar, year, id, Route.Summary(year, id))
                    case _                   => Route.NotFound
                }
        }

    def listed(calendar: Calendar, season: Int32, id: String, found: Route): Route =
        match Calendar.find(calendar, season, id) {
            case Some(_) => found
            case None    => Route.NotFound
        }

    /// The calendar is `Motorsport.Calendar`, not a count of the rows.
    pub def needsDatabase(route: Route): Bool =
        match route {
            case Route.Summary(_, _)  => true
            case Route.Laps(_, _)     => true
            case Route.Timeline(_, _) => true
            case Route.Events(_, _)   => true
            case _                    => false
        }

    pub def respond(calendar: Calendar, route: Route): Response \ {SqlRead, RawSql} =
        match route {
            case Route.Health            => ok("text/plain", "ok")
            case Route.Calendar          => ok("application/json", calendarJson(calendar))
            case Route.Summary(year, id)  => body("application/json", () -> summary(calendar, year, id))
            case Route.Laps(year, id)     => body("application/jsonl", () -> laps(calendar, year, id))
            case Route.Timeline(year, id) => body("application/jsonl", () -> timeline(calendar, year, id))
            case Route.Events(year, id)   => body("application/jsonl", () -> events(calendar, year, id))
            case Route.NotFound           => notFound("not found")
        }

    def ok(contentType: String, body: String): Response =
        { status = 200, contentType = contentType, body = body, cause = None }

    def notFound(reason: String): Response =
        { status = 404, contentType = "text/plain", body = reason, cause = None }

    def body(contentType: String, render: Unit -> Option[String] \ ef): Response \ (ef - {TransientDbErr, DbErr}) =
        match DbError.runWithFailure(render) {
            case Ok(Some(rendered)) => ok(contentType, rendered)
            case Ok(None)           => notFound("round not loaded")
            case Err(cause)         => failed(cause)
        }

    /// 503 rather than 500 where the failure is a transient one: the round can
    /// be served, and not now. Which failures those are is `Failure`'s to
    /// say, not a list kept here beside it.
    ///
    /// `pub` reaches `Server`, which answers a connection it could not open
    /// with the same words rather than its own.
    pub def failed(cause: Failure): Response =
        let (status, reason) = match cause {
            case Failure.Transient(TransientKind.ConnectionLost(_)) => (503, "the database could not be reached")
            case Failure.Transient(_)                              => (503, "the database is busy")
            case _                                                 => (500, "the round could not be read")
        };
        { status = status, contentType = "text/plain", body = reason, cause = Some(DbError.describeFailure(cause)) }

    def calendarJson(calendar: Calendar): String =
        Extra.render(Manifest.toJson(urlRoot(calendar), calendar#seasons))

    def summary(calendar: Calendar, season: Int32, id: String): Option[String] \ DbRead + RawSql =
        answer(calendar, season, id, e ->
            let seats = Round.Drivers.read(e);
            Render.renderSummary(Summary.read(e, seats), Index.read(e, seats)))

    def timeline(calendar: Calendar, season: Int32, id: String): Option[String] \ DbRead + RawSql =
        answer(calendar, season, id, e ->
            let seats = Round.Drivers.read(e);
            Render.renderTimelineJsonl(Timeline.detailed(e, seats, Index.read(e, seats))))

    /// Reads every lap, as the laps' answer does, for who drove the laps either side of each driver change.
    def events(calendar: Calendar, season: Int32, id: String): Option[String] \ DbRead + RawSql =
        answer(calendar, season, id, e ->
            let seats = Round.Drivers.read(e);
            let index = Index.read(e, seats);
            let field = Round.EventsFeed.field(Summary.read(e, seats), Laps.read(e, seats));
            Render.renderEventsJsonl(Round.EventsFeed.posts(field, Timeline.detailed(e, seats, index))))

    def laps(calendar: Calendar, season: Int32, id: String): Option[String] \ DbRead + RawSql =
        answer(calendar, season, id, e -> Render.renderJsonl(Laps.read(e, Round.Drivers.read(e))))

    /// `None` is a round no answer is served for: one the calendar does not
    /// list, and one it lists that no run has loaded. Rendered out of the rows
    /// the second would be a race that never ran, which is the one thing they
    /// cannot say for themselves.
    def answer(
        calendar: Calendar,
        season: Int32,
        id: String,
        render: Entry -> String \ DbRead + RawSql
    ): Option[String] \ DbRead + RawSql =
        match Calendar.find(calendar, season, id) {
            case None        => None
            case Some(round) =>
                if (Round.loaded(round))
                    Some(render(round))
                else
                    None
        }

}
