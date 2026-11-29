pub mod Motorsport.TestCalendar {

    use Motorsport.Calendar
    use Motorsport.CalendarFile
    use Motorsport.TestCalendarSupport

    @Test
    def testASeasonNobodyHasFiledIsNotAnEmptyOne(): Unit \ Assert =
        let calendar = TestCalendarSupport.calendar();
        Assert.assertTrue(Option.isEmpty(Calendar.rounds(calendar, 2019)));
        Assert.assertTrue(Option.isEmpty(Calendar.rounds(calendar, 2027)))

    @Test
    def testARoundIsDatedWithinTheSeasonItBelongsTo(): Unit \ Assert =
        let calendar = TestCalendarSupport.calendar();
        Assert.assertTrue(Calendar.find(calendar, 2025, "spa_6h") |> Option.map(e -> e#date) == Some("2025-05-10"));
        Assert.assertTrue(Calendar.find(calendar, 2026, "spa_6h") |> Option.map(e -> e#date) == Some("2026-05-09"))

    /// The season is half of a round's name. Neither half identifies it alone,
    /// which is why the entries carry both: 2024 ran no round at Imola.
    @Test
    def testARoundASeasonDidNotRunIsNotAnEntry(): Unit \ Assert =
        let calendar = TestCalendarSupport.calendar();
        Assert.assertTrue(Option.isEmpty(Calendar.find(calendar, 2024, "imola_6h")));
        Assert.assertTrue(Option.isEmpty(Calendar.find(calendar, 2025, "unknown_event")));
        Assert.assertTrue(Option.isEmpty(Calendar.find(calendar, 2019, "spa_6h")))

    /// The decoder proves the shape of a date and nothing about it reaches
    /// back to the season, so a round filed under the wrong season reads as a
    /// date, and only the year gives it away. This is that check against the
    /// file the run works off, not a fixture.
    @Test
    def testEveryDateCarriesItsOwnSeasonInTheRealFile(): Unit \ {Assert, IO} =
        match CalendarFile.read(CalendarFile.defaultPath()) {
            case Err(_) => Assert.assertTrue(false)
            case Ok(calendar) =>
                Assert.assertTrue(List.forAll(s ->
                    List.forAll(r ->
                        String.startsWith({prefix = "${s#season}-"}, r#date),
                        s#rounds
                ), calendar#seasons))
        }

}
