//
//  MoneyReport.swift
//  Freelancer
//

import Foundation

enum ReportDisplay: String, CaseIterable, Identifiable {
    case day
    case week
    case month
    
    var id: Self { self }
    
    var title: String {
        switch self {
        case .day: return "Day"
        case .week: return "Week"
        case .month: return "Month"
        }
    }
    
    var calendarComponent: Calendar.Component {
        switch self {
        case .day: return .day
        case .week: return .weekOfYear
        case .month: return .month
        }
    }
}

enum ReportDuration: String, CaseIterable, Identifiable {
    case last7Days
    case last30Days
    case last90Days
    case last12Months
    case thisYear
    case allTime
    case custom
    
    var id: Self { self }
    
    var title: String {
        switch self {
        case .last7Days: return "Last 7 days"
        case .last30Days: return "Last 30 days"
        case .last90Days: return "Last 90 days"
        case .last12Months: return "Last 12 months"
        case .thisYear: return "This year"
        case .allTime: return "All time"
        case .custom: return "Custom"
        }
    }
    
    var recommendedDisplay: ReportDisplay {
        switch self {
        case .last7Days, .last30Days:
            return .day
        case .last90Days:
            return .week
        case .last12Months, .thisYear, .allTime, .custom:
            return .month
        }
    }
}

enum ReportMoneyStatus: String, CaseIterable, Identifiable {
    case invoiced
    case paid
    
    var id: Self { self }
    
    var title: String {
        switch self {
        case .invoiced: return "Invoiced"
        case .paid: return "Paid"
        }
    }
}

struct MoneyReportBucket: Identifiable, Hashable {
    var id: Date { start }
    let start: Date
    var invoiced: Double
    var paid: Double
    
    var total: Double { invoiced + paid }
    
    func amount(for status: ReportMoneyStatus) -> Double {
        switch status {
        case .invoiced: return invoiced
        case .paid: return paid
        }
    }
}

struct CurrencyMoneyReport: Identifiable, Hashable {
    var id: String { currency }
    let currency: String
    let buckets: [MoneyReportBucket]
    
    var invoiced: Double { buckets.reduce(0) { $0 + $1.invoiced } }
    var paid: Double { buckets.reduce(0) { $0 + $1.paid } }
    var total: Double { buckets.reduce(0) { $0 + $1.total } }
    
    var displayCurrency: String {
        currency.isEmpty ? "No currency" : currency
    }
}

struct MoneyReportChartPoint: Identifiable, Hashable {
    var id: String { "\(bucketStart.timeIntervalSince1970)-\(status.rawValue)" }
    let bucketStart: Date
    let status: ReportMoneyStatus
    let amount: Double
}

enum MoneyReportBuilder {
    static let missingCurrencyLabel = "No currency"
    
    static func reports(
        billables: [Billable],
        duration: ReportDuration,
        display: ReportDisplay,
        customStart: Date,
        customEnd: Date,
        now: Date = Date(),
        calendar: Calendar = .current
    ) -> [CurrencyMoneyReport] {
        let range = dateRange(
            duration: duration,
            customStart: customStart,
            customEnd: customEnd,
            billables: billables,
            now: now,
            calendar: calendar
        )
        let bucketStarts = bucketStarts(from: range.start, through: range.end, display: display, calendar: calendar)
        guard !bucketStarts.isEmpty else { return [] }
        
        let helper = BillableHelper()
        var totals: [String: [Date: MoneyReportBucket]] = [:]
        
        for billable in billables {
            let status = billable.status ?? .new
            guard status == .invoiced || status == .paid else { continue }
            guard billable.start >= range.start && billable.start <= range.end else { continue }
            
            let amount = helper.amount(for: billable)
            guard amount != 0 else { continue }
            
            let currency = normalizedCurrency(helper.currency(for: billable))
            let bucketStart = startOfBucket(for: billable.start, display: display, calendar: calendar)
            guard bucketStarts.contains(bucketStart) else { continue }
            
            var currencyBuckets = totals[currency] ?? Dictionary(
                uniqueKeysWithValues: bucketStarts.map { start in
                    (start, MoneyReportBucket(start: start, invoiced: 0, paid: 0))
                }
            )
            var bucket = currencyBuckets[bucketStart] ?? MoneyReportBucket(start: bucketStart, invoiced: 0, paid: 0)
            
            switch status {
            case .paid:
                bucket.paid += amount
            case .invoiced:
                bucket.invoiced += amount
            case .new, .cancelled:
                break
            }
            
            currencyBuckets[bucketStart] = bucket
            totals[currency] = currencyBuckets
        }
        
        return totals.keys.sorted { lhs, rhs in
            let leftTotal = totals[lhs]?.values.reduce(0) { $0 + $1.total } ?? 0
            let rightTotal = totals[rhs]?.values.reduce(0) { $0 + $1.total } ?? 0
            if leftTotal != rightTotal {
                return leftTotal > rightTotal
            }
            return lhs.localizedCaseInsensitiveCompare(rhs) == .orderedAscending
        }
        .map { currency in
            let buckets = bucketStarts.map { start in
                totals[currency]?[start] ?? MoneyReportBucket(start: start, invoiced: 0, paid: 0)
            }
            return CurrencyMoneyReport(currency: currency, buckets: buckets)
        }
    }
    
