# ChartKit

An interactive candlestick chart for SwiftUI, drawn with `Canvas`. No dependencies.

<p align="center">
  <img src="docs/images/demo.gif" width="300" alt="Scrolling, zooming and drawing a trend line on a ChartKit candlestick chart" />
</p>

- **Scroll and zoom:** drag with momentum, pinch to zoom, double-tap to return to the newest bars. On a trackpad or mouse, scroll sideways to move and up or down to zoom.
- **Crosshair:** long-press or hover to read any bar's open, high, low, close and time.
- **Price axis:** drag to stretch it, double-tap to fit it again. Linear or log.
- **Indicators:** SMA 20/50, volume and RSI 14 on the chart. EMA, Bollinger Bands and MACD are available as functions.
- **Drawings:** price levels and trend lines you can select, move, delete and save as JSON.
- **Live updates:** change the newest bar or add another, and the chart follows along.
- **Large data sets:** only the visible bars are drawn, and neighbouring candles are merged when you zoom far out. The demo includes a 100,000-bar set.
- **Trading time:** nights, weekends and holidays take up no space.

Works on iOS and iPadOS 17+ and macOS 14+. Building it needs Swift 6 (Xcode 16 or later).

## Install

In Xcode, choose **File › Add Package Dependencies…** and enter:

```
https://github.com/Bradsta/chart-kit
```

Or in `Package.swift`:

```swift
dependencies: [
    .package(url: "https://github.com/Bradsta/chart-kit", from: "0.1.0")
],
targets: [
    .target(name: "MyApp", dependencies: [.product(name: "ChartKit", package: "chart-kit")])
]
```

## Use

```swift
import SwiftUI
import ChartKit

struct PriceChart: View {
    let bars: [Bar]   // oldest first
    @State private var model = ChartModel(calendar: .current)

    var body: some View {
        ChartView(model: model)
            .task(id: bars) {
                model.setData(ChartData(bars: bars, calendar: .current))
            }
    }
}
```

The calendar decides where days start and how times are labelled, so for stocks pass one set to the exchange's time zone. No data yet? `SampleData.bars(count: 500, timeframe: .daily)` makes some.

Indicators are computed when `ChartData` is created. For very large sets, create it off the main thread, as the demo does.

### Options

```swift
model.showSMA = true
model.showVolume = true
model.showRSI = false
model.isLogScale = true
```

### Live prices

```swift
model.applyLiveUpdate(bar, isNewBar: false)   // the newest bar changed
model.applyLiveUpdate(bar, isNewBar: true)    // a new bar started
```

To load older bars without moving the view, pass the full, longer series to `extendHistory(_:)`.

### Drawings

```swift
model.tool = .trendLine                       // the next drag draws a line
model.tool = .horizontal                      // the next tap places a level
model.addDrawing(.horizontal(price: 185))     // or add one in code
model.deleteSelectedDrawing()

let saved = try JSONEncoder().encode(model.drawings)
```

For lines the user can't move, such as a price target:

```swift
model.referenceLines = [ReferenceLine(price: 210, label: "TARGET", color: .orange)]
```

### Colours

```swift
var theme = ChartTheme.dense
theme.up = .blue
theme.down = .orange
let model = ChartModel(calendar: .current, theme: theme)
```

## Demo app

Open `Examples/ChartDemo/ChartDemo.xcodeproj` and run it on an iPhone or iPad simulator. It uses generated data, so there's nothing to set up.

<p align="center">
  <img src="docs/images/crosshair.png" width="260" alt="Crosshair showing one bar's prices" />
  <img src="docs/images/drawings.png" width="260" alt="A price level and a selected trend line" />
  <img src="docs/images/zoomed-out.png" width="260" alt="The 100,000-bar data set zoomed out" />
</p>

## How it's organised

- `Data`: bars, drawings and sample data.
- `Engine`: the maths, with no drawing code: viewport, price scale, axis ticks, indicators and candle merging. This is what the tests cover.
- `View`: `ChartView`, its gestures and the `Canvas` renderer.

Run the tests with `swift test`.

## Limitations

- The on-chart indicators have fixed periods (SMA 20/50, RSI 14).
- Trackpad and mouse-wheel scrolling on iPad needs iPadOS 18.
- The chart's contents aren't described to VoiceOver yet.

## About

ChartKit was built for a personal investment research app, with help from AI coding tools. It displays data and doesn't provide financial advice.

[MIT license](LICENSE)
