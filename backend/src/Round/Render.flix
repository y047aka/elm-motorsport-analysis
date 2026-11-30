pub mod Round.Render {

    use oj::OrderedJson.Json
    use oj::OrderedJson.Json.{JObject, JArray, JNumber, JString}
    use Util.Json.Extra
    use Motorsport.Index
    use Motorsport.Metadata
    use Motorsport.Timeline
    use Motorsport.Timeline.{CarEvent, EventType}
    use Motorsport.Wec
    use Round.Laps.Placed

    /// The round's summary and the indices read off the same rows, written as
    /// one document.
    ///
    /// The index carries `announcements` beside `flagChanges`: what the timeline says of each car that its laps cannot, on the lap of its own it fell on, in the timeline's order.
    /// A driver change and a leader's stop are left out, since the laps say both: who drove each one, and where the car went into the lane.
    /// The field's own events -- a flag, the start -- fall on no car's lap; the flags are `flagChanges`, and the start is no announcement.
    pub def renderSummary(metadata: Metadata.Metadata, index: Index.Index, timeline: List[Timeline.Event]): String =
        Extra.render(withIndex(Metadata.toJson(metadata), withAnnouncements(Index.toJson(hasMiniSectors(metadata), index), timeline)))

    def saysWhatTheLapsCannot(event: Timeline.Event): Bool =
        match event#eventType {
            case EventType.Of(_, CarEvent.DriverChange) => false
            case EventType.Of(_, CarEvent.LeaderInPit)  => false
            case _                                      => true
        }

    def withAnnouncements(index: Json, timeline: List[Timeline.Event]): Json =
        let announcements = timeline |> List.filter(saysWhatTheLapsCannot) |> List.filterMap(event -> {
            let parts = Timeline.parts(event);
            match (parts#carNumber, parts#lap) {
                case (Some(carNumber), Some(lap)) =>
                    Some(JObject(
                        ("carNumber", JString(carNumber)) ::
                        ("lap", JNumber(Int32.toBigDecimal(lap))) ::
                        ("announcement", JString(parts#event)) :: Nil))
                case _ => None
            }
        });
        match index {
            case JObject(fields) =>
                JObject(List.append(fields, ("announcements", JArray(List.toVector(announcements))) :: Nil))
            case other => other
        }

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

    pub def renderJsonl(laps: List[Placed]): String =
        laps
            |> List.map(lap -> "${Extra.renderOnOneLine(withPosition(Wec.toJson(lap#lap), lap#position))}\n")
            |> List.join("")

    def withPosition(lap: Json, position: Int32): Json =
        match lap {
            case JObject(fields) =>
                JObject(List.append(fields, ("position", JNumber(Int32.toBigDecimal(position))) :: Nil))
            case other => other
        }

}
