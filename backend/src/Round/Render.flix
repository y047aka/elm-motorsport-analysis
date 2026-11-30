pub mod Round.Render {

    use oj::OrderedJson.Json
    use oj::OrderedJson.Json.{JObject, JArray, JNumber, JString}
    use Util.Json.Extra
    use Motorsport.Index
    use Motorsport.Metadata
    use Motorsport.Wec
    use Round.Laps.Placed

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
