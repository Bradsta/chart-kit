import SwiftUI
import ChartKit

/// Everything ChartKit does, on synthetic data: three data sizes, indicator toggles,
/// drawing tools, a simulated live feed and a draw-time readout.
struct DemoView: View {
    @State private var model = ChartModel(calendar: SampleData.marketCalendar)
    @State private var timeframe = SampleTimeframe.daily
    @State private var isLive = false

    private var theme: ChartTheme { model.theme }

    var body: some View {
        VStack(spacing: 0) {
            toolbar { dataControls }
            toolbar { chartControls }
            separator
            ChartView(model: model)
            separator
            StatsBar(model: model)
        }
        .background(theme.background)
        .preferredColorScheme(.dark)
        .task(id: timeframe) { await load() }
        .task(id: isLive) { if isLive { await runLiveFeed() } }
    }

    // MARK: Controls

    @ViewBuilder private var dataControls: some View {
        ForEach(SampleTimeframe.allCases) { tf in
            Chip(tf.title, isOn: timeframe == tf, theme: theme) { timeframe = tf }
        }
        Chip("LIVE", isOn: isLive, theme: theme) { isLive.toggle() }
        Chip("RESET", theme: theme) {
            model.resetView()
            model.autoFitPrice()
        }
    }

    @ViewBuilder private var chartControls: some View {
        Chip("SMA", isOn: model.showSMA, theme: theme) { model.showSMA.toggle() }
        Chip("VOL", isOn: model.showVolume, theme: theme) { model.showVolume.toggle() }
        Chip("RSI", isOn: model.showRSI, theme: theme) { model.showRSI.toggle() }
        Chip("LOG", isOn: model.isLogScale, theme: theme) { model.isLogScale.toggle() }
        // Tap the chart to place a level; drag on it to place a trend line.
        Chip("LEVEL", isOn: model.tool == .horizontal, theme: theme) { toggle(.horizontal) }
        Chip("TREND", isOn: model.tool == .trendLine, theme: theme) { toggle(.trendLine) }
        if model.selectedDrawingID != nil {
            Chip("DELETE", theme: theme) { model.deleteSelectedDrawing() }
        }
    }

    private func toggle(_ tool: DrawingTool) {
        model.tool = model.tool == tool ? .none : tool
    }

    private func toolbar(@ViewBuilder _ content: () -> some View) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6, content: content).padding(.horizontal, 12)
        }
        .frame(height: 44)
    }

    private var separator: some View {
        Rectangle().fill(theme.separator).frame(height: 1)
    }

    // MARK: Data

    private func load() async {
        isLive = false
        let tf = timeframe
        // Indicators are computed when ChartData is created, so build large sets off the main thread.
        let data = await Task.detached(priority: .userInitiated) {
            ChartData(bars: SampleData.bars(count: tf.barCount, timeframe: tf, seed: 7),
                      calendar: SampleData.marketCalendar)
        }.value
        guard !Task.isCancelled else { return }
        model.deleteAllDrawings()
        model.setData(data)
    }

    /// Fake ticks every 200 ms, with a new bar every 25 ticks.
    private func runLiveFeed() async {
        var rng = SplitMix64(seed: UInt64(Date().timeIntervalSince1970))
        var ticks = 0
        while true {
            try? await Task.sleep(for: .milliseconds(200))
            guard !Task.isCancelled else { return }
            guard let last = model.data.bars.last else { continue }
            ticks += 1
            if ticks % 25 == 0 {
                let next = Bar(time: last.time.addingTimeInterval(timeframe.seconds),
                               open: last.close, high: last.close, low: last.close, close: last.close, volume: 0)
                model.applyLiveUpdate(next, isNewBar: true)
            } else {
                let move = last.close * (timeframe == .daily ? 0.002 : 0.0006) * rng.nextGaussian()
                var bar = last
                bar.close = max(0.01, last.close + move)
                bar.high = max(last.high, bar.close)
                bar.low = min(last.low, bar.close)
                bar.volume += abs(move) / last.close * 4_000_000 + 2_000
                model.applyLiveUpdate(bar, isNewBar: false)
            }
        }
    }
}

private extension SampleTimeframe {
    var barCount: Int {
        switch self {
        case .daily: 5_000
        case .fiveMinute: 20_000
        case .oneMinute: 100_000
        }
    }

    var title: String {
        switch self {
        case .daily: "1D · 5K"
        case .fiveMinute: "5M · 20K"
        case .oneMinute: "1M · 100K"
        }
    }
}

private struct Chip: View {
    let title: String
    let isOn: Bool
    let theme: ChartTheme
    let action: () -> Void

    init(_ title: String, isOn: Bool = false, theme: ChartTheme, action: @escaping () -> Void) {
        self.title = title
        self.isOn = isOn
        self.theme = theme
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 12, weight: .semibold, design: .monospaced))
                .foregroundStyle(isOn ? theme.text : theme.axisText)
                .padding(.horizontal, 10)
                .frame(height: 30)
                .background(isOn ? theme.accent.opacity(0.18) : .clear, in: RoundedRectangle(cornerRadius: 4))
                .overlay(RoundedRectangle(cornerRadius: 4).stroke(isOn ? theme.accent : theme.separator, lineWidth: 1))
                .frame(minHeight: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

/// Draw time and frame rate, refreshed twice a second.
private struct StatsBar: View {
    let model: ChartModel

    var body: some View {
        TimelineView(.periodic(from: .now, by: 0.5)) { _ in
            let stats = model.stats
            HStack(spacing: 14) {
                Text(String(format: "DRAW %.2f MS", stats.averageDrawMs))
                Text("\(stats.redrawsPerSecond) FPS")
                Text("\(stats.visibleBars) OF \(model.barCount) BARS")
                Spacer(minLength: 0)
                Text("SAMPLE DATA")
            }
            .font(.system(size: 10, design: .monospaced))
            .foregroundStyle(model.theme.axisText)
            .lineLimit(1)
            .padding(.horizontal, 12)
            .frame(height: 28)
        }
    }
}
