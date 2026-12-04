/// The round's timeline as the feed says it: each event beside the lap it fell on, where
/// that lap is drawn -- who drove it and how each of its times read against the records as
/// they stood the moment the event fell.
///
/// Which events happened is `Round.Timeline`'s; what is read here is the laps they fell on.
pub mod Round.TimelineDetail {
    use Sqlitefx.DbErr
    use Sqlitefx.DbError.DbErrorKind
    use Sqlitefx.DbRead
    use Sqlitefx.RawSql
    use Sqlitefx.SqlValue

    use Db.Laps
    use Motorsport.Calendar.Entry
    use Motorsport.Index
    use Motorsport.Index.Record
    use Motorsport.MiniSector
    use Motorsport.MiniSector.MiniSectorId
    use Motorsport.Sector
    use Motorsport.Sector.Sector
    use Motorsport.Timeline
    use Motorsport.Timeline.CarEvent
    use Motorsport.Timeline.EventType
    use Sqlitefx.Decoder.Decoder
    use Util.Duration.Duration

    /// The round's timeline, each event that fell on a timed lap beside that lap's
    /// driver and the times it ran.
    ///
    /// `index` is the round's own, so the records a lap reads against are the ones
    /// `Round.Index` counted.
    pub def detailed(
        entry: Entry,
        seats: Round.Drivers.Seats,
        index: Index.Index
    ): List[Detailed] \ DbRead + RawSql =
        let happening = Round.Timeline.read(entry);
        let cells = lapCells(entry, List.filterMap(lapOf, happening));
        happening |> List.map(beside(seats, index, cells))

    // -------------------------------------------------- the laps events fell on

    /// One time of the lap an event fell on, beside the two baselines it reads
    /// against: `fastest`, the field's record as it stood the moment the event fell,
    /// and `personalBest`, this car's own up to and including that lap.
    ///
    /// No rating and no colour crosses here: what a time reads as is
    /// `Motorsport.Lap.Performance`'s, on the Elm side.
    pub type alias Rated = {
        time         = Option[Duration],
        fastest      = Option[Duration],
        personalBest = Option[Duration]
    }

    pub type alias Detail = {
        driver      = String,
        lap         = Rated,
        sectors     = List[(Sector, Rated)],
        miniSectors = Option[List[(MiniSectorId, Rated)]]
    }

    /// An event, and the lap it fell on where it fell on one.
    pub type alias Detailed = {
        event  = Timeline.Event,
        detail = Option[Detail]
    }

    /// The cells a `Detail` is made of: the lap's own times, and this car's best of
    /// each of them up to and including this lap. The two mini-sector lists are the
    /// fifteen of `Motorsport.MiniSector.all()` in track order.
    type alias Cells = {
        carNumber    = String,
        lapNumber    = Int32,
        driverNumber = Int32,
        lapTime      = Option[Int32],
        s1           = Option[Int32],
        s2           = Option[Int32],
        s3           = Option[Int32],
        miniTimes    = Option[List[Option[Int32]]],
        lapBest      = Option[Int32],
        s1Best       = Option[Int32],
        s2Best       = Option[Int32],
        s3Best       = Option[Int32],
        miniBests    = Option[List[Option[Int32]]]
    }

    /// Which lap a fastest lap was set on, which is the only lap read for its cells.
    /// The other car events name a lap too -- the one they fell on -- and are on no
    /// lap whose times are drawn.
    def lapOf(event: Timeline.Event): Option[(String, Int32)] =
        match (event#eventType, event#lap) {
            case (EventType.Of(carNumber, CarEvent.FastestLap), Some(lap)) => Some((carNumber, lap))
            case _                                                          => None
        }

