//
//  ReportsView.swift
//  Freelancer
//

import Charts
import SwiftData
import SwiftUI

struct ReportsView: View {
    @Query private var billables: [Billable]
    
    @State private var duration: ReportDuration = .last12Months
    @State private var display: ReportDisplay = .month
    @State private var customStart: Date = Calendar.current.date(byAdding: .month, value: -12, to: Date()) ?? Date()
    @State private var customEnd: Date = Date()
    
    private var reports: [CurrencyMoneyReport] {
        MoneyReportBuilder.reports(
            billables: billables,
            duration: duration,
            display: display,
            customStart: customStart,
            customEnd: customEnd
        )
    }
    
    var body: some View {
        Group {
            if billables.filter({ $0.status == .invoiced || $0.status == .paid }).isEmpty {
                ContentUnavailableView(
                    "No Invoiced Work",
                    systemImage: "chart.bar",
                    description: Text("Issue an invoice to see money over time.")
                )
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 20) {
                        filters
                        
                        if reports.isEmpty {
                            ContentUnavailableView(
                                "No money in this period",
                                systemImage: "chart.bar.xaxis",
                                description: Text("Try a longer duration, or invoice work in this range.")
                            )
                            .frame(maxWidth: .infinity, minHeight: 240)
                        } else {
                            ForEach(reports) { report in
                                CurrencyReportCard(report: report, display: display)
                            }
                        }
                        
                        Text("Amounts are invoiced billable totals before tax, dated by when the work started. Uninvoiced and cancelled entries are left out. Currencies are never mixed.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .padding()
                }
            }
        }
        .navigationTitle("Reports")
        .onChange(of: duration) { _, newDuration in
            display = newDuration.recommendedDisplay
        }
    }
    
    private var filters: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline, spacing: 16) {
                Picker("Duration", selection: $duration) {
                    ForEach(ReportDuration.allCases) { option in
                        Text(option.title).tag(option)
                    }
                }
                .pickerStyle(.menu)
                
                Spacer(minLength: 8)
                
                Picker("Display", selection: $display) {
                    ForEach(ReportDisplay.allCases) { option in
                        Text(option.title).tag(option)
                    }
                }
                .pickerStyle(.segmented)
                .frame(maxWidth: 280)
            }
            
            if duration == .custom {
                HStack(spacing: 16) {
                    DatePicker("From", selection: $customStart, displayedComponents: .date)
                    DatePicker("To", selection: $customEnd, displayedComponents: .date)
                }
            }
        }
    }
}

private struct CurrencyReportCard: View {
    let report: CurrencyMoneyReport
    let display: ReportDisplay
    
    private var points: [MoneyReportChartPoint] {
        MoneyReportBuilder.chartPoints(for: report)
    }
    
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                Text(report.displayCurrency)
                    .font(.title2.weight(.semibold))
                Spacer()
                Text(MoneyReportBuilder.formattedAmount(report.total, currency: report.currency))
                    .font(.title3.monospacedDigit().weight(.semibold))
            }
            
            HStack(spacing: 16) {
                statusTotal(.invoiced, amount: report.invoiced)
                statusTotal(.paid, amount: report.paid)
            }
            
            Chart(points) { point in
                BarMark(
                    x: .value("Period", point.bucketStart, unit: display.calendarComponent),
                    y: .value("Amount", point.amount)
                )
                .foregroundStyle(by: .value("Status", point.status.title))
            }
            .chartForegroundStyleScale([
                ReportMoneyStatus.invoiced.title: Color.blue,
                ReportMoneyStatus.paid.title: Color.green,
            ])
            .chartLegend(position: .bottom, alignment: .leading)
            .chartXAxis {
                AxisMarks(values: .stride(by: display.calendarComponent, count: axisStride)) { value in
                    AxisGridLine()
                    AxisTick()
                    AxisValueLabel {
                        if let date = value.as(Date.self) {
                            Text(MoneyReportBuilder.bucketLabel(for: date, display: display))
                        }
                    }
                }
            }
            .chartYAxis {
                AxisMarks { value in
                    AxisGridLine()
                    AxisValueLabel {
                        if let amount = value.as(Double.self) {
                            Text(amount, format: .number.notation(.compactName))
                        }
                    }
                }
            }
            .chartXScale(range: .plotDimension(startPadding: 12, endPadding: 20))
            .chartScrollableAxes(isScrollable ? .horizontal : [])
            .modifier(VisibleDomainModifier(isEnabled: isScrollable, length: visibleDomainLength))
            .frame(minHeight: 260)
        }
        .padding()
        .background(.quaternary.opacity(0.35), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }
    
    private func statusTotal(_ status: ReportMoneyStatus, amount: Double) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(status.title)
                .font(.caption)
                .foregroundStyle(.secondary)
            Text(MoneyReportBuilder.formattedAmount(amount, currency: report.currency))
                .font(.subheadline.monospacedDigit())
        }
    }
    
    private var isScrollable: Bool {
        report.buckets.count > visibleBucketCount
    }
    
    private var visibleBucketCount: Int {
        switch display {
        case .day: return 31
        case .week: return 16
        case .month: return 18
        }
    }
    
    private var axisStride: Int {
        let count = report.buckets.count
        switch display {
        case .day:
            if count > 60 { return 14 }
            if count > 21 { return 7 }
            return 1
        case .week:
            return count > 16 ? 2 : 1
        case .month:
            return count > 18 ? 2 : 1
        }
    }
    
    private var visibleDomainLength: TimeInterval {
        let day: TimeInterval = 24 * 60 * 60
        switch display {
        case .day:
            return day * Double(visibleBucketCount)
        case .week:
            return day * 7 * Double(visibleBucketCount)
        case .month:
            return day * 31 * Double(visibleBucketCount)
        }
    }
}

private struct VisibleDomainModifier: ViewModifier {
    let isEnabled: Bool
    let length: TimeInterval
    
    func body(content: Content) -> some View {
        if isEnabled {
            content.chartXVisibleDomain(length: length)
        } else {
            content
        }
    }
}

#Preview {
    NavigationStack {
        ReportsView()
    }
    .modelContainer(ModelData.shared.modelContainer)
}
