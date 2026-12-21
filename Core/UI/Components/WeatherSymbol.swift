//
//  WeatherSymbol.swift
//  Core / UI / Components  [App + Widget 共用]
//
//  现代立体感天气图标组件：依据 WMO 天气码 + 昼夜自动采用自然渐变色与柔和光影，
//  特别解决浅色白卡上「云朵惨白隐身」的问题（多云/阴天改为冷灰蓝立体层次），
//  并彻底告别老旧单色扁平符号。
//
//  Core 纪律：仅 import SwiftUI（禁 UIKit / try! / fatalError）。
//

import SwiftUI

/// 天气图标视图（立体双层渐变 + 微光阴影）。
struct WeatherSymbol: View {

    /// WMO 天气码。
    let code: Int
    /// 是否白天（决定用日间还是夜间符号）。
    let isDay: Bool
    /// 字号（pt）。
    var size: CGFloat = 24
    /// 颜色覆盖。默认 `nil` = 按天气现象与昼夜使用自然渐变语义色。
    var color: Color? = nil

    var body: some View {
        let base = Image(systemName: symbolName)
            .font(.system(size: size, weight: .medium))
            .accessibilityLabel(WMOCodeMapper.description(for: code))

        if let color {
            base
                .symbolRenderingMode(.hierarchical)
                .foregroundStyle(color)
        } else {
            let layers = Self.layerStyles(for: code, isDay: isDay)
            base
                .symbolRenderingMode(.palette)
                .foregroundStyle(layers.primary, layers.secondary, layers.tertiary)
                .shadow(color: layers.glowColor.opacity(layers.glowOpacity),
                        radius: max(2, size * 0.14),
                        x: 0,
                        y: max(1, size * 0.05))
        }
    }

    /// 未知码（含空态传入的 -1）由 WMOCodeMapper 兜底为问号符号。
    private var symbolName: String {
        WMOCodeMapper.symbolName(for: code, isDay: isDay)
    }

    /// 三层调色板 + 微光参数。
    private struct IconLayerStyles {
        let primary: AnyShapeStyle
        let secondary: AnyShapeStyle
        let tertiary: AnyShapeStyle
        let glowColor: Color
        let glowOpacity: Double
    }

