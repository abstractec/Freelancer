//
//  MoneyReportTests.swift
//  FreelancerTests
//

import XCTest
import SwiftData
@testable import Freelancer

@MainActor
final class MoneyReportTests: XCTestCase {
    private var container: ModelContainer!
    private var context: ModelContext!
    private var calendar: Calendar!
    private var project: Freelancer.Project!
    
    override func setUpWithError() throws {
        let schema = Schema([
            Freelancer.Client.self,
            Freelancer.Project.self,
            Freelancer.Task.self,
            Freelancer.Billable.self,
            Freelancer.Rate.self,
            Freelancer.Tax.self,
            Freelancer.UserSettings.self,
            Freelancer.Invoice.self,
        ])
        let configuration = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)
        container = try ModelContainer(for: schema, configurations: [configuration])
        context = container.mainContext
        
        calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        calendar.firstWeekday = 2
        
        project = Freelancer.Project(
            timestamp: Date(),
            name: "Website",
            status: .won,
            details: "",
            tasks: [],
            billables: []
        )
        context.insert(project)
    }
    
    func testSeparatesCurrenciesAndSkipsCancelled() throws {
        let gbp = makeRate(currency: "£", amount: 100)
        let usd = makeRate(currency: "$", amount: 50)
        
        insertTimeBillable(rate: gbp, start: date(2026, 1, 10), hours: 2, status: .paid)
        insertTimeBillable(rate: usd, start: date(2026, 1, 11), hours: 3, status: .invoiced)
        insertTimeBillable(rate: gbp, start: date(2026, 1, 12), hours: 1, status: .cancelled)
        insertFixedBillable(amount: 300000, currency: "THB", start: date(2026, 1, 15), status: .new)
        insertFixedBillable(amount: 8000, currency: "THB", start: date(2026, 1, 16), status: .invoiced)
        
        let reports = MoneyReportBuilder.reports(
            billables: try fetchBillables(),
            duration: .custom,
            display: .month,
            customStart: date(2026, 1, 1),
            customEnd: date(2026, 1, 31),
            now: date(2026, 1, 31),
            calendar: calendar
        )
        
        XCTAssertEqual(reports.map(\.currency), ["THB", "£", "$"])
        XCTAssertEqual(reports[0].total, 8000)
        XCTAssertEqual(reports[0].invoiced, 8000)
        XCTAssertEqual(reports[1].total, 200)
        XCTAssertEqual(reports[1].paid, 200)
        XCTAssertEqual(reports[2].total, 150)
        XCTAssertEqual(reports[2].invoiced, 150)
    }
    
    func testGroupsByDayWeekAndMonth() throws {
        let rate = makeRate(currency: "£", amount: 100)
        insertTimeBillable(rate: rate, start: date(2026, 3, 2), hours: 1, status: .paid) // Monday
        insertTimeBillable(rate: rate, start: date(2026, 3, 3), hours: 2, status: .paid)
        insertTimeBillable(rate: rate, start: date(2026, 4, 1), hours: 4, status: .invoiced)
        
        let billables = try fetchBillables()
        let now = date(2026, 4, 30)
        
        let daily = MoneyReportBuilder.reports(
            billables: billables,
            duration: .custom,
            display: .day,
            customStart: date(2026, 3, 1),
            customEnd: date(2026, 4, 30),
            now: now,
            calendar: calendar
        )
        XCTAssertEqual(daily[0].buckets.first { calendar.isDate($0.start, inSameDayAs: date(2026, 3, 2)) }?.paid, 100)
        XCTAssertEqual(daily[0].buckets.first { calendar.isDate($0.start, inSameDayAs: date(2026, 3, 3)) }?.paid, 200)
        XCTAssertEqual(daily[0].buckets.first { calendar.isDate($0.start, inSameDayAs: date(2026, 3, 4)) }?.total, 0)
        
        let weekly = MoneyReportBuilder.reports(
            billables: billables,
            duration: .custom,
            display: .week,
            customStart: date(2026, 3, 1),
            customEnd: date(2026, 4, 30),
            now: now,
            calendar: calendar
        )
        let weekOfMarch2 = calendar.dateInterval(of: .weekOfYear, for: date(2026, 3, 2))!.start
        XCTAssertEqual(weekly[0].buckets.first { $0.start == weekOfMarch2 }?.paid, 300)
        
        let monthly = MoneyReportBuilder.reports(
            billables: billables,
            duration: .custom,
            display: .month,
            customStart: date(2026, 3, 1),
            customEnd: date(2026, 4, 30),
            now: now,
            calendar: calendar
        )
        XCTAssertEqual(monthly[0].buckets.count, 2)
        XCTAssertEqual(monthly[0].buckets[0].paid, 300)
        XCTAssertEqual(monthly[0].buckets[1].invoiced, 400)
    }
    
    func testDurationFiltersOutOlderWork() throws {
        let rate = makeRate(currency: "£", amount: 100)
        insertTimeBillable(rate: rate, start: date(2026, 1, 1), hours: 5, status: .paid)
        insertTimeBillable(rate: rate, start: date(2026, 3, 20), hours: 1, status: .paid)
        
        let reports = MoneyReportBuilder.reports(
            billables: try fetchBillables(),
            duration: .last30Days,
            display: .day,
            customStart: date(2026, 1, 1),
            customEnd: date(2026, 3, 31),
            now: date(2026, 3, 31),
            calendar: calendar
        )
        
        XCTAssertEqual(reports.count, 1)
        XCTAssertEqual(reports[0].total, 100)
        XCTAssertEqual(reports[0].buckets.count, 30)
    }
    
    private func makeRate(currency: String, amount: Int) -> Freelancer.Rate {
        let rate = Freelancer.Rate(
            name: "Hourly \(currency)",
            amount: amount,
            currency: currency,
            timeInterval: .hour,
            timeUnit: 1,
            project: project
        )
        context.insert(rate)
        return rate
    }
    
    private func insertTimeBillable(
        rate: Freelancer.Rate,
        start: Date,
        hours: Int,
        status: Freelancer.BillableStatus
    ) {
        let end = calendar.date(byAdding: .hour, value: hours, to: start) ?? start
        let billable = Freelancer.Billable(
            start: start,
            end: end,
            details: "Work",
            project: project,
            rate: rate
        )
        billable.status = status
        context.insert(billable)
    }
    
    private func insertFixedBillable(
        amount: Double,
        currency: String,
        start: Date,
        status: Freelancer.BillableStatus
    ) {
        let billable = Freelancer.Billable(
            start: start,
            end: start,
            details: "Fixed",
            project: project,
            kind: .fixed,
            fixedAmount: amount,
            currency: currency
        )
        billable.status = status
        context.insert(billable)
    }
    
    private func fetchBillables() throws -> [Freelancer.Billable] {
        try context.fetch(FetchDescriptor<Freelancer.Billable>())
    }
    
    private func date(_ year: Int, _ month: Int, _ day: Int) -> Date {
        calendar.date(from: DateComponents(year: year, month: month, day: day, hour: 9))!
    }
}