    /// The laps the events fell on, keyed by the pair that names one.
    def lapCells(entry: Entry, named: List[(String, Int32)]): Map[(String, Int32), Cells] \ DbRead + RawSql =
        if (List.isEmpty(named))
            Map.empty()
        else
            Sql.statement(
                running(),
                Map#{
                    "scope" => Laps.scope(entry, Nil),
                    "laps"  => namedLaps(named)
                },
                cellSelection())
                |> Sql.selectAll
                |> List.map(row -> ((row#carNumber, row#lapNumber), row))
                |> List.toMap

    def beside(
        seats: Round.Drivers.Seats,
        index: Index.Index,
        cells: Map[(String, Int32), Cells]
    ): Timeline.Event -> Detailed \ DbErr =
        event -> {
            event = event,
            detail = Option.flatMap(lap -> match Map.get(lap, cells) {
                case Some(r) => Some(detail(seats, index, event#elapsed, fst(lap), r))
                case None    => DbErr.raise(DbErrorKind.Other(
                    "the timeline names lap ${snd(lap)} of car ${fst(lap)}, which the laps are not"))
            }, lapOf(event))
        }

    def detail(
        seats: Round.Drivers.Seats,
        index: Index.Index,
        at: Duration,
        carNumber: String,
        r: Cells
    ): Detail \ DbErr =
        {
            driver = Round.Drivers.nameOf(seats, carNumber, r#driverNumber),
            lap = rated(r#lapTime, Record.FastestLap, at, index, r#lapBest),
            sectors = sectorRatings(r, at, index),
            miniSectors = miniRatings(r, at, index)
        }

    def sectorRatings(r: Cells, at: Duration, index: Index.Index): List[(Sector, Rated)] =
        sectorRating(Sector.S1, r#s1, r#s1Best, at, index) ::
        sectorRating(Sector.S2, r#s2, r#s2Best, at, index) ::
        sectorRating(Sector.S3, r#s3, r#s3Best, at, index) :: Nil

    def sectorRating(
        which: Sector,
        time: Option[Int32],
        best: Option[Int32],
        at: Duration,
        index: Index.Index
    ): (Sector, Rated) =
        (which, rated(time, Record.FastestSector(which), at, index, best))

    /// The fifteen, where the round's feed measured them.
    ///
    /// The bests come back as a JSON array of the same fifteen in the same order,
    /// which is why both are read by position.
    def miniRatings(r: Cells, at: Duration, index: Index.Index): Option[List[(MiniSectorId, Rated)]] =
        match r#miniTimes {
            case None        => None
            case Some(times) =>
                let bests = match r#miniBests {
                    case Some(b) => b
                    case None    => Nil
                };
                let places = List.zipWithIndex(MiniSector.all());
                Some(places |> List.map(miniPlace(times, bests, at, index)))
        }

    /// The fifteen, each by its place on the circuit -- the subscript the array
    /// column is read at, and the index `List.zipWithIndex` counts from.
    def miniPlace(
        times: List[Option[Int32]],
        bests: List[Option[Int32]],
        at: Duration,
        index: Index.Index
    ): ((Int32, MiniSectorId)) -> (MiniSectorId, Rated) =
        place -> match place {
            case (position, which) =>
                (which, rated(
                    Option.flatten(List.nth(position, times)),
                    Record.FastestMiniSector(which),
                    at,
                    index,
                    Option.flatten(List.nth(position, bests))))
        }

    def rated(
        time: Option[Int32],
        record: Record,
        at: Duration,
        index: Index.Index,
        best: Option[Int32]
    ): Rated =
        {
            time = Option.map(Util.Duration.fromMillis, time),
            fastest = standingAt(record, at, index),
            personalBest = Option.map(Util.Duration.fromMillis, best)
        }

    /// The record as it stood when the event fell: the last change at or before it,
    /// which is the lap that took it. `Round.Index` counts a change the moment a
    /// record is beaten, so a lap is rated against the record it itself took -- as
    /// `Motorsport.BestTimes.at` reads the same changes back.
    def standingAt(record: Record, at: Duration, index: Index.Index): Option[Duration] =
        Index.changesOf(record, index)
            |> List.filter(change -> change#elapsed <= at)
            |> List.last
            |> Option.map(change -> change#time)

    /// The window, over every lap of the round.
    ///
    /// A mini-sector of a lap the feed wrote no time for is no segment of the
    /// circuit, which is why the fifteen are each guarded by `lap_time_ms <> 0` --
    /// the same reading `Round.Index` throws out of the records.
    ///
    /// The laps the events fell on are picked out outside the window: a `WHERE` of
    /// the same SELECT is settled before a window, and the best of the kept laps
    /// alone is not the best up to that lap.
    def running(): List[String] =
        "WITH running AS (SELECT car_number, driver_number, lap_number," ::
        "NULLIF(lap_time_ms, 0) AS lap_time, s1_ms, s2_ms, s3_ms," ::
        "mini_sector_time_ms," ::
        "MIN(NULLIF(lap_time_ms, 0)) OVER w AS lap_best," ::
        "MIN(s1_ms) OVER w AS s1_best," ::
        "MIN(s2_ms) OVER w AS s2_best," ::
        "MIN(s3_ms) OVER w AS s3_best," ::
        miniWindows() ::
        "FROM ${Laps.table()} WHERE {{scope}}" ::
        "WINDOW w AS (PARTITION BY car_number ORDER BY lap_number" ::
        "ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW))" ::
        "SELECT %% FROM running WHERE {{laps}}" :: Nil

    /// One `MIN ... OVER w` per place on the circuit, and `json_extract` reads the
    /// array column by that same subscript.
    def miniWindows(): String =
        List.range(0, List.length(MiniSector.all()))
            |> List.map(position ->
                "MIN(CASE WHEN lap_time_ms <> 0"
                    + " THEN json_extract(mini_sector_time_ms, '$[${position}]') END) OVER w AS b${position}")
            |> List.join(", ")

    def miniBests(): String =
        List.range(0, List.length(MiniSector.all()))
            |> List.map(position -> "b${position}")
            |> List.join(", ")

    /// The laps the events fell on. A row-value `IN`, since a lap is named by a
    /// pair, and bound rather than written in: a car number came out of a feed.
    def namedLaps(named: List[(String, Int32)]): Sql.Frag =
        let placeholders = named |> List.map(_ -> "(?, ?)") |> List.join(", ");
        let params = named |> List.flatMap(match (carNumber, lapNumber) ->
            List#{SqlValue.Str(carNumber), SqlValue.Int32(lapNumber)});
        Sql.frag("(car_number, lap_number) IN (${placeholders})", params)

    /// A lap the events fell on, its own times and its car's best of each, the
    /// fifteen mini-sector bests gathered back into one JSON array so the reading is
    /// thirteen columns and not twenty-seven.
    def cellSelection(): Decoder[Cells] =
        let c = Laps.columns();
        Sql.record({})
            |> Sql.field(c#carNumber, (r, value) -> { +carNumber = value | r })
            |> Sql.field(c#lapNumber, (r, value) -> { +lapNumber = value | r })
            |> Sql.field(c#driverNumber, (r, value) -> { +driverNumber = value | r })
            |> Sql.field(Sql.optionalInt("lap_time"), (r, value) -> { +lapTime = value | r })
            |> Sql.field(c#s1Ms, (r, value) -> { +s1 = value | r })
            |> Sql.field(c#s2Ms, (r, value) -> { +s2 = value | r })
            |> Sql.field(c#s3Ms, (r, value) -> { +s3 = value | r })
            |> Sql.field(c#miniSectorTimeMs, (r, value) -> { +miniTimes = value | r })
            |> Sql.field(Sql.optionalInt("lap_best"), (r, value) -> { +lapBest = value | r })
            |> Sql.field(Sql.optionalInt("s1_best"), (r, value) -> { +s1Best = value | r })
            |> Sql.field(Sql.optionalInt("s2_best"), (r, value) -> { +s2Best = value | r })
            |> Sql.field(Sql.optionalInt("s3_best"), (r, value) -> { +s3Best = value | r })
            |> Sql.field(Sql.labelled("mini_best", Sql.optionalIntArray("json_array(${miniBests()})")),
                (r, value) -> { +miniBests = value | r })

}