    /// 按 WMO 天气码与昼夜返回高对比、立体清晰的渐变调色板。
    private static func layerStyles(for code: Int, isDay: Bool) -> IconLayerStyles {
        let cloudLight = Color(red: 0.62, green: 0.71, blue: 0.82)
        let cloudDeep = Color(red: 0.44, green: 0.54, blue: 0.66)
        let cloudGradient = AnyShapeStyle(
            LinearGradient(colors: [cloudLight, cloudDeep], startPoint: .top, endPoint: .bottom)
        )
        let sunGradient = AnyShapeStyle(
            LinearGradient(
                colors: [Color(red: 1.0, green: 0.82, blue: 0.22),
                         Color(red: 1.0, green: 0.56, blue: 0.06)],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        )
        let moonGradient = AnyShapeStyle(
            LinearGradient(
                colors: [Color(red: 0.68, green: 0.79, blue: 1.0),
                         Color(red: 0.42, green: 0.58, blue: 0.94)],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        )
        let rainGradient = AnyShapeStyle(
            LinearGradient(
                colors: [Color(red: 0.16, green: 0.58, blue: 0.98),
                         Color(red: 0.09, green: 0.42, blue: 0.88)],
                startPoint: .top,
                endPoint: .bottom
            )
        )
        let snowGradient = AnyShapeStyle(
            LinearGradient(
                colors: [Color(red: 0.42, green: 0.74, blue: 0.98),
                         Color(red: 0.66, green: 0.85, blue: 1.0)],
                startPoint: .top,
                endPoint: .bottom
            )
        )
        let lightningGradient = AnyShapeStyle(
            LinearGradient(
                colors: [Color(red: 1.0, green: 0.78, blue: 0.18),
                         Color(red: 1.0, green: 0.52, blue: 0.06)],
                startPoint: .top,
                endPoint: .bottom
            )
        )

        switch code {
        case 0, 1:
            if isDay {
                return IconLayerStyles(primary: sunGradient,
                                       secondary: sunGradient,
                                       tertiary: sunGradient,
                                       glowColor: Color(red: 1.0, green: 0.68, blue: 0.10),
                                       glowOpacity: 0.35)
            } else {
                return IconLayerStyles(primary: moonGradient,
                                       secondary: moonGradient,
                                       tertiary: moonGradient,
                                       glowColor: Color(red: 0.45, green: 0.62, blue: 0.98),
                                       glowOpacity: 0.30)
            }
        case 2:
            // cloud.sun.fill / cloud.moon.fill：第 1 层是云，第 2 层是太阳/月亮
            return IconLayerStyles(primary: cloudGradient,
                                   secondary: isDay ? sunGradient : moonGradient,
                                   tertiary: cloudGradient,
                                   glowColor: isDay ? Color(red: 1.0, green: 0.70, blue: 0.20)
                                                    : Color(red: 0.48, green: 0.64, blue: 0.96),
                                   glowOpacity: 0.22)
        case 3:
            // 阴天：立体冷灰蓝云朵，在白卡与深卡上都清晰可读
            return IconLayerStyles(primary: cloudGradient,
                                   secondary: AnyShapeStyle(Color(red: 0.50, green: 0.60, blue: 0.72)),
                                   tertiary: cloudGradient,
                                   glowColor: Color(red: 0.36, green: 0.46, blue: 0.60),
                                   glowOpacity: 0.18)
        case 45, 48:
            let fog = AnyShapeStyle(Color(red: 0.54, green: 0.62, blue: 0.72))
            return IconLayerStyles(primary: cloudGradient,
                                   secondary: fog,
                                   tertiary: fog,
                                   glowColor: Color(red: 0.48, green: 0.56, blue: 0.66),
                                   glowOpacity: 0.16)
        case 51...67, 80...82:
            return IconLayerStyles(primary: cloudGradient,
                                   secondary: rainGradient,
                                   tertiary: rainGradient,
                                   glowColor: Color(red: 0.18, green: 0.58, blue: 0.98),
                                   glowOpacity: 0.24)
        case 71...77, 85...86:
            return IconLayerStyles(primary: cloudGradient,
                                   secondary: snowGradient,
                                   tertiary: snowGradient,
                                   glowColor: Color(red: 0.42, green: 0.74, blue: 0.98),
                                   glowOpacity: 0.26)
        case 95...99:
            return IconLayerStyles(primary: cloudGradient,
                                   secondary: lightningGradient,
                                   tertiary: rainGradient,
                                   glowColor: Color(red: 1.0, green: 0.68, blue: 0.12),
                                   glowOpacity: 0.28)
        default:
            let neutral = AnyShapeStyle(Theme.secondaryText)
            return IconLayerStyles(primary: neutral,
                                   secondary: neutral,
                                   tertiary: neutral,
                                   glowColor: .clear,
                                   glowOpacity: 0)
        }
    }

    /// 供外部或单测复用的单色语义色。
    static func semanticColor(for code: Int, isDay: Bool) -> Color {
        switch code {
        case 0, 1:
            return isDay
                ? Color(red: 1.0, green: 0.68, blue: 0.12)
                : Color(red: 0.54, green: 0.68, blue: 0.96)
        case 2:
            return isDay
                ? Color(red: 0.96, green: 0.72, blue: 0.20)
                : Color(red: 0.58, green: 0.70, blue: 0.94)
        case 3, 45, 48:
            return Color(red: 0.52, green: 0.61, blue: 0.72)
        case 51...67, 80...82:
            return Color(red: 0.16, green: 0.56, blue: 0.96)
        case 71...77, 85...86:
            return Color(red: 0.45, green: 0.76, blue: 0.99)
        case 95...99:
            return Color(red: 1.0, green: 0.68, blue: 0.14)
        default:
            return Theme.secondaryText
        }
    }
}
