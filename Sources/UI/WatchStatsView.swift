// SPDX-License-Identifier: GPL-3.0-only
import SwiftUI

/// The menu and detail need a new local date even when no playback updates the snapshot.
struct WatchStatsReader<Content: View>: View {
    @ObservedObject private var store = WatchStatsStore.shared
    @Environment(\.scenePhase) private var phase
    @State private var today = Calendar(identifier: .gregorian).startOfDay(for: Date())
    private let content: (WatchStatsSnapshot, Date) -> Content

    init(@ViewBuilder content: @escaping (WatchStatsSnapshot, Date) -> Content) {
        self.content = content
    }

    var body: some View {
        content(store.snapshot, today)
            .onAppear(perform: refresh)
            .onChange(of: phase) { if $0 == .active { refresh() } }
            .onReceive(NotificationCenter.default.publisher(for: UIApplication.significantTimeChangeNotification)) { _ in
                refresh()
            }
    }

    private func refresh() {
        today = Calendar(identifier: .gregorian).startOfDay(for: Date())
        store.refresh()
    }
}

/// 宽屏下让两栏卡片等高：取两栏自然高度的较大值，再同时以该高度摆放。
struct EqualHeightColumns: Layout {
    var spacing: CGFloat = 20

    private func columnWidth(_ total: CGFloat, count: Int) -> CGFloat {
        max(1, (total - spacing * CGFloat(max(0, count - 1))) / CGFloat(max(1, count)))
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? 0
        let each = columnWidth(width, count: subviews.count)
        let heights = subviews.map { $0.sizeThatFits(ProposedViewSize(width: each, height: nil)).height }
        return CGSize(width: width, height: heights.max() ?? 0)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let each = columnWidth(bounds.width, count: subviews.count)
        var x = bounds.minX
        for subview in subviews {
            subview.place(at: CGPoint(x: x, y: bounds.minY), proposal: ProposedViewSize(width: each, height: bounds.height))
            x += each + spacing
        }
    }
}

private func monthDay(_ date: Date) -> String {
    let calendar = Calendar(identifier: .gregorian)
    return "\(calendar.component(.month, from: date))月\(calendar.component(.day, from: date))日"
}

private func weekday(_ date: Date) -> String {
    let index = Calendar(identifier: .gregorian).component(.weekday, from: date) - 1
    return ["周日", "周一", "周二", "周三", "周四", "周五", "周六"][index]
}

struct WatchSummaryCard: View {
    let snapshot: WatchStatsSnapshot
    let today: Date
    let dates: [Date]
    let colors: ThemeColors

    private var todayDuration: AttributedString {
        let millis = snapshot.millis(on: today)
        let duration = (1_000..<60_000).contains(millis) ? "\(millis / 1_000)秒" : formatWatchDuration(millis)
        var result = AttributedString()
        for character in duration {
            var part = AttributedString(String(character))
            if character.isNumber { part.font = .system(size: 38, weight: .bold, design: .rounded) }
            result.append(part)
        }
        return result
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text("今日观看").font(.subheadline.weight(.medium))
                    Spacer(minLength: 6)
                    Text("\(monthDay(today)) · \(weekday(today))")
                        .font(.caption)
                        .foregroundStyle(colors.muted)
                }
                Text(todayDuration)
                    .font(.body.weight(.medium))
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .accessibilityIdentifier("watchStats.today")
            }
            Divider()
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 8) { metrics(inRow: true) }
                VStack(spacing: 8) { metrics(inRow: false) }
            }
            Divider()
            VStack(alignment: .leading, spacing: 6) {
                Text("观剧小结")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(colors.muted)
                Text(watchReflection(snapshot: snapshot, today: today, dates: dates))
                    .font(.footnote)
                    .lineSpacing(3)
                    .foregroundStyle(colors.ink.opacity(0.86))
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("watchStats.reflection")
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .foregroundStyle(colors.ink)
        .padding(16)
        .background(
            LinearGradient(colors: [colors.surface, colors.soft], startPoint: .bottomLeading, endPoint: .topTrailing),
            in: RoundedRectangle(cornerRadius: 16, style: .continuous)
        )
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(colors.separator, lineWidth: 1))
    }

    @ViewBuilder
    private func metrics(inRow: Bool) -> some View {
        metric("本周", formatWatchDuration(snapshot.weekMillis(today: today)), inRow: inRow)
        if inRow { Spacer(minLength: 0) }
        metric("连续观看", "\(snapshot.streakDays(today: today)) 天", inRow: inRow)
        if inRow { Spacer(minLength: 0) }
        metric("近 730 天", formatWatchDuration(snapshot.totalMillis), inRow: inRow)
    }

    private func metric(_ label: String, _ value: String, inRow: Bool) -> some View {
        let layout = inRow
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
            : AnyLayout(HStackLayout(spacing: 8))
        return layout {
            Text(label).font(.caption).foregroundStyle(colors.muted)
            if !inRow { Spacer(minLength: 0) }
            Text(value).font(.subheadline.weight(.semibold)).monospacedDigit()
        }
        .fixedSize(horizontal: inRow, vertical: true)
        .accessibilityElement(children: .combine)
    }
}