    static func chartPoints(for report: CurrencyMoneyReport) -> [MoneyReportChartPoint] {
        report.buckets.flatMap { bucket in
            ReportMoneyStatus.allCases.map { status in
                MoneyReportChartPoint(
                    bucketStart: bucket.start,
                    status: status,
                    amount: bucket.amount(for: status)
                )
            }
        }
    }
    
    static func dateRange(
        duration: ReportDuration,
        customStart: Date,
        customEnd: Date,
        billables: [Billable],
        now: Date,
        calendar: Calendar
    ) -> (start: Date, end: Date) {
        let todayStart = calendar.startOfDay(for: now)
        let todayEnd = endOfDay(for: now, calendar: calendar)
        
        switch duration {
        case .last7Days:
            return (startOfDay(daysBefore: 6, from: todayStart, calendar: calendar), todayEnd)
        case .last30Days:
            return (startOfDay(daysBefore: 29, from: todayStart, calendar: calendar), todayEnd)
        case .last90Days:
            return (startOfDay(daysBefore: 89, from: todayStart, calendar: calendar), todayEnd)
        case .last12Months:
            let start = calendar.date(byAdding: .month, value: -12, to: todayStart) ?? todayStart
            return (calendar.startOfDay(for: start), todayEnd)
        case .thisYear:
            let start = calendar.date(from: calendar.dateComponents([.year], from: todayStart)) ?? todayStart
            return (start, todayEnd)
        case .allTime:
            let starts = billables
                .filter { $0.status == .invoiced || $0.status == .paid }
                .map(\.start)
            let earliest = starts.min() ?? todayStart
            let latest = starts.max() ?? todayStart
            let start = calendar.startOfDay(for: min(earliest, todayStart))
            let end = endOfDay(for: max(latest, now), calendar: calendar)
            return (start, end)
        case .custom:
            let start = calendar.startOfDay(for: min(customStart, customEnd))
            let end = endOfDay(for: max(customStart, customEnd), calendar: calendar)
            return (start, end)
        }
    }
    
    static func formattedAmount(_ amount: Double, currency: String) -> String {
        let amountText = String(format: "%.2f", amount)
        if currency.isEmpty {
            return amountText
        }
        return "\(currency) \(amountText)"
    }
    
    static func bucketLabel(for date: Date, display: ReportDisplay, calendar: Calendar = .current) -> String {
        switch display {
        case .day:
            return date.formatted(.dateTime.month(.abbreviated).day())
        case .week:
            return date.formatted(.dateTime.month(.abbreviated).day())
        case .month:
            return date.formatted(.dateTime.month(.abbreviated).year())
        }
    }
    
    private static func normalizedCurrency(_ currency: String) -> String {
        currency.trimmingCharacters(in: .whitespacesAndNewlines)
    }
    
    private static func startOfDay(daysBefore days: Int, from date: Date, calendar: Calendar) -> Date {
        calendar.date(byAdding: .day, value: -days, to: date) ?? date
    }
    
    private static func endOfDay(for date: Date, calendar: Calendar) -> Date {
        let start = calendar.startOfDay(for: date)
        let next = calendar.date(byAdding: .day, value: 1, to: start) ?? start
        return next.addingTimeInterval(-0.001)
    }
    
    private static func startOfBucket(for date: Date, display: ReportDisplay, calendar: Calendar) -> Date {
        switch display {
        case .day:
            return calendar.startOfDay(for: date)
        case .week:
            return calendar.dateInterval(of: .weekOfYear, for: date)?.start ?? calendar.startOfDay(for: date)
        case .month:
            let components = calendar.dateComponents([.year, .month], from: date)
            return calendar.date(from: components) ?? calendar.startOfDay(for: date)
        }
    }
    
    private static func bucketStarts(
        from start: Date,
        through end: Date,
        display: ReportDisplay,
        calendar: Calendar
    ) -> [Date] {
        var starts: [Date] = []
        var current = startOfBucket(for: start, display: display, calendar: calendar)
        let last = startOfBucket(for: end, display: display, calendar: calendar)
        
        while current <= last {
            starts.append(current)
            guard let next = calendar.date(byAdding: display.calendarComponent, value: 1, to: current) else {
                break
            }
            current = next
        }
        
        return starts
    }
}
