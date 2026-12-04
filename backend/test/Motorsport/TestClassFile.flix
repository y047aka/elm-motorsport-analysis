pub mod Motorsport.TestClassFile {

    use Motorsport.ClassFile

    def quoted(s: String): String =
        "\"${s}\""

    def place(name: String, color: String): String =
        "{\"name\": ${quoted(name)}, \"color\": ${quoted(color)}}"

    def era(name: String, classes: String): String =
        "{\"era\": ${quoted(name)}, \"classes\": [${classes}]}"

    /// One era of two classes, the smallest file the reader accepts.
    def file(classes: String): String =
        "{\"colors\": {\"first\": \"a\", \"second\": \"b\"}, \"eras\": ["
            + era("Gt3AsThirdClass", classes) + "]}"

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
            case Err(_) => Assert.assertTrue(false)
            case Ok(eras) =>
                Assert.assertTrue(List.map(e -> e#era, eras) == "Gt3AsThirdClass" :: Nil);
                Assert.assertTrue(ClassFile.allClasses(eras) == "HYPERCAR" :: "LMP2" :: Nil)
        }

    @Test
    def testAnEmptyListFailsTheRead(): Unit \ Assert =
        Assert.assertTrue(failsWith("{\"colors\": {\"first\": \"a\"}, \"eras\": []}", "eras: lists no era"));
        Assert.assertTrue(failsWith("{\"colors\": {\"first\": \"a\"}}", "eras: missing"));
        Assert.assertTrue(failsWith("{\"colors\": {\"first\": \"a\"}, \"eras\": {}}", "eras: not an array"));
        Assert.assertTrue(failsWith("{\"eras\": []}", "colors: missing"));
        Assert.assertTrue(failsWith("{\"colors\": [], \"eras\": []}", "colors: not an object"));
        Assert.assertTrue(failsWith("{\"colors\": {}, \"eras\": []}", "colors: lists no place"));
        Assert.assertTrue(failsWith(file(""), "classes: lists no class"))

    @Test
    def testAClassDrawnAPlaceNoColorIsGivenForFailsTheRead(): Unit \ Assert =
        Assert.assertTrue(failsWith(file(place("HYPERCAR", "ninth")), "ninth"));
        Assert.assertTrue(failsWith(file("{\"name\": \"HYPERCAR\"}"), "color: missing"));
        Assert.assertTrue(failsWith(file("{\"name\": \"HYPERCAR\", \"color\": 3}"), "color: not a string"));
        Assert.assertTrue(failsWith(file("{\"color\": \"first\"}"), "name: missing"));
        Assert.assertTrue(failsWith(file(place("", "first")), "empty"))

    /// A class the grid lists twice is a name `Class.fromString` has no way to
    /// answer, and an era the file names twice is two grids for one era.
    @Test
    def testADuplicateFailsTheRead(): Unit \ Assert = {
        Assert.assertTrue(failsWith(
            file(place("HYPERCAR", "first") + ", " + place("HYPERCAR", "second")), "twice"));
        let one = era("Gt3AsThirdClass", place("HYPERCAR", "first"));
        Assert.assertTrue(failsWith(
            "{\"colors\": {\"first\": \"a\"}, \"eras\": [${one}, ${one}]}", "twice"))
    }

    @Test
    def testAnEraWithNoWordFailsTheRead(): Unit \ Assert =
        Assert.assertTrue(failsWith(
            "{\"colors\": {\"first\": \"a\"}, \"eras\": [{\"classes\": []}]}", "era: missing"))

    /// The load checks a round's `class` column against every class any era ran,
    /// and the file it reads is the one the app's generator compiles.
    @Test
    def testTheTableTheRunReadsIsReadable(): Unit \ {Assert, IO} =
        match ClassFile.read(ClassFile.defaultPath()) {
            case Err(_) => Assert.assertTrue(false)
            case Ok(eras) =>
                let names = ClassFile.allClasses(eras);
                Assert.assertTrue(not List.isEmpty(eras));
                Assert.assertTrue(List.memberOf("HYPERCAR", names));
                Assert.assertTrue(List.memberOf("LMP2", names));
                Assert.assertTrue(List.memberOf("LMGT3", names));
                Assert.assertTrue(List.memberOf("LMGTE Pro", names));
                Assert.assertTrue(List.memberOf("LMGTE Am", names))
        }

}
