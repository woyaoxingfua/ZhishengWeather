//
//  MediumWeatherView.swift
//  ZhishengWeatherWidget（Widget target）
//
//  Medium（约 338×155）——紧凑均衡排版，左右协调、指标标签绝不截断。
//

import SwiftUI
import WidgetKit

struct MediumWeatherView: View {

    let entry: WeatherEntry
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            header
            HStack(alignment: .center, spacing: 10) {
                currentColumn
                    .frame(width: 118, alignment: .leading)

                Rectangle()
                    .fill(Theme.divider)
                    .frame(width: 0.5, height: 82)

                metricsColumn
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(maxHeight: .infinity, alignment: .center)
        }
        .padding(.horizontal, 4)
        .padding(.vertical, 2)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .widgetBackground {
            entry.backgroundStyle.backgroundView(weatherCode: weatherCode,
                                                 isDay: isDay,
                                                 colorScheme: colorScheme)
        }
        .unredacted()
    }

    // MARK: - 头部

    private var header: some View {
        HStack(alignment: .center, spacing: 6) {
            Text(cityName)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(Theme.primaryText)
                .lineLimit(1)

            if isFallbackLocation {
                Text("默认")
                    .font(.system(size: 9, weight: .medium))
                    .foregroundStyle(Theme.secondaryText)
                    .padding(.horizontal, 5)
                    .padding(.vertical, 1)
                    .background(Theme.primaryText.opacity(0.08), in: Capsule())
                    .lineLimit(1)
            }

            Spacer(minLength: 6)

            Text(updateText)
                .font(.system(size: 10))
                .foregroundStyle(Theme.secondaryText)
                .lineLimit(1)

            if WidgetRuntime.isIOS17OrLater {
                refreshButton
            }
        }
    }

    private var refreshButton: some View {
        Button(intent: WidgetRefreshIntent()) {
            Image(systemName: "arrow.clockwise")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(Theme.accent)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("刷新天气")
    }

    // MARK: - 左栏：当前天气

    private var currentColumn: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .center, spacing: 6) {
                WeatherSymbol(code: weatherCode, isDay: isDay, size: 28)

                Text(temperatureText)
                    .font(.system(size: 34, weight: .light))
                    .monospacedDigit()
                    .foregroundStyle(Theme.primaryText)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
            }

            Text(conditionText)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(Theme.primaryText)
                .lineLimit(1)

            Text(apparentText)
                .font(.system(size: 10))
                .foregroundStyle(Theme.secondaryText)
                .lineLimit(1)
        }
    }

    // MARK: - 右栏：紧凑 2×2 指标网格

    @ViewBuilder
    private var metricsColumn: some View {
        let metrics = WeatherSnapshot.widgetMetrics(from: snapshot)
        if metrics.isEmpty {
            VStack(alignment: .leading, spacing: 4) {
                Text(WidgetCopy.conditionText(resolution: entry.resolution))
                    .font(.system(size: 11))
                    .foregroundStyle(Theme.secondaryText)
                if let hint = WidgetCopy.hintText(resolution: entry.resolution) {
                    Text(hint)
                        .font(.system(size: 9))
                        .foregroundStyle(Theme.secondaryText)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                }
            }
            .frame(maxHeight: .infinity, alignment: .center)
        } else {
            MetricGridLayout(metrics: Array(metrics.prefix(4)),
                             columns: 2,
                             spacing: 6)
        }
    }

    // MARK: - 取值

    private var snapshot: WeatherSnapshot? { entry.payload?.snapshot }

    private var cityName: String {
        entry.displayCityName ?? "—"
    }

    private var isFallbackLocation: Bool {
        snapshot?.location.isFallback == true
    }

    private var temperatureText: String {
        guard let snapshot else { return "--°" }
        return snapshot.currentTemperatureText
    }

    private var conditionText: String {
        WidgetCopy.conditionText(resolution: entry.resolution)
    }

    private var apparentText: String {
        guard let snapshot else { return "体感 --°" }
        return "体感 \(snapshot.apparentTemperatureText)"
    }

    private var updateText: String {
        WidgetCopy.updateText(resolution: entry.resolution, timeText: formattedUpdatedAt)
    }

    private var formattedUpdatedAt: String? {
        guard let payload = entry.payload else { return nil }
        return WidgetTimeFormatter.hourMinute(payload.updatedAt, in: timeZone)
    }

    private var timeZone: TimeZone { WidgetTimeFormatter.timeZone(for: entry.payload) }

    private var weatherCode: Int {
        snapshot?.weatherCode ?? -1
    }

    private var isDay: Bool {
        snapshot?.isDay ?? true
    }
}
