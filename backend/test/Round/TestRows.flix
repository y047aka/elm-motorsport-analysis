/// The timing rows a test writes by hand, one column of the file per name: a fixture says
/// which field it means -- `PIT_TIME`, `DRIVER_NAME` -- rather than counting semicolons back
/// from the header.
///
/// The columns no test here varies keep what every fixture in this tree has always written:
/// three sectors of twenty seconds each, a lap of a minute, the field on the line at eleven.
pub mod Round.TestRows {

    use csv::Csv.Decode
    use csv::Csv.Decode.FieldNames
    use Motorsport.Wec
    use Motorsport.Wec.RawLap

    /// The file's own header, which the rows are written under. `CLASS` and `GROUP` are two
    /// columns, and a fixture names them apart.
    pub def header(): String =
        "NUMBER;DRIVER_NUMBER;LAP_NUMBER;LAP_TIME;LAP_IMPROVEMENT;CROSSING_FINISH_LINE_IN_PIT;S1;S1_IMPROVEMENT;S2;S2_IMPROVEMENT;S3;S3_IMPROVEMENT;KPH;ELAPSED;HOUR;S1_LARGE;S2_LARGE;S3_LARGE;TOP_SPEED;DRIVER_NAME;PIT_TIME;CLASS;GROUP;TEAM;MANUFACTURER;FLAG_AT_FL;S1_SECONDS;S2_SECONDS;S3_SECONDS"

    /// A Hypercar's first lap of the round, a minute long, under a driver the feed spells
    /// `Driver`, on a green flag.
    def defaults(): Map[String, String] =
        let cells =
            ("NUMBER", "7") :: ("DRIVER_NUMBER", "1") :: ("LAP_NUMBER", "1") :: ("LAP_TIME", "60.000") ::
            ("LAP_IMPROVEMENT", "0") :: ("CROSSING_FINISH_LINE_IN_PIT", "") ::
            ("S1", "20.000") :: ("S1_IMPROVEMENT", "0") ::
            ("S2", "20.000") :: ("S2_IMPROVEMENT", "0") ::
            ("S3", "20.000") :: ("S3_IMPROVEMENT", "0") ::
            ("KPH", "100") :: ("ELAPSED", "1:00.000") :: ("HOUR", "11:00:00.000") ::
            ("S1_LARGE", "0:20.000") :: ("S2_LARGE", "0:20.000") :: ("S3_LARGE", "0:20.000") ::
            ("TOP_SPEED", "200") :: ("DRIVER_NAME", "Driver") :: ("PIT_TIME", "") ::
            ("CLASS", "HYPERCAR") :: ("GROUP", "H") :: ("TEAM", "Team") :: ("MANUFACTURER", "Maker") ::
            ("FLAG_AT_FL", "GF") ::
            ("S1_SECONDS", "20.000") :: ("S2_SECONDS", "20.000") :: ("S3_SECONDS", "20.000") :: Nil;
        List.foldLeft((m, kv) -> match kv { case (k, v) => Map.insert(k, v, m) }, Map.empty(), cells)

    /// The three laps this tree's rendering tests run on: car 12 boxes at the end of its first
    /// lap and is handed from Will STEVENS to Robin FRIJNS, who sets the class's fastest lap on
    /// the lap out. The stop's own `PIT_TIME` is what a caller adds.
    pub def stevens(): List[(String, String)] =
        List.append(blankDerivedSectors(),
            ("NUMBER", "12") :: ("DRIVER_NUMBER", "1") :: ("LAP_NUMBER", "1") ::
            ("LAP_TIME", "1:35.365") :: ("ELAPSED", "1:35.365") :: ("HOUR", "11:02:00.000") ::
            ("CROSSING_FINISH_LINE_IN_PIT", "B") ::
            ("S1", "23.155") :: ("S2", "29.928") :: ("S3", "42.282") ::
            ("KPH", "160.7") :: ("TOP_SPEED", "310.5") ::
            ("DRIVER_NAME", "Will STEVENS") :: ("TEAM", "Hertz Team JOTA") ::
            ("MANUFACTURER", "Porsche") :: Nil)

