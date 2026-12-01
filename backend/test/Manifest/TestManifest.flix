pub mod Manifest.TestManifest {

    use oj::OrderedJson
    use Motorsport.TestCalendarSupport

    def rendered(): String =
        OrderedJson.toPrettyString(2, Manifest.toJson(TestCalendarSupport.calendar()#seasons))

    @Test
    def testTheCalendarJsonCarriesEverySeasonWithItsRoundsNamed(): Unit \ Assert =
        let json = rendered();
        Assert.assertTrue(String.contains({substr = "\"seasons\""}, json));
        Assert.assertTrue(String.contains({substr = "\"id\": \"le_mans_24h\""}, json));
        Assert.assertTrue(String.contains({substr = "\"name\": \"24 Hours of Le Mans\""}, json));
        Assert.assertTrue(String.contains({substr = "\"date\": \"2024-06-15\""}, json))

    /// The app fetches these rather than building them.
    @Test
    def testEveryRoundStatesWhereItsFilesAre(): Unit \ Assert =
        let json = rendered();
        Assert.assertTrue(String.contains({substr = "\"summary\": \"2025/spa_6h.json\""}, json));
        Assert.assertTrue(String.contains({substr = "\"laps\": \"2025/spa_6h_laps.jsonl\""}, json));
        Assert.assertTrue(String.contains({substr = "\"timeline\": \"2025/spa_6h_timeline.jsonl\""}, json))

    /// The manifest is a rendering of whatever it is handed, not of the one
    /// calendar the CLI happens to hold.
    @Test
    def testAnEmptyCalendarRendersAnEmptyManifest(): Unit \ Assert =
        let json = OrderedJson.toPrettyString(2, Manifest.toJson(Nil));
        Assert.assertTrue(String.contains({substr = "\"seasons\""}, json));
        Assert.assertTrue(not String.contains({substr = "\"season\":"}, json))

}
