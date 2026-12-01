/// The list of the rounds there are, written beside the season directories it names.
/// `app/codegen` compiles it into the app.
pub mod Manifest {

    use oj::OrderedJson
    use oj::OrderedJson.Json.{JObject, JString, JNumber, JArray}
    use Motorsport.Calendar.Round
    use Motorsport.Calendar.Season

    /// The paths are stated rather than left to a rule the reader reproduces. A
    /// convention both sides know is two copies of it, and the app has no way to
    /// notice when its copy stops matching where the files went.
    ///
    /// They are relative to the file itself: where the directory is served from is the app's to say, not the run's.
    pub def toJson(seasons: List[Season]): OrderedJson.Json =
        JObject(
            ("seasons", JArray(seasons |> List.map(seasonToJson) |> List.toVector)) ::
            Nil
        )

    def seasonToJson(s: Season): OrderedJson.Json =
        JObject(
            ("season", JNumber(Int32.toBigDecimal(s#season))) ::
            ("rounds", JArray(s#rounds |> List.map(roundToJson(s#season)) |> List.toVector)) ::
            Nil
        )

    def roundToJson(season: Int32): Round -> OrderedJson.Json =
        r -> {
            let stem = "${season}/${r#id}";
            JObject(
                ("id",       JString(r#id)) ::
                ("name",     JString(r#name)) ::
                ("date",     JString(r#date)) ::
                ("summary",  JString("${stem}.json")) ::
                ("laps",     JString("${stem}_laps.jsonl")) ::
                ("timeline", JString("${stem}_timeline.jsonl")) ::
                Nil
            )
        }

}
