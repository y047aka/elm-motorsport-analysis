pub mod Round.Render {

    use oj::OrderedJson.Json
    use oj::OrderedJson.Json.{JObject, JArray, JNumber, JString}
    use Util.Json.Extra
    use Motorsport.Index
    use Motorsport.Metadata
    use Motorsport.MiniSector
    use Motorsport.Timeline
    use Motorsport.Wec
    use Motorsport.Sector
    use Round.Laps.Placed
    use Round.Timeline.Detail
    use Round.Timeline.Detailed
    use Round.Timeline.Rated
    use Util.Duration.Duration

    /// The round's summary and the indices read off the same rows, written as
    /// one document.
    pub def renderSummary(metadata: Metadata.Metadata, index: Index.Index): String =
        Extra.render(withIndex(Metadata.toJson(metadata), Index.toJson(hasMiniSectors(metadata), index)))

    def hasMiniSectors(metadata: Metadata.Metadata): Bool =
        match metadata#track#miniSectors {
            case None          => false
            case Some(_ :: _)  => true
            case Some(Nil)     => false
        }

    def withIndex(metadata: Json, index: Json): Json =
        match metadata {
            case JObject(fields) =>
                JObject(List.append(fields, ("index", index) :: Nil))
            case other => other
        }

    /// One A2UI message per line.
    pub def renderTimelineJsonl(posts: List[Round.TimelineFeed.Post]): String =
        Round.TimelineFeed.messages(posts)
            |> List.map(message -> "${Extra.renderOnOneLine(message)}\n")
            |> List.join("")

    /// A lap line carries `announced`, the names of what was announced on that lap in the order the timeline holds them, where anything was; every car event falls on one of the car's own laps.
    /// The field's own events -- a flag, the start -- fall on no lap, and travel in the timeline column's file alone.
    pub def renderJsonl(laps: List[Placed], timeline: List[Timeline.Event]): String =
        let announced = announcedOn(timeline);
        laps
            |> List.map(lap -> {
                let key = (lap#lap#car#carNumber, lap#lap#lapNumber);
                let events = Map.get(key, announced) |> Option.getWithDefault(Nil);
                "${Extra.renderOnOneLine(withAnnounced(withPosition(Wec.toJson(lap#lap), lap#position), events))}\n"
            })
            |> List.join("")

    def announcedOn(timeline: List[Timeline.Event]): Map[(String, Int32), List[String]] =
        timeline
            |> List.foldRight(event -> acc -> {
                let parts = Timeline.parts(event);
                match (parts#carNumber, parts#lap) {
                    case (Some(carNumber), Some(lap)) =>
                        let key = (carNumber, lap);
                        Map.insert(key, parts#event :: (Map.get(key, acc) |> Option.getWithDefault(Nil)), acc)
                    case _ => acc
                }
            }, Map.empty())

    def withAnnounced(lap: Json, events: List[String]): Json =
        match (lap, events) {
            case (_, Nil) => lap
            case (JObject(fields), _) =>
                JObject(List.append(fields, ("announced", JArray(events |> List.map(JString) |> List.toVector)) :: Nil))
            case (other, _) => other
        }

    def withPosition(lap: Json, position: Int32): Json =
        match lap {
            case JObject(fields) =>
                JObject(List.append(fields, ("position", JNumber(Int32.toBigDecimal(position))) :: Nil))
            case other => other
        }

}
