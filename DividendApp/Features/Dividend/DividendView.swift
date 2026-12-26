import DividendCore
import DividendStore
import SwiftUI

struct DividendView: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        NavigationStack {
            List {
                StatusSection()
                if let dashboard = app.dashboard {
                    if dashboard.summary.payments.isEmpty && dashboard.schedule.isEmpty {
                        SquirrelEmptyView(title: "아직 모을 배당이 없습니다", message: "보유 탭에서 배당주를 추가하면 받을 배당금과 일정이 여기에 나타납니다.") {}
                            .listRowBackground(Color.clear)
                    } else {
                        TotalSection(summary: dashboard.summary)
                        Section("월별 배당금") {
                            MonthlyChart(months: dashboard.months)
                            if dashboard.summary.undatedNet > 0 {
                                ValueRow(title: "지급일 미정", value: Formatting.won(dashboard.summary.undatedNet))
                            }
                        }
                        ScheduleSection(items: dashboard.schedule)
                    }
                } else if !app.isLoaded {
                    ProgressView().frame(maxWidth: .infinity)
                }
            }
            .navigationTitle("배당")
            .refreshable { await app.refresh(force: true) }
        }
    }
}

private struct TotalSection: View {
    let summary: ForecastSummary

    var body: some View {
        Section {
            VStack(alignment: .leading, spacing: 4) {
                Text("앞으로 12개월 예상 배당금 (세후)").font(.subheadline).foregroundStyle(.secondary)
                Text(Formatting.won(summary.confirmedNet + summary.estimatedNet))
                    .font(.largeTitle.bold()).monospacedDigit().minimumScaleFactor(0.6)
            }
            .accessibilityElement(children: .combine)
            ValueRow(title: "확정", value: Formatting.won(summary.confirmedNet))
            ValueRow(title: "추정", value: Formatting.won(summary.estimatedNet))
        } footer: {
            Text(footnote)
        }
    }

    private var footnote: String {
        let base = "추정은 최근 1년 배당이 그대로 반복된다고 가정한 금액입니다."
        return summary.payments.contains(where: \.isOutlierAdjusted) ? base + " 일시적으로 컸던 배당은 평소 수준으로 낮췄습니다." : base
    }
}

private struct ScheduleSection: View {
    let items: [ScheduleItem]

    var body: some View {
        Section("다가오는 일정") {
            if items.isEmpty { Text("예정된 일정이 없습니다").foregroundStyle(.secondary) }
            ForEach(items) { item in
                VStack(alignment: .leading, spacing: 2) {
                    HStack {
                        Text(item.name).font(.headline)
                        Spacer()
                        Text(Formatting.day(item.date)).monospacedDigit()
                    }
                    HStack {
                        Label(item.kind == .lastBuy ? "마지막 매수일" : "지급", systemImage: item.kind == .lastBuy ? "cart" : "banknote")
                        Spacer()
                        Text(detail(item))
                    }
                    .font(.subheadline).foregroundStyle(.secondary)
                    if item.isOutlierAdjusted { Text("일시적 배당 제외").font(.caption).foregroundStyle(.secondary) }
                    if item.isApproximate { Text("휴장일 미반영").font(.caption).foregroundStyle(.secondary) }
                }
                .accessibilityElement(children: .combine)
            }
        }
    }

    private func detail(_ item: ScheduleItem) -> String {
        guard item.isAmountKnown else { return "금액 미정" }
        guard let net = item.net else { return "금액 발표됨" }
        return (item.isEstimated ? "추정 " : "확정 ") + Formatting.won(net)
    }
}