struct WatchHeatmapCard: View {
    let snapshot: WatchStatsSnapshot
    let today: Date
    let dates: [Date]
    let colors: ThemeColors
    let width: CGFloat
    let maxCell: CGFloat
    @State private var picked: Date?

    private var weeks: Int { dates.count / 7 }
    private let labelWidth: CGFloat = 21
    private var cell: CGFloat { min(maxCell, max(1, (width - 32 - labelWidth) / CGFloat(weeks))) }
    private var last: Int { dates.lastIndex(where: { $0 <= today }) ?? 0 }
    private var selected: Int { picked.flatMap { dates.firstIndex(of: $0) } ?? last }

    /// 基线：仅统计过去有观看记录的日子（排除未过完的今天），样本不足 3 天时退回固定分档。
    private var baseline: Int64? {
        watchHeatBaseline(dates.filter { $0 < today }.map { snapshot.millis(on: $0) })
    }

    private func heatColor(_ millis: Int64) -> Color {
        let intensity = watchHeatIntensity(millis, baseline: baseline)
        return intensity <= 0 ? colors.ink.opacity(0.08) : colors.accent.opacity(intensity)
    }

    var body: some View {
        VStack(spacing: 10) {
            HStack {
                Text("观看热力图").font(.headline).accessibilityIdentifier("watchStats.heatmap")
                Spacer(minLength: 6)
                if selected == last {
                    Text("近 \(weeks) 周").font(.caption).foregroundStyle(colors.muted)
                } else {
                    Button("回到今天") { picked = nil }
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(colors.accent)
                        .accessibilityIdentifier("watchStats.returnToday")
                }
            }
            .frame(minHeight: 36)
            grid
            legend
            Divider()
            dayPicker
        }
        .foregroundStyle(colors.ink)
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(colors.surface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(colors.separator, lineWidth: 1))
        .onChange(of: today) { _ in picked = nil }
    }

    private var grid: some View {
        let months = watchHeatmapMonths(dates: dates, today: today)
        let gridWidth = CGFloat(weeks) * cell
        let selection = selected
        return VStack(spacing: 0) {
            // Month labels share the cell stride. Keep the last label inside the calendar.
            ZStack(alignment: .leading) {
                ForEach(months, id: \.column) { item in
                    Text("\(item.month)月")
                        .offset(x: max(0, min(CGFloat(item.column) * cell, gridWidth - 26)))
                }
            }
            .frame(width: gridWidth, height: 18, alignment: .leading)
            .padding(.leading, labelWidth)
            .accessibilityHidden(true)
            ForEach(0..<7, id: \.self) { row in
                HStack(spacing: 0) {
                    Text(["一", "", "三", "", "五", "", "日"][row])
                        .frame(width: labelWidth, height: cell, alignment: .leading)
                        .accessibilityHidden(true)
                    ForEach(0..<weeks, id: \.self) { column in
                        let index = column * 7 + row
                        dayCell(index, isSelected: selection == index)
                    }
                }
            }
        }
        .font(.system(size: 11))
        .foregroundStyle(colors.muted)
        .frame(maxWidth: .infinity, alignment: .center)
    }

