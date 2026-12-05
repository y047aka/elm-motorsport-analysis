pub mod Motorsport.TestClassFile {

    use Motorsport.ClassFile

    def quoted(s: String): String =
        "\"${s}\""

    def place(name: String, color: String): String =
        "{\"name\": ${quoted(name)}, \"color\": ${quoted(color)}}"

    def grid(first: String, last: String, classes: String): String =
        "{\"from\": ${first}, \"to\": ${last}, \"classes\": [${classes}]}"

    /// One grid of two classes, the smallest file the reader accepts.
    def file(classes: String): String =
        "{\"colors\": {\"first\": \"a\", \"second\": \"b\"}, \"grids\": ["
            + grid("2025", "null", classes) + "]}"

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
            case Ok(grids)  =>
                Assert.assertTrue(List.map(g -> g#firstSeason, grids) == 2025 :: Nil);
                Assert.assertTrue(List.map(g -> g#lastSeason, grids) == None :: Nil);
                Assert.assertTrue(ClassFile.classesForSeason(grids, 2025)
                    == Some("HYPERCAR" :: "LMP2" :: Nil))
        }

    @Test
    def testAnEmptyListFailsTheRead(): Unit \ Assert =
        Assert.assertTrue(failsWith("{\"colors\": {\"first\": \"a\"}, \"grids\": []}", "grids: lists no grid"));
        Assert.assertTrue(failsWith("{\"colors\": {\"first\": \"a\"}}", "grids: missing"));
        Assert.assertTrue(failsWith("{\"colors\": {\"first\": \"a\"}, \"grids\": {}}", "grids: not an array"));
        Assert.assertTrue(failsWith("{\"grids\": []}", "colors: missing"));
        Assert.assertTrue(failsWith("{\"colors\": [], \"grids\": []}", "colors: not an object"));
        Assert.assertTrue(failsWith("{\"colors\": {}, \"grids\": []}", "colors: lists no place"));
        Assert.assertTrue(failsWith(file(""), "classes: lists no class"))

    @Test
    def testAClassDrawnAPlaceNoColorIsGivenForFailsTheRead(): Unit \ Assert =
        Assert.assertTrue(failsWith(file(place("HYPERCAR", "ninth")), "ninth"));
        Assert.assertTrue(failsWith(file("{\"name\": \"HYPERCAR\"}"), "color: missing"));
        Assert.assertTrue(failsWith(file("{\"name\": \"HYPERCAR\", \"color\": 3}"), "color: not a string"));
        Assert.assertTrue(failsWith(file("{\"color\": \"first\"}"), "name: missing"));
        Assert.assertTrue(failsWith(file(place("", "first")), "empty"))

    /// A class the grid lists twice is a name `Class.fromString` has no way to
    /// answer.
    @Test
    def testADuplicateFailsTheRead(): Unit \ Assert =
        Assert.assertTrue(failsWith(
            file(place("HYPERCAR", "first") + ", " + place("HYPERCAR", "second")), "twice"))

    /// A grid needs both ends: a `to` the file leaves out is a forgotten key and
    /// not an open end, and a grid that ends before it starts covers no season
    /// and would be skipped silently.
    @Test
    def testAGridWithNoStretchOfSeasonsFailsTheRead(): Unit \ Assert = {
        let one = place("HYPERCAR", "first");
        Assert.assertTrue(failsWith(
            "{\"colors\": {\"first\": \"a\"}, \"grids\": [{\"to\": null, \"classes\": [${one}]}]}",
            "from: missing"));
        Assert.assertTrue(failsWith(
            "{\"colors\": {\"first\": \"a\"}, \"grids\": [{\"from\": 2025, \"classes\": [${one}]}]}",
            "to: missing"));
        Assert.assertTrue(failsWith(
            "{\"colors\": {\"first\": \"a\"}, \"grids\": [${grid("2025", "2024", one)}]}",
            "before the grid's own `from`"));
        Assert.assertTrue(failsWith(
            "{\"colors\": {\"first\": \"a\"}, \"grids\": [${grid("null", "null", one)}]}",
            "from: not a year"))
    }

    /// The seasons a grid is the grid of are the seasons the load checks against
    /// it: the open end runs up to the current season, and a season no grid
    /// covers is said rather than checked against the wrong list.
    @Test
    def testTheSeasonResolvesToTheGridCoveringIt(): Unit \ Assert =
        let two = place("HYPERCAR", "first") + ", " + place("LMP2", "second");
        let both = place("LMGTE Pro", "first") + ", " + place("LMGTE Am", "second");
        match ClassFile.parse(
            "{\"colors\": {\"first\": \"a\", \"second\": \"b\"}, \"grids\": ["
                + grid("2021", "2022", both) + ", " + grid("2025", "null", two) + "]}") {
            case Err(_)    => Assert.assertTrue(false)
            case Ok(grids) =>
                Assert.assertTrue(ClassFile.classesForSeason(grids, 2021) == Some("LMGTE Pro" :: "LMGTE Am" :: Nil));
                Assert.assertTrue(ClassFile.classesForSeason(grids, 2022) == Some("LMGTE Pro" :: "LMGTE Am" :: Nil));
                Assert.assertTrue(ClassFile.classesForSeason(grids, 2025) == Some("HYPERCAR" :: "LMP2" :: Nil));
                Assert.assertTrue(ClassFile.classesForSeason(grids, 2031) == Some("HYPERCAR" :: "LMP2" :: Nil));
                // 2023 and 2024 fall in the gap, and 2020 below every grid.
                Assert.assertTrue(ClassFile.classesForSeason(grids, 2023) == None);
                Assert.assertTrue(ClassFile.classesForSeason(grids, 2024) == None);
                Assert.assertTrue(ClassFile.classesForSeason(grids, 2020) == None)
        }

    /// The load checks a round's `class` column against the grid its own season
    /// ran, and the file it reads is the one the app's generator compiles.
    @Test
    def testTheTableTheRunReadsIsReadable(): Unit \ {Assert, IO} =
        match ClassFile.read(ClassFile.defaultPath()) {
            case Err(_)    => Assert.assertTrue(false)
            case Ok(grids) =>
                Assert.assertTrue(not List.isEmpty(grids));
                Assert.assertTrue(ClassFile.classesForSeason(grids, 2021)
                    == Some("HYPERCAR" :: "LMP2" :: "LMGTE Pro" :: "LMGTE Am" :: Nil));
                Assert.assertTrue(ClassFile.classesForSeason(grids, 2024)
                    == Some("HYPERCAR" :: "LMP2" :: "LMGT3" :: Nil));
                Assert.assertTrue(ClassFile.classesForSeason(grids, 2025)
                    == Some("HYPERCAR" :: "LMP2" :: "LMGT3" :: Nil));
                // 2020 ran LMP1, which no grid here covers.
                Assert.assertTrue(ClassFile.classesForSeason(grids, 2020) == None)
        }

}
