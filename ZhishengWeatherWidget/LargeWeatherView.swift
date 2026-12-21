//
//  LargeWeatherView.swift
//  ZhishengWeatherWidget（Widget target）
//
//  Large（约 338×354）——紧凑均衡排版，绝不裁切、绝不顶爆。
//

import SwiftUI
import WidgetKit

struct LargeWeatherView: View {

    let entry: WeatherEntry
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            header
            heroSection
            if entry.resolution.hasPayload {
                divider
                dailySection
                divider
                hourlyTrendSection
                divider
                metricsSection
            }
            Spacer(minLength: 0)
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

    // MARK: - ① 头部

    private var header: some View {
        HStack(alignment: .center, spacing: 6) {
            Text(cityName)
                .font(.system(size: 14, weight: .semibold))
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

    // MARK: - ② 紧凑 Hero（横排，高度仅 ~54pt，绝不挤爆）

    private var heroSection: some View {
        HStack(alignment: .center, spacing: 12) {
            WeatherSymbol(code: weatherCode, isDay: isDay, size: 40)

            Text(temperatureText)
                .font(.system(size: 46, weight: .light))
                .monospacedDigit()
                .foregroundStyle(Theme.primaryText)
                .lineLimit(1)
                .minimumScaleFactor(0.6)

            VStack(alignment: .leading, spacing: 2) {
                Text(conditionText)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(Theme.primaryText)
                    .lineLimit(1)

                Text("\(highLowText) · \(apparentText)")
                    .font(.system(size: 11))
                    .foregroundStyle(Theme.secondaryText)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)

                if let hintText {
                    Text(hintText)
                        .font(.system(size: 10))
                        .foregroundStyle(Theme.secondaryText)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                }
            }

            Spacer(minLength: 0)
        }
    }

    // MARK: - ③ 逐日 3 列

    private var dailySection: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("未来三天")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(Theme.secondaryText)

            if dailyPoints.isEmpty {
                Text("暂无逐日数据")
                    .font(.system(size: 11))
                    .foregroundStyle(Theme.secondaryText)
                    .frame(maxWidth: .infinity, alignment: .leading)
            } else {
                HStack(alignment: .top, spacing: 0) {
                    ForEach(dailyPoints) { day in
                        dailyColumn(day)
                            .frame(maxWidth: .infinity)
                    }
                }
            }
        }
    }

    // MARK: - 逐时趋势条（4 小时）

    private var hourlyPoints: [HourlyPoint] {
        Array(entry.payload?.snapshot.hourly.prefix(4) ?? [])
    }

    private var hourlyTrendSection: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text("未来四小时")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(Theme.secondaryText)

            if hourlyPoints.isEmpty {
                Text("暂无逐时数据")
                    .font(.system(size: 11))
                    .foregroundStyle(Theme.secondaryText)
            } else {
                HStack(alignment: .top, spacing: 0) {
                    ForEach(hourlyPoints) { point in
                        hourlyColumn(point)
                            .frame(maxWidth: .infinity)
                    }
                }
            }
        }
    }

    private func hourlyColumn(_ point: HourlyPoint) -> some View {
        VStack(spacing: 3) {
            Text(WidgetTimeFormatter.hourLabel(point.time, in: timeZone))
                .font(.system(size: 10))
                .foregroundStyle(Theme.secondaryText)
            Text("\(Int(point.temperature.rounded()))°")
                .font(.system(size: 13, weight: .semibold))
                .monospacedDigit()
                .foregroundStyle(Theme.primaryText)
        }
    }

    private func dailyColumn(_ day: DailyForecast) -> some View {
        VStack(spacing: 4) {
            Text(dayLabel(for: day))
                .font(.system(size: 10))
                .foregroundStyle(Theme.secondaryText)
                .lineLimit(1)

            WeatherSymbol(code: day.weatherCode, isDay: true, size: 18)

            Text(temperatureRangeText(for: day))
                .font(.system(size: 11, weight: .semibold))
                .monospacedDigit()
                .foregroundStyle(Theme.primaryText)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
    }

    // MARK: - ④ 2×2 紧凑指标网格（确保 338×354 画布内严丝合缝）

    @ViewBuilder
    private var metricsSection: some View {
        let metrics = WeatherSnapshot.widgetMetrics(from: snapshot)
        if metrics.isEmpty {
            Text("暂无指标数据")
                .font(.system(size: 11))
                .foregroundStyle(Theme.secondaryText)
        } else {
            MetricGridLayout(metrics: Array(metrics.prefix(4)), columns: 2, spacing: 6)
        }
    }

    // MARK: - 通用小件

    private var divider: some View {
        Rectangle()
            .fill(Theme.divider)
            .frame(height: 0.5)
    }

    // MARK: - 取值

    private var snapshot: WeatherSnapshot? { entry.payload?.snapshot }

    private var dailyPoints: [DailyForecast] {
        Array((entry.payload?.snapshot.daily ?? []).prefix(3))
    }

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

    private var hintText: String? {
        WidgetCopy.hintText(resolution: entry.resolution)
    }

    private var highLowText: String {
        guard let snapshot else { return "↑--° ↓--°" }
        return "↑\(snapshot.dailyHighText) ↓\(snapshot.dailyLowText)"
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

    private func dayLabel(for day: DailyForecast) -> String {
        Calendar.current.isDateInToday(day.date) ? "今天"
            : WidgetTimeFormatter.weekdayShort(day.date, in: timeZone)
    }

    private func temperatureRangeText(for day: DailyForecast) -> String {
        "↑\(Int(UnitPreference.displayTemperature(celsius: day.tempMax).rounded()))° ↓\(Int(UnitPreference.displayTemperature(celsius: day.tempMin).rounded()))°"
    }
}
