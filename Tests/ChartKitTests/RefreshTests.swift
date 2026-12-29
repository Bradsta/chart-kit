import Foundation
import Testing
@testable import ChartKit

@MainActor
@Suite struct RefreshTests {
    private let calendar = SampleData.marketCalendar
    private let all = SampleData.bars(count: 600, timeframe: .daily)

    private func model(_ bars: ArraySlice<Bar>) -> ChartModel {
        let m = ChartModel(calendar: calendar)
        m.updateLayout(ChartLayout(size: CGSize(width: 800, height: 500)))
        m.setData(ChartData(bars: Array(bars), calendar: calendar))
        return m
    }

    @Test func staysWithTheNewestBars() {
        let m = model(all[200..<500])
        let offset = m.viewport.rightEdgeIndex - 300
        m.refreshData(ChartData(bars: all, calendar: calendar))
        #expect(abs(m.viewport.rightEdgeIndex - 600 - offset) < 0.001)
    }

    @Test func staysAtTheSameTimeWhenScrolledBack() {
        let m = model(all[200..<500])
        m.pan(byPoints: 900)
        let before = m.chartPoint(atX: 400, y: 100).time
        m.refreshData(ChartData(bars: all, calendar: calendar))
        #expect(m.chartPoint(atX: 400, y: 100).time == before)
    }
}
