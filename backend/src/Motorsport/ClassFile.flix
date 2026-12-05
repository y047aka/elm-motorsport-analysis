/// The class grids as a file: which classes each stretch of seasons ran, and the
/// place whose color each of them is drawn in. `app/codegen` compiles the same
/// file into `Generated.Wec.Class`, which the app reads through
/// `Motorsport.Class.gridForSeason`, so the two sides never hold the list twice.
///
/// What this read is for is the load's `class` column: the app turns a name its
/// grid does not list into `none` without failing, and a name the feed spells
/// differently from the table is that mistake.
pub mod Motorsport.ClassFile {

    use Util.Files
    use Util.Json.Json
    use Util.Json.Json.{JArray, JObject, JString, JNumber, JNull}

    /// The one path every stage reaches for when the run names none.
    pub def defaultPath(): String = "../data/wec/classes.json"

    /// One grid: the stretch of seasons it is the grid of -- the file's `from`
    /// and `to` keys, `to` null running up to the current season -- and the
    /// classes it ran in the order a classification lists them.
    pub type alias Grid = {
        firstSeason = Int32,
        lastSeason  = Option[Int32],
        classes     = List[String]
    }

    pub def read(path: String): Result[String, List[Grid]] \ IO =
        match Files.readLines(path) {
            case Err(e)    => Err("${e}")
            case Ok(lines) => parse(List.join("\n", lines))
        }

    pub def parse(text: String): Result[String, List[Grid]] =
        match Util.Json.parse(text) {
            case Err(e)   => Err("not JSON: ${e}")
            case Ok(json) =>
                match places(json) {
                    case Err(e)     => Err(e)
                    case Ok(places) => gridsOf(json, places)
                }
        }

    /// The classes the season ran, and `None` when no grid is authored over it.
    /// Two grids covering one season are refused by `app/codegen/Classes.elm`, so
    /// the first match here is the only match.
    pub def classesForSeason(grids: List[Grid], season: Int32): Option[List[String]] =
        List.find(g -> covers(g, season), grids) |> Option.map(g -> g#classes)

    def covers(g: Grid, season: Int32): Bool =
        season >= g#firstSeason and
            match g#lastSeason {
                case None      => true
                case Some(top) => season <= top
            }

    // ------------------------------------------------------------------ reading

    def gridsOf(json: Json, places: List[String]): Result[String, List[Grid]] =
        match field("grids", json) {
            case None            => Err("grids: missing")
            case Some(JArray(v)) =>
                match walk(Vector.toList(v), "grids", 0, (p -> j -> grid(p, j, places))) {
                    case Err(e)     => Err(e)
                    case Ok(grids)  =>
                        if (List.isEmpty(grids))
                            Err("grids: lists no grid")
                        else
                            Ok(grids)
                }
            case Some(_)         => Err("grids: not an array")
        }

    def grid(path: String, json: Json, places: List[String]): Result[String, Grid] =
        match year("from", "${path}.from", json) {
            case Err(e)     => Err(e)
            case Ok(first)  =>
                match optionalYear(path, json) {
                    case Err(e)  => Err(e)
                    case Ok(last) =>
                        match checkEnd(path, first, last) {
                            case Err(e) => Err(e)
                            case Ok(()) =>
                                match classesOf(path, json, places) {
                                    case Err(e)      => Err(e)
                                    case Ok(classes) => Ok({ firstSeason = first, lastSeason = last, classes = classes })
                                }
                        }
                }
        }

    /// A grid that ends before it starts covers no season, and the lookup would
    /// skip it silently.
    def checkEnd(path: String, first: Int32, last: Option[Int32]): Result[String, Unit] =
        match last {
            case None      => Ok(())
            case Some(top) =>
                if (top < first)
                    Err("${path}.to: ${top} is before the grid's own `from` ${first}")
                else
                    Ok(())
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
                    case None             => Err("${path}.${name}: color: missing")
                    case Some(JString(p)) =>
                        if (List.memberOf(p, places)) Ok(name)
                        else Err("${path}.${name}: color: '${p}' is a place `colors` has no color for")
                    case Some(_)          => Err("${path}.${name}: color: not a string")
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

    /// A season written as a year.
    def year(key: String, path: String, json: Json): Result[String, Int32] =
        match field(key, json) {
            case None             => Err("${path}: missing")
            case Some(JNumber(n)) =>
                match BigDecimal.toPlainString(n) |> Int32.fromString {
                    case Some(season) if season > 0 => Ok(season)
                    case Some(season)               => Err("${path}: ${season} is not a year")
                    case None                       => Err("${path}: ${BigDecimal.toPlainString(n)} is not a year")
                }
            case Some(_)          => Err("${path}: not a year")
        }

    /// The file's `to`: `null` is the current season. A `to` the file leaves out
    /// is a forgotten key, not an open end.
    def optionalYear(path: String, json: Json): Result[String, Option[Int32]] =
        match field("to", json) {
            case Some(JNull) => Ok(None)
            case _           => year("to", "${path}.to", json) |> Result.map(Some)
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
