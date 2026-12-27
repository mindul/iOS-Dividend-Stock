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
                    if dashboard.received.payments.isEmpty && dashboard.summary.payments.isEmpty && dashboard.schedule.isEmpty {
                        MascotEmptyView(title: "아직 모을 배당이 없습니다", message: "보유 탭에서 배당주를 추가하면 받을 배당금과 일정이 여기에 나타납니다.") {}
                            .listRowBackground(Color.clear)
                    } else {
                        ReceivedSection(received: dashboard.received)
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

private struct BigAmount: View {
    let title: String
    let amount: Decimal

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            OneLineText(title).foregroundStyle(.secondary)
            Text(Formatting.won(amount)).font(.largeTitle.bold()).monospacedDigit().lineLimit(1).minimumScaleFactor(0.5)
        }
        .accessibilityElement(children: .combine)
    }
}

private struct ReceivedSection: View {
    let received: ForecastSummary

    var body: some View {
        Section {
            BigAmount(title: "지난 12개월 배당금 (세후)", amount: received.confirmedNet)
        } footer: {
            Text(received.payments.isEmpty
                ? "거래 기록으로 보면 지난 12개월 동안 받은 배당이 없습니다."
                : "거래 기록의 당시 보유 수량으로 계산했습니다. 실제 입금액과 조금 다를 수 있습니다.")
        }
    }
}

private struct TotalSection: View {
    let summary: ForecastSummary

    var body: some View {
        Section {
            BigAmount(title: "앞으로 12개월 예상 배당금 (세후)", amount: summary.confirmedNet + summary.estimatedNet)
            ValueRow(title: "확정", value: Formatting.won(summary.confirmedNet))
            ValueRow(title: "추정", value: Formatting.won(summary.estimatedNet))
        } footer: {
            Text(footnote)
        }
    }

    private var footnote: String {
        let base = "추정은 최근 1년 배당이 그대로 반복된다고 가정한 금액입니다."
        return base + (summary.payments.contains(where: \.isOutlierAdjusted) ? " 일시적으로 컸던 배당은 평소 수준으로 낮췄습니다." : "")
            + (summary.payments.contains(where: \.isSwitchAdjusted) ? " 분기배당으로 바꾼 회사의 결산배당은 분기로 나눠 준 만큼 낮췄습니다." : "")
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
                    if item.isSwitchAdjusted { Text("분기배당 전환 반영").font(.caption).foregroundStyle(.secondary) }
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
