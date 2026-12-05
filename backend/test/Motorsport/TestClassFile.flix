pub mod Motorsport.TestClassFile {

    use Motorsport.ClassFile

    def quoted(s: String): String =
        "\"${s}\""

    def place(name: String, color: String): String =
        "{\"name\": ${quoted(name)}, \"color\": ${quoted(color)}}"

    def table(first: String, last: String, classes: String): String =
        "{\"from\": ${first}, \"to\": ${last}, \"classes\": [${classes}]}"

    /// One table of two classes, the smallest file the reader accepts.
    def file(classes: String): String =
        "{\"colors\": {\"first\": \"a\", \"second\": \"b\"}, \"classTables\": ["
            + table("2025", "null", classes) + "]}"

    /// The file fails, and says which key it failed on.
    def failsWith(text: String, about: String): Bool =
        match ClassFile.parse(text) {
            case Ok(_)  => false
            case Err(e) => String.contains({substr = about}, e)
        }

    @Test
    def testTheSmallestFileReads(): Unit \ Assert =
        let two = place("HYPERCAR", "first") + ", " + place("LMP2", "second");
        match ClassFile.parse(file(two)) {
            case Err(_)     => Assert.assertTrue(false)
            case Ok(tables) =>
                Assert.assertTrue(List.map(t -> t#firstSeason, tables) == 2025 :: Nil);
                Assert.assertTrue(List.map(t -> t#lastSeason, tables) == None :: Nil);
                Assert.assertTrue(ClassFile.classesForSeason(tables, 2025)
                    == Some("HYPERCAR" :: "LMP2" :: Nil))
        }

    @Test
    def testAnEmptyListFailsTheRead(): Unit \ Assert =
        Assert.assertTrue(failsWith("{\"colors\": {\"first\": \"a\"}, \"classTables\": []}", "classTables: lists no table"));
        Assert.assertTrue(failsWith("{\"colors\": {\"first\": \"a\"}}", "classTables: missing"));
        Assert.assertTrue(failsWith("{\"colors\": {\"first\": \"a\"}, \"classTables\": {}}", "classTables: not an array"));
        Assert.assertTrue(failsWith("{\"classTables\": []}", "colors: missing"));
        Assert.assertTrue(failsWith("{\"colors\": [], \"classTables\": []}", "colors: not an object"));
        Assert.assertTrue(failsWith("{\"colors\": {}, \"classTables\": []}", "colors: lists no place"));
        Assert.assertTrue(failsWith(file(""), "classes: lists no class"))

    @Test
    def testAClassDrawnAPlaceNoColorIsGivenForFailsTheRead(): Unit \ Assert =
        Assert.assertTrue(failsWith(file(place("HYPERCAR", "ninth")), "ninth"));
        Assert.assertTrue(failsWith(file("{\"name\": \"HYPERCAR\"}"), "color: missing"));
        Assert.assertTrue(failsWith(file("{\"name\": \"HYPERCAR\", \"color\": 3}"), "color: not a string"));
        Assert.assertTrue(failsWith(file("{\"color\": \"first\"}"), "name: missing"));
        Assert.assertTrue(failsWith(file(place("", "first")), "empty"))

    /// A class the table lists twice is a name `Class.fromString` has no way to
    /// answer.
    @Test
    def testADuplicateFailsTheRead(): Unit \ Assert =
        Assert.assertTrue(failsWith(
            file(place("HYPERCAR", "first") + ", " + place("HYPERCAR", "second")), "twice"))

    /// A table needs both ends: a `to` the file leaves out is a forgotten key and
    /// not an open end, and a table that ends before it starts covers no season
    /// and would be skipped silently.
    @Test
    def testATableWithNoStretchOfSeasonsFailsTheRead(): Unit \ Assert = {
        let one = place("HYPERCAR", "first");
        Assert.assertTrue(failsWith(
            "{\"colors\": {\"first\": \"a\"}, \"classTables\": [{\"to\": null, \"classes\": [${one}]}]}",
            "from: missing"));
        Assert.assertTrue(failsWith(
            "{\"colors\": {\"first\": \"a\"}, \"classTables\": [{\"from\": 2025, \"classes\": [${one}]}]}",
            "to: missing"));
        Assert.assertTrue(failsWith(
            "{\"colors\": {\"first\": \"a\"}, \"classTables\": [${table("2025", "2024", one)}]}",
            "before the table's own `from`"));
        Assert.assertTrue(failsWith(
            "{\"colors\": {\"first\": \"a\"}, \"classTables\": [${table("null", "null", one)}]}",
            "from: not a year"))
    }

    /// The seasons a table is the table of are the seasons the load checks against
    /// it: the open end runs up to the current season, and a season no table
    /// covers is said rather than checked against the wrong list.
    @Test
    def testTheSeasonResolvesToTheTableCoveringIt(): Unit \ Assert =
        let two = place("HYPERCAR", "first") + ", " + place("LMP2", "second");
        let both = place("LMGTE Pro", "first") + ", " + place("LMGTE Am", "second");
        match ClassFile.parse(
            "{\"colors\": {\"first\": \"a\", \"second\": \"b\"}, \"classTables\": ["
                + table("2021", "2022", both) + ", " + table("2025", "null", two) + "]}") {
            case Err(_)     => Assert.assertTrue(false)
            case Ok(tables) =>
                Assert.assertTrue(ClassFile.classesForSeason(tables, 2021) == Some("LMGTE Pro" :: "LMGTE Am" :: Nil));
                Assert.assertTrue(ClassFile.classesForSeason(tables, 2022) == Some("LMGTE Pro" :: "LMGTE Am" :: Nil));
                Assert.assertTrue(ClassFile.classesForSeason(tables, 2025) == Some("HYPERCAR" :: "LMP2" :: Nil));
                Assert.assertTrue(ClassFile.classesForSeason(tables, 2031) == Some("HYPERCAR" :: "LMP2" :: Nil));
                // 2023 and 2024 fall in the gap, and 2020 below every table.
                Assert.assertTrue(ClassFile.classesForSeason(tables, 2023) == None);
                Assert.assertTrue(ClassFile.classesForSeason(tables, 2024) == None);
                Assert.assertTrue(ClassFile.classesForSeason(tables, 2020) == None)
        }

    /// The load checks a round's `class` column against the table its own season
    /// ran, and the file it reads is the one the app's generator compiles.
    @Test
    def testTheTableTheRunReadsIsReadable(): Unit \ {Assert, IO} =
        match ClassFile.read(ClassFile.defaultPath()) {
            case Err(_)     => Assert.assertTrue(false)
            case Ok(tables) =>
                Assert.assertTrue(not List.isEmpty(tables));
                Assert.assertTrue(ClassFile.classesForSeason(tables, 2021)
                    == Some("HYPERCAR" :: "LMP2" :: "LMGTE Pro" :: "LMGTE Am" :: Nil));
                Assert.assertTrue(ClassFile.classesForSeason(tables, 2024)
                    == Some("HYPERCAR" :: "LMP2" :: "LMGT3" :: Nil));
                Assert.assertTrue(ClassFile.classesForSeason(tables, 2025)
                    == Some("HYPERCAR" :: "LMP2" :: "LMGT3" :: Nil));
                // 2020 ran LMP1, which no table here covers.
                Assert.assertTrue(ClassFile.classesForSeason(tables, 2020) == None)
        }

}
