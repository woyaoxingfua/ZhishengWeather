//
//  WeatherProvider.swift
//  ZhishengWeatherWidget（Widget target）
//
//  经典 `TimelineProvider`（零 AppIntents / LNAction 跨进程依赖）：
//  彻底避开 `INAppIntent` XPC 4097 → CHSErrorDomain 1101 死局，
//  保证 `getTimeline` 在模拟器与侧载真机上 100% 被系统调用并拉回真实天气。
//
//  城市解析优先级：
//    1. 共享容器可用且有选中城市 → 主 App 选中的城市；
//    2. 允许联网且小组件定位成功 → 当前位置城市；
//    3. 回退内置默认城市（北京），真正联网拉取实时天气（绝不卡在 23° 多云假样本）。
//

import WidgetKit
import Foundation

/// 小组件时间线提供者（`StaticConfiguration` 专用）。
struct WeatherProvider: TimelineProvider {

    private let store: AppGroupStore
    private let weather: WeatherProviding
    private let location: WidgetLocationProviding

    init(store: AppGroupStore = AppGroupStore(),
         weather: WeatherProviding = WidgetWeatherService.makeDefault(),
         location: WidgetLocationProviding = WidgetLocationService()) {
        self.store = store
        self.weather = weather
        self.location = location
    }

    /// 占位条目（画廊首帧）。
    func placeholder(in context: Context) -> WeatherEntry {
        WidgetTrace.placeholder(family: Self.familyToken(context.family),
                                isPreview: context.isPreview)
        return WeatherEntry(date: Date(),
                            resolution: .placeholder,
                            backgroundStyle: .glass)
    }

    /// 快速快照（只走本地，不联网）。
    func getSnapshot(in context: Context, completion: @escaping (WeatherEntry) -> Void) {
        let now = Date()
        let seq = WidgetTrace.enter(call: "snapshot",
                                    family: Self.familyToken(context.family),
                                    isPreview: context.isPreview,
                                    mode: .followApp)
        Task {
            let resolution = await WidgetTrace.withSeq(seq) {
                await makeResolution(now: now, allowNetwork: false, seq: seq)
            }
            WidgetTrace.exit(seq: seq, call: "snapshot", resolution: resolution)
            let finalResolution = (context.isPreview && !resolution.hasPayload)
                ? WidgetEntryResolution.placeholder
                : resolution
            completion(WeatherEntry(date: now,
                                    resolution: finalResolution,
                                    backgroundStyle: .glass))
        }
    }

    /// 生成时间线（必拉真实数据，45 分钟刷新一次）。
    func getTimeline(in context: Context, completion: @escaping (Timeline<WeatherEntry>) -> Void) {
        let now = Date()
        let seq = WidgetTrace.enter(call: "timeline",
                                    family: Self.familyToken(context.family),
                                    isPreview: context.isPreview,
                                    mode: .followApp)
        Task {
            let resolution = await WidgetTrace.withSeq(seq) {
                await makeResolution(now: now, allowNetwork: true, seq: seq)
            }
            WidgetTrace.exit(seq: seq, call: "timeline", resolution: resolution)

            let refreshDate = now.addingTimeInterval(45 * 60)
            let entries: [WeatherEntry]
            if WidgetRuntime.isIOS17OrLater {
                entries = [WeatherEntry(date: now,
                                        resolution: resolution,
                                        backgroundStyle: .glass)]
            } else {
                entries = [
                    WeatherEntry(date: now,
                                 resolution: resolution,
                                 backgroundStyle: .glass),
                    WeatherEntry(date: now.addingTimeInterval(30 * 60),
                                 resolution: resolution,
                                 backgroundStyle: .glass)
                ]
            }
            completion(Timeline(entries: entries, policy: .after(refreshDate)))
        }
    }

    // MARK: - 城市与数据解析

    private func makeResolution(now: Date,
                                allowNetwork: Bool,
                                seq: Int) async -> WidgetEntryResolution {
        let rawCities = WidgetCityCatalog.rawCities(from: store.loadCities())
        let container = WidgetContainerSnapshot(
            cities: rawCities,
            selectedID: store.selectedCityID,
            containerAvailable: AppGroupStore.isSharedContainerAvailable
        )

        let locationProvider = location
        let locationSource: () async -> WidgetLocationOutcome = allowNetwork
            ? { await locationProvider.currentLocationFix(budget: WidgetLocationResolver.fixBudget) }
            : { .unavailable }

        // ① 共享容器有选中城市 → 直接用主 App 当前城市
        var cityOutcome = await WidgetCityResolver.resolveOutcome(
            selection: WidgetCitySelection(id: WidgetCityResolver.followAppID,
                                           name: "跟随 App",
                                           subtitle: nil),
            container: container,
            builtIn: WidgetBuiltInCities.cities,
            location: { .unavailable }
        )

        // ② 共享容器不可用 / 无城市 → 尝试小组件定位（仅 timeline 路径）
        if cityOutcome.city == nil, allowNetwork {
            let locOutcome = await WidgetCityResolver.resolveOutcome(
                selection: WidgetCitySelection(id: WidgetCityResolver.currentLocationID,
                                               name: "当前位置",
                                               subtitle: nil),
                container: container,
                builtIn: WidgetBuiltInCities.cities,
                location: locationSource
            )
            if locOutcome.city != nil {
                cityOutcome = locOutcome
            }
        }

        // ③ 仍无城市（无 App Group 且无定位权限）→ 自动回退内置北京并真正联网取数
        if cityOutcome.city == nil {
            let fallbackCity = City(name: City.beijingDefault.name,
                                    latitude: City.beijingDefault.latitude,
                                    longitude: City.beijingDefault.longitude,
                                    isCurrentLocation: false,
                                    timeZoneIdentifier: "Asia/Shanghai")
            cityOutcome = .resolved(fallbackCity)
        }

        WidgetTrace.city(seq: seq,
                         outcome: cityOutcome,
                         cityID: cityOutcome.city?.id)

        return await WidgetDataResolver.resolve(cityOutcome: cityOutcome,
                                                containerAvailable: container.containerAvailable,
                                                loadResult: store.loadResult(),
                                                now: now,
                                                allowNetwork: allowNetwork,
                                                weather: weather,
                                                seq: seq)
    }

    private static func familyToken(_ family: WidgetFamily) -> String {
        switch family {
        case .systemSmall: return "small"
        case .systemMedium: return "medium"
        case .systemLarge: return "large"
        case .systemExtraLarge: return "xlarge"
        case .accessoryCircular: return "accCircular"
        case .accessoryRectangular: return "accRect"
        case .accessoryInline: return "accInline"
        @unknown default: return "unknown"
        }
    }
}
