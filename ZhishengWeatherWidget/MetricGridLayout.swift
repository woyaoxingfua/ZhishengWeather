//
//  MetricGridLayout.swift
//  ZhishengWeatherWidget（Widget target）
//
//  小组件专用紧凑指标网格：不再复用主屏大号 `MetricCell`（那会把 Medium/Large 顶爆裁切）。
//

import SwiftUI

/// 网格里的一格。
struct WidgetMetric: Identifiable, Equatable {

    var id: String { caption }
    let icon: String
    let value: String
    let caption: String

    init(icon: String, value: String, caption: String) {
        self.icon = icon
        self.value = value
        self.caption = caption
    }
}

/// 小组件专用紧凑指标格（单格高度约 36–40pt，标签与数值绝不换行挤爆）。
struct WidgetMetricTile: View {

    let metric: WidgetMetric
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 4) {
                Image(systemName: metric.icon)
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(Theme.accent)
                Text(metric.caption)
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(Theme.secondaryText)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }

            Text(metric.value)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(Theme.primaryText)
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.75)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(colorScheme == .dark
                      ? Color.white.opacity(0.09)
                      : Color.white.opacity(0.55))
        )
    }
}

/// 指标网格视图（使用紧凑 `WidgetMetricTile`）。
struct MetricGridLayout: View {

    let metrics: [WidgetMetric]
    var columns: Int = 2
    var spacing: CGFloat = 6

    var body: some View {
        LazyVGrid(columns: gridColumns, spacing: spacing) {
            ForEach(metrics) { metric in
                WidgetMetricTile(metric: metric)
            }
        }
    }

    private var gridColumns: [GridItem] {
        Array(repeating: GridItem(.flexible(), spacing: spacing),
              count: max(1, columns))
    }
}

// MARK: - 快照 → 指标摊平

extension WeatherSnapshot {

    static func widgetMetrics(from optional: WeatherSnapshot?) -> [WidgetMetric] {
        guard let snapshot = optional else { return [] }
        return [
            WidgetMetric(icon: "thermometer.medium",
                         value: snapshot.apparentTemperatureText,
                         caption: "体感"),
            WidgetMetric(icon: "arrow.up",
                         value: snapshot.dailyHighText,
                         caption: "最高"),
            WidgetMetric(icon: "arrow.down",
                         value: snapshot.dailyLowText,
                         caption: "最低"),
            WidgetMetric(icon: "humidity.fill",
                         value: snapshot.humidityText,
                         caption: "湿度"),
            WidgetMetric(icon: "wind",
                         value: snapshot.windSpeedText,
                         caption: "风速"),
            WidgetMetric(icon: "location.north.fill",
                         value: snapshot.windDirectionText,
                         caption: "风向")
        ]
    }
}

// MARK: - 展示格式化（Widget target 内的小工具）

extension WeatherSnapshot {

    var apparentTemperatureText: String {
        Self.degreeText(apparentTemperature)
    }

    var dailyHighText: String {
        Self.degreeText(dailyHigh)
    }

    var dailyLowText: String {
        Self.degreeText(dailyLow)
    }

    var currentTemperatureText: String {
        guard let celsius = temperature, celsius.isFinite else { return "--°" }
        return "\(Int(UnitPreference.displayTemperature(celsius: celsius).rounded()))°"
    }

    var humidityText: String {
        guard let percent = humidity else { return "--" }
        return "\(percent)%"
    }

    var windSpeedText: String {
        guard let speed = windSpeed, speed.isFinite else { return "--" }
        return String(format: "%.1f m/s", speed)
    }

    var windDirectionText: String {
        guard let degrees = windDirection, degrees.isFinite else { return "--" }
        return Self.compassText(from: degrees)
    }

    private static func degreeText(_ value: Double) -> String {
        "\(Int(value.rounded()))°"
    }

    private static func compassText(from degrees: Double) -> String {
        let directions = ["北", "东北", "东", "东南", "南", "西南", "西", "西北"]
        let normalized = degrees.truncatingRemainder(dividingBy: 360)
        let positive = normalized < 0 ? normalized + 360 : normalized
        let index = Int((positive / 45).rounded()) % directions.count
        return directions[index]
    }
}

extension Optional where Wrapped == WeatherSnapshot {

    var widgetWindLine: String? {
        guard let snapshot = self,
              snapshot.windSpeed?.isFinite == true,
              snapshot.windDirection?.isFinite == true else { return nil }
        return "\(snapshot.windSpeedText) \(snapshot.windDirectionText)"
    }
}
