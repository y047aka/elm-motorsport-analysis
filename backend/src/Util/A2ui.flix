/// The part of A2UI v1.0 (`https://a2ui.org/specification/v1.0-a2ui/`) this backend writes: the messages that create a surface and put components on it.
/// Which components exist is a catalog's, and nothing here names one; the app's `A2ui` module is the reading side.
pub mod Util.A2ui {

    use oj::OrderedJson.Json
    use oj::OrderedJson.Json.{JObject, JArray, JString}

    /// A component as the wire has it: flat, its properties beside `id` and `component`.
    pub type alias Component = {
        id         = String,
        component  = String,
        properties = List[(String, Json)]
    }

    /// The `version` every message carries, which the app's decoder refuses any other value of.
    pub def version(): String = "1.0"

    pub def createSurface(surfaceId: String, catalogId: String): Json =
        envelope("createSurface",
            ("surfaceId", JString(surfaceId)) ::
            ("catalogId", JString(catalogId)) :: Nil)

    pub def updateComponents(surfaceId: String, components: List[Component]): Json =
        envelope("updateComponents",
            ("surfaceId", JString(surfaceId)) ::
            ("components", JArray(components |> List.map(componentToJson) |> List.toVector)) :: Nil)

    /// Each component's `children`: the ids of the components it holds, in order.
    pub def ids(children: List[String]): Json =
        JArray(children |> List.map(JString) |> List.toVector)

    def envelope(name: String, fields: List[(String, Json)]): Json =
        JObject(("version", JString(version())) :: (name, JObject(fields)) :: Nil)

    def componentToJson(c: Component): Json =
        JObject(("id", JString(c#id)) :: ("component", JString(c#component)) :: c#properties)

}
