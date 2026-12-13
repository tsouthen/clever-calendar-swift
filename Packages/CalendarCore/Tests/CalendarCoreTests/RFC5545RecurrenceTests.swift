import Foundation
import Testing
@testable import CalendarCore

/// The recurrence examples from RFC 5545 §3.8.5.3, all in America/New_York.
struct RFC5545RecurrenceTests {
    /// Expands `rrule` from `dtstart` and returns up to `limit` starts as "yyyyMMddTHHmm".
    private func expand(
        _ dtstart: String,
        _ rrule: String,
        exdate: String? = nil,
        limit: Int = 1000,
        to: String = "20100101"
    ) throws -> [String] {
        var body = "UID:rfc\r\nDTSTART;TZID=America/New_York:\(dtstart)\r\nDURATION:PT1H\r\nRRULE:\(rrule)"
        if let exdate { body += "\r\nEXDATE;TZID=America/New_York:\(exdate)" }
        let found = try occurrences(calendar(body), from: "19960101", to: to)
        return found.prefix(limit).map { stamp($0.start, TestZones.newYork) }
    }

    /// "19970902" … → "19970902T0900" …
    private func at9(_ days: String...) -> [String] {
        days.map { $0 + "T0900" }
    }

    @Test func dailyForTenOccurrences() throws {
        #expect(try expand("19970902T090000", "FREQ=DAILY;COUNT=10") == at9(
            "19970902", "19970903", "19970904", "19970905", "19970906",
            "19970907", "19970908", "19970909", "19970910", "19970911"))
    }

    @Test func dailyUntilDecember24() throws {
        let result = try expand("19970902T090000", "FREQ=DAILY;UNTIL=19971224T000000Z")
        #expect(result.count == 113)
        #expect(result.first == "19970902T0900")
        #expect(result.last == "19971223T0900")
    }

    @Test func everyOtherDay() throws {
        #expect(try expand("19970902T090000", "FREQ=DAILY;INTERVAL=2", limit: 5) == at9(
            "19970902", "19970904", "19970906", "19970908", "19970910"))
    }

    @Test func everyTenDaysFiveOccurrences() throws {
        #expect(try expand("19970902T090000", "FREQ=DAILY;INTERVAL=10;COUNT=5") == at9(
            "19970902", "19970912", "19970922", "19971002", "19971012"))
    }

    @Test(arguments: [
        "FREQ=YEARLY;UNTIL=20000131T140000Z;BYMONTH=1;BYDAY=SU,MO,TU,WE,TH,FR,SA",
        "FREQ=DAILY;UNTIL=20000131T140000Z;BYMONTH=1",
    ])
    func everyDayInJanuaryForThreeYears(rule: String) throws {
        let result = try expand("19980101T090000", rule)
        #expect(result.count == 93)
        #expect(result.first == "19980101T0900")
        #expect(result.last == "20000131T0900")
        #expect(result.allSatisfy { $0.dropFirst(4).hasPrefix("01") })
    }

    @Test func weeklyForTenOccurrencesAcrossDSTEnd() throws {
        #expect(try expand("19970902T090000", "FREQ=WEEKLY;COUNT=10") == at9(
            "19970902", "19970909", "19970916", "19970923", "19970930",
            "19971007", "19971014", "19971021", "19971028", "19971104"))
    }

    @Test func everyOtherWeek() throws {
        #expect(try expand("19970902T090000", "FREQ=WEEKLY;INTERVAL=2;WKST=SU", limit: 5) == at9(
            "19970902", "19970916", "19970930", "19971014", "19971028"))
    }

    @Test(arguments: [
        "FREQ=WEEKLY;UNTIL=19971007T000000Z;WKST=SU;BYDAY=TU,TH",
        "FREQ=WEEKLY;COUNT=10;WKST=SU;BYDAY=TU,TH",
    ])
    func weeklyOnTuesdayAndThursdayForFiveWeeks(rule: String) throws {
        #expect(try expand("19970902T090000", rule) == at9(
            "19970902", "19970904", "19970909", "19970911", "19970916",
            "19970918", "19970923", "19970925", "19970930", "19971002"))
    }

    @Test func everyOtherWeekMondayWednesdayFriday() throws {
        let result = try expand("19970901T090000", "FREQ=WEEKLY;INTERVAL=2;UNTIL=19971224T000000Z;WKST=SU;BYDAY=MO,WE,FR")
        #expect(result == at9(
            "19970901", "19970903", "19970905", "19970915", "19970917", "19970919", "19970929",
            "19971001", "19971003", "19971013", "19971015", "19971017", "19971027", "19971029", "19971031",
            "19971110", "19971112", "19971114", "19971124", "19971126", "19971128",
            "19971208", "19971210", "19971212", "19971222"))
    }

    @Test func everyOtherWeekTuesdayThursdayEightTimes() throws {
        #expect(try expand("19970902T090000", "FREQ=WEEKLY;INTERVAL=2;COUNT=8;WKST=SU;BYDAY=TU,TH") == at9(
            "19970902", "19970904", "19970916", "19970918", "19970930", "19971002", "19971014", "19971016"))
    }

    @Test func monthlyOnFirstFriday() throws {
        #expect(try expand("19970905T090000", "FREQ=MONTHLY;COUNT=10;BYDAY=1FR") == at9(
            "19970905", "19971003", "19971107", "19971205", "19980102",
            "19980206", "19980306", "19980403", "19980501", "19980605"))
    }

    @Test func everyOtherMonthFirstAndLastSunday() throws {
        #expect(try expand("19970907T090000", "FREQ=MONTHLY;INTERVAL=2;COUNT=10;BYDAY=1SU,-1SU") == at9(
            "19970907", "19970928", "19971102", "19971130", "19980104",
            "19980125", "19980301", "19980329", "19980503", "19980531"))
    }

    @Test func monthlySecondToLastMonday() throws {
        #expect(try expand("19970922T090000", "FREQ=MONTHLY;COUNT=6;BYDAY=-2MO") == at9(
            "19970922", "19971020", "19971117", "19971222", "19980119", "19980216"))
    }

    @Test func monthlyThirdToLastDay() throws {
        #expect(try expand("19970928T090000", "FREQ=MONTHLY;BYMONTHDAY=-3", limit: 6) == at9(
            "19970928", "19971029", "19971128", "19971229", "19980129", "19980226"))
    }

    @Test func monthlyOnSecondAndFifteenth() throws {
        #expect(try expand("19970902T090000", "FREQ=MONTHLY;COUNT=10;BYMONTHDAY=2,15") == at9(
            "19970902", "19970915", "19971002", "19971015", "19971102",
            "19971115", "19971202", "19971215", "19980102", "19980115"))
    }

    @Test func monthlyOnFirstAndLastDay() throws {
        #expect(try expand("19970930T090000", "FREQ=MONTHLY;COUNT=10;BYMONTHDAY=1,-1") == at9(
            "19970930", "19971001", "19971031", "19971101", "19971130",
            "19971201", "19971231", "19980101", "19980131", "19980201"))
    }

    @Test func every18MonthsTenthToFifteenth() throws {
        #expect(try expand("19970910T090000", "FREQ=MONTHLY;INTERVAL=18;COUNT=10;BYMONTHDAY=10,11,12,13,14,15") == at9(
            "19970910", "19970911", "19970912", "19970913", "19970914",
            "19970915", "19990310", "19990311", "19990312", "19990313"))
    }

    @Test func everyTuesdayEveryOtherMonth() throws {
        #expect(try expand("19970902T090000", "FREQ=MONTHLY;INTERVAL=2;BYDAY=TU", limit: 13) == at9(
            "19970902", "19970909", "19970916", "19970923", "19970930",
            "19971104", "19971111", "19971118", "19971125",
            "19980106", "19980113", "19980120", "19980127"))
    }

    @Test func yearlyInJuneAndJuly() throws {
        #expect(try expand("19970610T090000", "FREQ=YEARLY;COUNT=10;BYMONTH=6,7") == at9(
            "19970610", "19970710", "19980610", "19980710", "19990610",
            "19990710", "20000610", "20000710", "20010610", "20010710"))
    }

    @Test func everyOtherYearJanuaryToMarch() throws {
        #expect(try expand("19970310T090000", "FREQ=YEARLY;INTERVAL=2;COUNT=10;BYMONTH=1,2,3") == at9(
            "19970310", "19990110", "19990210", "19990310", "20010110",
            "20010210", "20010310", "20030110", "20030210", "20030310"))
    }

    @Test func everyThirdYearOnDays1_100_200() throws {
        #expect(try expand("19970101T090000", "FREQ=YEARLY;INTERVAL=3;COUNT=10;BYYEARDAY=1,100,200") == at9(
            "19970101", "19970410", "19970719", "20000101", "20000409",
            "20000718", "20030101", "20030410", "20030719", "20060101"))
    }

    @Test func every20thMondayOfTheYear() throws {
        #expect(try expand("19970519T090000", "FREQ=YEARLY;BYDAY=20MO", limit: 3) == at9(
            "19970519", "19980518", "19990517"))
    }

    @Test func mondayOfWeek20() throws {
        #expect(try expand("19970512T090000", "FREQ=YEARLY;BYWEEKNO=20;BYDAY=MO", limit: 3) == at9(
            "19970512", "19980511", "19990517"))
    }

    @Test func everyThursdayInMarch() throws {
        #expect(try expand("19970313T090000", "FREQ=YEARLY;BYMONTH=3;BYDAY=TH", limit: 11) == at9(
            "19970313", "19970320", "19970327",
            "19980305", "19980312", "19980319", "19980326",
            "19990304", "19990311", "19990318", "19990325"))
    }

    @Test func everyThursdayInSummer() throws {
        #expect(try expand("19970605T090000", "FREQ=YEARLY;BYDAY=TH;BYMONTH=6,7,8", limit: 13) == at9(
            "19970605", "19970612", "19970619", "19970626",
            "19970703", "19970710", "19970717", "19970724", "19970731",
            "19970807", "19970814", "19970821", "19970828"))
    }

    @Test func everyFridayThe13th() throws {
        #expect(try expand("19970902T090000", "FREQ=MONTHLY;BYDAY=FR;BYMONTHDAY=13", exdate: "19970902T090000", limit: 5) == at9(
            "19980213", "19980313", "19981113", "19990813", "20001013"))
    }

    @Test func firstSaturdayAfterFirstSunday() throws {
        #expect(try expand("19970913T090000", "FREQ=MONTHLY;BYDAY=SA;BYMONTHDAY=7,8,9,10,11,12,13", limit: 10) == at9(
            "19970913", "19971011", "19971108", "19971213", "19980110",
            "19980207", "19980307", "19980411", "19980509", "19980613"))
    }

    @Test func usPresidentialElectionDay() throws {
        #expect(try expand("19961105T090000", "FREQ=YEARLY;INTERVAL=4;BYMONTH=11;BYDAY=TU;BYMONTHDAY=2,3,4,5,6,7,8", limit: 3) == at9(
            "19961105", "20001107", "20041102"))
    }

    @Test func thirdTuesdayWednesdayOrThursday() throws {
        #expect(try expand("19970904T090000", "FREQ=MONTHLY;COUNT=3;BYDAY=TU,WE,TH;BYSETPOS=3") == at9(
            "19970904", "19971007", "19971106"))
    }

    @Test func secondToLastWeekday() throws {
        #expect(try expand("19970929T090000", "FREQ=MONTHLY;BYDAY=MO,TU,WE,TH,FR;BYSETPOS=-2", limit: 7) == at9(
            "19970929", "19971030", "19971127", "19971230", "19980129", "19980226", "19980330"))
    }

    @Test func invalidDatesAreSkipped() throws {
        #expect(try expand("20070115T090000", "FREQ=MONTHLY;BYMONTHDAY=15,30;COUNT=5") == at9(
            "20070115", "20070130", "20070215", "20070315", "20070330"))
    }

    @Test func weekStartMondayVersusSunday() throws {
        #expect(try expand("19970805T090000", "FREQ=WEEKLY;INTERVAL=2;COUNT=4;BYDAY=TU,SU;WKST=MO") == at9(
            "19970805", "19970810", "19970819", "19970824"))
        #expect(try expand("19970805T090000", "FREQ=WEEKLY;INTERVAL=2;COUNT=4;BYDAY=TU,SU;WKST=SU") == at9(
            "19970805", "19970817", "19970819", "19970831"))
    }

    @Test func hourlyEveryThreeHours() throws {
        #expect(try expand("19970902T090000", "FREQ=HOURLY;INTERVAL=3;UNTIL=19970902T210000Z") == [
            "19970902T0900", "19970902T1200", "19970902T1500"])
    }

    @Test func monthlyOn31stSkipsShortMonths() throws {
        #expect(try expand("20260131T090000", "FREQ=MONTHLY;COUNT=4", to: "20300101") == at9(
            "20260131", "20260331", "20260531", "20260731"))
    }

    @Test func leapDayYearlyOnlyInLeapYears() throws {
        #expect(try expand("20240229T090000", "FREQ=YEARLY;COUNT=3", to: "20400101") == at9(
            "20240229", "20280229", "20320229"))
    }
}