    @ViewBuilder
    private func dayCell(_ index: Int, isSelected: Bool) -> some View {
        let date = dates[index]
        if date > today {
            Color.clear.frame(width: cell, height: cell).accessibilityHidden(true)
        } else {
            let millis = snapshot.millis(on: date)
            Button { picked = date } label: {
                RoundedRectangle(cornerRadius: 3, style: .continuous)
                    .fill(heatColor(millis))
                    .padding(isSelected ? 2.5 : 1.5)
                    .frame(width: cell, height: cell)
                    .overlay {
                        if isSelected {
                            RoundedRectangle(cornerRadius: 5, style: .continuous)
                                .strokeBorder(colors.ink, lineWidth: 1.4)
                        }
                    }
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("\(monthDay(date))，\(weekday(date))")
            .accessibilityValue(millis > 0 ? formatWatchDuration(millis) : "未观看")
            .accessibilityAddTraits(isSelected ? .isSelected : [])
            .accessibilityIdentifier("watchStats.cell.\(index)")
        }
    }

    private var legend: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 4) {
                Text("\(monthDay(dates[0])) – \(monthDay(today))")
                Spacer(minLength: 0)
                Text("少")
                RoundedRectangle(cornerRadius: 2, style: .continuous)
                    .fill(LinearGradient(
                        colors: [colors.accent.opacity(0.22), colors.accent.opacity(0.74), colors.accent],
                        startPoint: .leading, endPoint: .trailing
                    ))
                    .frame(width: 54, height: 10)
                Text("多")
            }
            .font(.caption2)
            .foregroundStyle(colors.muted)
            if let baseline {
                Text("以近 \(weeks) 周有观看日的中位数 \(formatWatchDuration(baseline)) 为基线")
                    .font(.caption2)
                    .foregroundStyle(colors.muted)
                    .accessibilityIdentifier("watchStats.baseline")
            } else {
                Text("有观看的日期不足 3 天，暂按 10 / 30 / 60 分钟分档")
                    .font(.caption2)
                    .foregroundStyle(colors.muted)
                    .accessibilityIdentifier("watchStats.baseline")
            }
        }
    }

    private var dayPicker: some View {
        let index = selected
        let day = dates[index]
        let label = index == last ? "今天" : index == last - 1 ? "昨天" : weekday(day)
        let millis = snapshot.millis(on: day)
        return HStack {
            Button { if index > 0 { picked = dates[index - 1] } } label: {
                Image(systemName: "chevron.left").frame(width: 44, height: 44).contentShape(Rectangle())
            }
            .accessibilityLabel("前一天")
            .accessibilityIdentifier("watchStats.previous")
            .disabled(index == 0)
            Spacer(minLength: 0)
            VStack(spacing: 3) {
                Text("\(label) · \(monthDay(day))")
                    .font(.caption).foregroundStyle(colors.muted)
                    .accessibilityIdentifier("watchStats.date")
                Text(millis > 0 ? formatWatchDuration(millis) : "未观看")
                    .font(.headline).monospacedDigit()
                    .accessibilityIdentifier("watchStats.day")
            }
            Spacer(minLength: 0)
            Button { if index < last { picked = dates[index + 1] } } label: {
                Image(systemName: "chevron.right").frame(width: 44, height: 44).contentShape(Rectangle())
            }
            .accessibilityLabel("后一天")
            .accessibilityIdentifier("watchStats.next")
            .disabled(index == last)
        }
        .buttonStyle(.plain)
    }
}
