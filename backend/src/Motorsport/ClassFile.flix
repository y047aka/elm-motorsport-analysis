/// The class grids as a file: which classes each era ran, and the place whose
/// color each of them is drawn in. `app/codegen` compiles the same file into
/// `Generated.Wec.Class`, which the app's `Motorsport.Wec.Class` reads, so the
/// two sides never hold the list twice.
///
/// What this read is for is the load's `class` column: the app turns a name its
/// grid does not list into `none` without failing, and a name the feed spells
/// differently from the table is that mistake.
pub mod Motorsport.ClassFile {

    use Util.Files
    use Util.Json.Json
    use Util.Json.Json.{JArray, JObject, JString}

    /// The one path every stage reaches for when the run names none.
    pub def defaultPath(): String = "../data/wec/classes.json"

    /// One era: the word its Elm constructor goes by, and the classes it ran,
    /// in the order a classification lists them.
    pub type alias Era = {
        era     = String,
        classes = List[String]
    }

    pub def read(path: String): Result[String, List[Era]] \ IO =
        match Files.readLines(path) {
            case Err(e)    => Err("${e}")
            case Ok(lines) => parse(List.join("\n", lines))
        }

    pub def parse(text: String): Result[String, List[Era]] =
        match Util.Json.parse(text) {
            case Err(e)   => Err("not JSON: ${e}")
            case Ok(json) =>
                match places(json) {
                    case Err(e)     => Err(e)
                    case Ok(places) => erasOf(json, places)
                }
        }

    /// Every class any era ran. A round's `class` column is checked against
    /// this and not against one era's grid: which seasons an era covers are the
    /// app's `Motorsport.Wec.Era`'s, and the mistake this catches -- a name no
    /// era ran at all -- is the one no build otherwise refuses.
    pub def allClasses(eras: List[Era]): List[String] =
        List.flatten(List.map(era -> era#classes, eras))

    // ------------------------------------------------------------------ reading

    def erasOf(json: Json, places: List[String]): Result[String, List[Era]] =
        match field("eras", json) {
            case None            => Err("eras: missing")
            case Some(JArray(v)) =>
                match walk(Vector.toList(v), "eras", 0, (p -> j -> era(p, j, places))) {
                    case Err(e)   => Err(e)
                    case Ok(eras) =>
                        if (List.isEmpty(eras))
                            Err("eras: lists no era")
                        else
                            match duplicateEras(eras) {
                                case Err(e) => Err(e)
                                case Ok(()) => Ok(eras)
                            }
                }
            case Some(_)         => Err("eras: not an array")
        }

    def era(path: String, json: Json, places: List[String]): Result[String, Era] =
        match str(path, "era", json) {
            case Err(e)  => Err(e)
            case Ok(name) =>
                match classesOf("${path}.${name}", json, places) {
                    case Err(e)      => Err(e)
                    case Ok(classes) => Ok({ era = name, classes = classes })
                }
        }

    def classesOf(path: String, json: Json, places: List[String]): Result[String, List[String]] =
        match field("classes", json) {
            case None            => Err("${path}: classes: missing")
            case Some(JArray(v)) =>
                match walk(Vector.toList(v), "${path}.classes", 0, (p -> j -> entry(p, j, places))) {
                    case Err(e)     => Err(e)
                    case Ok(names)  =>
                        if (List.isEmpty(names))
                            Err("${path}: classes: lists no class")
                        else
                            match duplicateClasses(path, names) {
                                case Err(e)  => Err(e)
                                case Ok(())  => Ok(names)
                            }
                }
            case Some(_)         => Err("${path}: classes: not an array")
        }

    /// A class is its name and the place whose color it is drawn in. A place
    /// `colors` gives no color for is refused here too, so a broken table fails
    /// the load's read as it fails the app's build.
    def entry(path: String, json: Json, places: List[String]): Result[String, String] =
        match str(path, "name", json) {
            case Err(e)   => Err(e)
            case Ok(name) =>
                match field("color", json) {
                    case None            => Err("${path}.${name}: color: missing")
                    case Some(JString(p)) =>
                        if (List.memberOf(p, places)) Ok(name)
                        else Err("${path}.${name}: color: '${p}' is a place `colors` has no color for")
                    case Some(_)         => Err("${path}.${name}: color: not a string")
                }
        }

    /// The places `colors` gives a color for.
    def places(json: Json): Result[String, List[String]] =
        match field("colors", json) {
            case None             => Err("colors: missing")
            case Some(JObject(m)) =>
                let names = m |> Map.toList |> List.map(match (name, _) -> name);
                if (List.isEmpty(names)) Err("colors: lists no place") else Ok(names)
            case Some(_)          => Err("colors: not an object")
        }

    def str(path: String, key: String, json: Json): Result[String, String] =
        match field(key, json) {
            case None           => Err("${path}: ${key}: missing")
            case Some(JString(s)) =>
                if (String.isEmpty(s)) Err("${path}: ${key}: empty") else Ok(s)
            case Some(_)        => Err("${path}: ${key}: not a string")
        }

    def field(name: String, json: Json): Option[Json] =
        match json {
            case JObject(m) => Map.get(name, m)
            case _          => None
        }

    def walk(
        xs: List[Json],
        path: String,
        i: Int32,
        f: (String, Json) -> Result[String, a]
    ): Result[String, List[a]] =
        match xs {
            case Nil => Ok(Nil)
            case x :: rest =>
                match f("${path}[${i}]", x) {
                    case Err(e) => Err(e)
                    case Ok(v)  =>
                        match walk(rest, path, i + 1, f) {
                            case Err(e) => Err(e)
                            case Ok(vs) => Ok(v :: vs)
                        }
                }
        }

    def duplicateEras(eras: List[Era]): Result[String, Unit] =
        match eras {
            case Nil       => Ok(())
            case e :: rest =>
                if (List.exists(o -> o#era == e#era, rest))
                    Err("era: '${e#era}' listed twice")
                else
                    duplicateEras(rest)
        }

    def duplicateClasses(path: String, names: List[String]): Result[String, Unit] =
        match names {
            case Nil        => Ok(())
            case n :: rest  =>
                if (List.exists(o -> o == n, rest))
                    Err("${path}: class '${n}' listed twice")
                else
                    duplicateClasses(path, rest)
        }

}