    pub def kobayashi(): List[(String, String)] =
        List.append(blankDerivedSectors(),
            ("NUMBER", "7") :: ("LAP_NUMBER", "1") ::
            ("LAP_TIME", "1:33.291") :: ("ELAPSED", "1:33.291") :: ("HOUR", "11:02:00.000") ::
            ("S1", "23.119") :: ("S2", "29.188") :: ("S3", "40.984") ::
            ("KPH", "175.0") :: ("TOP_SPEED", "298.6") ::
            ("DRIVER_NAME", "Kamui KOBAYASHI") :: ("TEAM", "Toyota Gazoo Racing") ::
            ("MANUFACTURER", "Toyota") :: Nil)

    pub def frijns(): List[(String, String)] =
        List.append(blankDerivedSectors(),
            ("NUMBER", "12") :: ("DRIVER_NUMBER", "2") :: ("LAP_NUMBER", "2") ::
            ("LAP_TIME", "1:32.245") :: ("LAP_IMPROVEMENT", "1") ::
            ("ELAPSED", "3:07.610") :: ("HOUR", "11:03:32.000") ::
            ("S1", "22.500") :: ("S1_IMPROVEMENT", "1") ::
            ("S2", "29.100") :: ("S2_IMPROVEMENT", "1") ::
            ("S3", "40.645") :: ("S3_IMPROVEMENT", "1") ::
            ("KPH", "165.2") :: ("TOP_SPEED", "312.0") ::
            ("DRIVER_NAME", "Robin FRIJNS") :: ("TEAM", "Hertz Team JOTA") ::
            ("MANUFACTURER", "Porsche") :: Nil)

    /// The columns a fixture leaves blank when it writes the sector times itself, as a kept
    /// round's file leaves the derived ones.
    pub def blankDerivedSectors(): List[(String, String)] =
        ("S1_LARGE", "") :: ("S2_LARGE", "") :: ("S3_LARGE", "") ::
        ("S1_SECONDS", "") :: ("S2_SECONDS", "") :: ("S3_SECONDS", "") :: Nil

    /// The row the columns named say, as the file writes it, read back as a lap. A column the
    /// file has no such name for is a mistake, and is caught here rather than dropped.
    pub def lap(columns: List[(String, String)]): RawLap =
        let known = defaults();
        let stray = columns |> List.filter(kv -> match kv {
            case (name, _) => match Map.get(name, known) {
                case Some(_) => false
                case None    => true
            }
        });
        let named = List.foldLeft((m, kv) -> match kv { case (k, v) => Map.insert(k, v, m) }, known, columns);
        // A column the file has no such name for is a mistake, and is caught here rather than
        // silently dropped from the row.
        let row = if (List.isEmpty(stray)) named else unreachable!();
        let cells = String.splitOn({substr = ";"}, header()) |> List.map(name -> match Map.get(name, row) {
            case Some(v) => v
            case None    => unreachable!()
        });
        decode("${header()}\n${String.intercalate(";", cells)}")

    /// The class and its group, which the file writes as two columns and the helpers here hold
    /// as one string: `HYPERCAR;H`, `LMGT3;`.
    pub def classColumns(classAndGroup: String): List[(String, String)] =
        match String.splitOn({substr = ";"}, classAndGroup) {
            case klass :: group :: _ => ("CLASS", klass) :: ("GROUP", group) :: Nil
            case _                   => ("CLASS", classAndGroup) :: ("GROUP", "") :: Nil
        }

    /// One row of a CSV of its own, which is how every fixture here writes a lap.
    pub def decode(csv: String): RawLap =
        match Decode.decodeCustom({fieldSeparator = ';'}, FieldNames.FieldNamesFromFirstRow, Wec.decoder(), csv) {
            case Ok(lap :: _) => lap
            case _            => unreachable!()
        }

}
