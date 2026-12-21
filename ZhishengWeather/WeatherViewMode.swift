//
//  WeatherViewMode.swift
//  ZhishengWeather（主 App target）
//
//  「多种看天气的选择」：把原本一股脑堆叠在首屏的 15+ 张卡片拆解为
//  4 个定位清晰、一键切换的看天气视角：
//    · 实况（日常最直观：大温度 + 逐小时 + 未来预报 + 核心指标 + 日照生活）
//    · 多源（横向对比：区域双源预报 + 实况交叉对照 + 集合预报概率）
//    · 雷达（空间视图：降水雷达地图 + 卫星云图 + 台风路径）
//    · 观测（专业深度：空气污染物 + 降水/风力图 + 潮汐/河道/地震 + 历史气候）
//

import Foundation
import SwiftUI

/// 主屏看天气视角枚举。
enum WeatherViewMode: String, CaseIterable, Identifiable, Sendable {
    case overview
    case multiSource
    case radar
    case pro

    var id: String { rawValue }

    /// 顶部胶囊切换条短标题（2 字，保证 iPhone SE 宽度也不挤爆）。
    var title: String {
        switch self {
        case .overview: return "实况"
        case .multiSource: return "多源"
        case .radar: return "雷达"
        case .pro: return "观测"
        }
    }

    /// 对应 SF Symbol。
    var symbolName: String {
        switch self {
        case .overview: return "sun.max.fill"
        case .multiSource: return "square.stack.3d.up.fill"
        case .radar: return "map.fill"
        case .pro: return "waveform.path.ecg"
        }
    }

    /// 视角副标题（供切换后的轻提示或无障碍标签使用）。
    var subtitle: String {
        switch self {
        case .overview: return "日常预报与生活概览"
        case .multiSource: return "多数据源对比与集合预报"
        case .radar: return "降水雷达、云图与台风"
        case .pro: return "空气、图表、水文与历史"
        }
    }

    /// App 本地持久化键（非共享容器）。
    static let storageKey = "zs.weather.viewMode"

    /// 读取上次选中的视角（默认 `.overview`）。
    static func load(from defaults: UserDefaults = .standard) -> WeatherViewMode {
        guard let raw = defaults.string(forKey: storageKey),
              let mode = WeatherViewMode(rawValue: raw) else {
            return .overview
        }
        return mode
    }

    /// 保存当前视角。
    func save(to defaults: UserDefaults = .standard) {
        defaults.set(rawValue, forKey: Self.storageKey)
    }
}

/// 主屏顶部 4 视角胶囊切换条。
@MainActor
struct WeatherModeBar: View {

    @Binding var selection: WeatherViewMode
    @Environment(\.colorScheme) private var colorScheme
    @Namespace private var pillNamespace

    var body: some View {
        HStack(spacing: 4) {
            ForEach(WeatherViewMode.allCases) { mode in
                let isSelected = (selection == mode)
                Button {
                    withAnimation(.spring(response: 0.30, dampingFraction: 0.82)) {
                        selection = mode
                    }
                    mode.save()
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: mode.symbolName)
                            .font(.system(size: 11, weight: .semibold))
                        Text(mode.title)
                            .font(.system(size: 13, weight: isSelected ? .semibold : .medium))
                            .lineLimit(1)
                    }
                    .foregroundStyle(isSelected ? selectedForeground : unselectedForeground)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 8)
                    .background {
                        if isSelected {
                            Capsule(style: .continuous)
                                .fill(selectedBackground)
                                .shadow(color: Color.black.opacity(colorScheme == .dark ? 0.28 : 0.08),
                                        radius: 4, y: 1)
                                .matchedGeometryEffect(id: "weatherModePill", in: pillNamespace)
                        }
                    }
                }
                .buttonStyle(.plain)
                .accessibilityLabel("\(mode.title)，\(mode.subtitle)")
                .accessibilityAddTraits(isSelected ? .isSelected : [])
            }
        }
        .padding(4)
        .background(
            Capsule(style: .continuous)
                .fill(colorScheme == .dark
                      ? Color.white.opacity(0.08)
                      : Color.white.opacity(0.55))
        )
        .overlay(
            Capsule(style: .continuous)
                .stroke(colorScheme == .dark
                        ? Color.white.opacity(0.10)
                        : Color.white.opacity(0.75),
                        lineWidth: 0.8)
        )
    }

    private var selectedBackground: Color {
        colorScheme == .dark
            ? Color.white.opacity(0.20)
            : Color.white
    }

    private var selectedForeground: Color {
        colorScheme == .dark
            ? Color.white
            : Color(red: 0.08, green: 0.14, blue: 0.22)
    }

    private var unselectedForeground: Color {
        colorScheme == .dark
            ? Color.white.opacity(0.68)
            : Color(red: 0.22, green: 0.30, blue: 0.38)
    }
}
