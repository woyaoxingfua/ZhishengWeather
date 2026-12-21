//
//  WeatherAtmosphereBackground.swift
//  ZhishengWeather（主 App target）
//
//  动态天空氛围背景 + 统一的玻璃感卡片容器样式。
//  根据当前天气（WMO code）、昼夜与浅/深色外观，生成柔和自然的天空渐变
//  与顶部光晕，替代死板的纯色灰绿背景；同时保证浅色模式下深色文字清晰、
//  深色模式下浅色文字清晰。
//

import SwiftUI

/// 按天气与昼夜变化的动态天空氛围背景。
@MainActor
struct WeatherAtmosphereBackground: View {

    /// WMO 天气码（缺省 / 加载中传 -1）。
    let weatherCode: Int
    /// 是否白天。
    let isDay: Bool
    /// 生效的颜色外观（由系统深浅与用户外观档位共同决定）。
    let colorScheme: ColorScheme

    var body: some View {
        let palette = Self.gradientPalette(code: weatherCode,
                                           isDay: isDay,
                                           isDark: colorScheme == .dark)
        ZStack {
            LinearGradient(colors: palette.baseColors,
                           startPoint: .topLeading,
                           endPoint: .bottomTrailing)

            // 顶部柔和光晕，模拟太阳 / 月光 / 云层漫射天光
            RadialGradient(colors: [palette.glowColor.opacity(palette.glowOpacity),
                                    palette.glowColor.opacity(0.0)],
                           center: isDay ? .topTrailing : .top,
                           startRadius: 20,
                           endRadius: 360)

            // 底部轻微压暗收束，让滚动区域卡片边缘更有层次
            LinearGradient(colors: [Color.clear,
                                    palette.bottomShade.opacity(palette.bottomShadeOpacity)],
                           startPoint: .center,
                           endPoint: .bottom)
        }
        .ignoresSafeArea()
    }

    /// 氛围配色参数组。
    private struct AtmospherePalette {
        let baseColors: [Color]
        let glowColor: Color
        let glowOpacity: Double
        let bottomShade: Color
        let bottomShadeOpacity: Double
    }

    /// WMO 天气码 × 昼夜 × 深浅外观 → 天空渐变色。
    private static func gradientPalette(code: Int,
                                        isDay: Bool,
                                        isDark: Bool) -> AtmospherePalette {
        if isDark {
            switch code {
            case 0, 1:
                if isDay {
                    return AtmospherePalette(
                        baseColors: [Color(red: 0.08, green: 0.16, blue: 0.30),
                                     Color(red: 0.06, green: 0.11, blue: 0.22),
                                     Color(red: 0.05, green: 0.07, blue: 0.12)],
                        glowColor: Color(red: 0.98, green: 0.78, blue: 0.36),
                        glowOpacity: 0.22,
                        bottomShade: .black,
                        bottomShadeOpacity: 0.25
                    )
                } else {
                    return AtmospherePalette(
                        baseColors: [Color(red: 0.05, green: 0.08, blue: 0.19),
                                     Color(red: 0.06, green: 0.07, blue: 0.15),
                                     Color(red: 0.03, green: 0.04, blue: 0.08)],
                        glowColor: Color(red: 0.45, green: 0.62, blue: 0.96),
                        glowOpacity: 0.20,
                        bottomShade: .black,
                        bottomShadeOpacity: 0.28
                    )
                }
            case 2, 3, 45, 48:
                return AtmospherePalette(
                    baseColors: [Color(red: 0.12, green: 0.15, blue: 0.21),
                                 Color(red: 0.09, green: 0.11, blue: 0.16),
                                 Color(red: 0.05, green: 0.07, blue: 0.10)],
                    glowColor: Color(red: 0.62, green: 0.72, blue: 0.86),
                    glowOpacity: 0.16,
                    bottomShade: .black,
                    bottomShadeOpacity: 0.24
                )
            case 51...67, 80...82:
                return AtmospherePalette(
                    baseColors: [Color(red: 0.07, green: 0.14, blue: 0.24),
                                 Color(red: 0.06, green: 0.10, blue: 0.18),
                                 Color(red: 0.04, green: 0.06, blue: 0.11)],
                    glowColor: Color(red: 0.28, green: 0.62, blue: 0.92),
                    glowOpacity: 0.22,
                    bottomShade: .black,
                    bottomShadeOpacity: 0.28
                )
            case 71...77, 85...86:
                return AtmospherePalette(
                    baseColors: [Color(red: 0.12, green: 0.18, blue: 0.27),
                                 Color(red: 0.09, green: 0.13, blue: 0.20),
                                 Color(red: 0.06, green: 0.08, blue: 0.13)],
                    glowColor: Color(red: 0.74, green: 0.87, blue: 1.0),
                    glowOpacity: 0.18,
                    bottomShade: .black,
                    bottomShadeOpacity: 0.20
                )
            case 95...99:
                return AtmospherePalette(
                    baseColors: [Color(red: 0.11, green: 0.09, blue: 0.22),
                                 Color(red: 0.08, green: 0.08, blue: 0.16),
                                 Color(red: 0.04, green: 0.05, blue: 0.09)],
                    glowColor: Color(red: 0.76, green: 0.62, blue: 0.98),
                    glowOpacity: 0.20,
                    bottomShade: .black,
                    bottomShadeOpacity: 0.30
                )
            default:
                return AtmospherePalette(
                    baseColors: [Color(red: 0.08, green: 0.12, blue: 0.20),
                                 Color(red: 0.06, green: 0.08, blue: 0.14),
                                 Color(red: 0.04, green: 0.05, blue: 0.09)],
                    glowColor: Color(red: 0.42, green: 0.64, blue: 0.92),
                    glowOpacity: 0.14,
                    bottomShade: .black,
                    bottomShadeOpacity: 0.24
                )
            }
        } else {
            switch code {
            case 0, 1:
                if isDay {
                    // 通透晴空蓝 + 暖阳余晕
                    return AtmospherePalette(
                        baseColors: [Color(red: 0.76, green: 0.89, blue: 0.99),
                                     Color(red: 0.88, green: 0.94, blue: 0.99),
                                     Color(red: 0.95, green: 0.97, blue: 0.99)],
                        glowColor: Color(red: 1.0, green: 0.84, blue: 0.42),
                        glowOpacity: 0.36,
                        bottomShade: Color(red: 0.76, green: 0.86, blue: 0.95),
                        bottomShadeOpacity: 0.20
                    )
                } else {
                    // 浅色设置下的黄昏/月夜柔靛
                    return AtmospherePalette(
                        baseColors: [Color(red: 0.78, green: 0.83, blue: 0.95),
                                     Color(red: 0.86, green: 0.89, blue: 0.97),
                                     Color(red: 0.93, green: 0.95, blue: 0.98)],
                        glowColor: Color(red: 0.62, green: 0.72, blue: 0.96),
                        glowOpacity: 0.30,
                        bottomShade: Color(red: 0.72, green: 0.78, blue: 0.90),
                        bottomShadeOpacity: 0.18
                    )
                }
            case 2, 3, 45, 48:
                return AtmospherePalette(
                    baseColors: [Color(red: 0.82, green: 0.86, blue: 0.91),
                                 Color(red: 0.89, green: 0.92, blue: 0.95),
                                 Color(red: 0.95, green: 0.96, blue: 0.98)],
                    glowColor: Color(red: 0.96, green: 0.97, blue: 1.0),
                    glowOpacity: 0.45,
                    bottomShade: Color(red: 0.75, green: 0.80, blue: 0.86),
                    bottomShadeOpacity: 0.18
                )
            case 51...67, 80...82:
                return AtmospherePalette(
                    baseColors: [Color(red: 0.73, green: 0.83, blue: 0.94),
                                 Color(red: 0.83, green: 0.89, blue: 0.96),
                                 Color(red: 0.91, green: 0.95, blue: 0.98)],
                    glowColor: Color(red: 0.46, green: 0.72, blue: 0.96),
                    glowOpacity: 0.25,
                    bottomShade: Color(red: 0.68, green: 0.79, blue: 0.90),
                    bottomShadeOpacity: 0.22
                )
            case 71...77, 85...86:
                return AtmospherePalette(
                    baseColors: [Color(red: 0.84, green: 0.91, blue: 0.98),
                                 Color(red: 0.91, green: 0.95, blue: 0.99),
                                 Color(red: 0.96, green: 0.98, blue: 1.0)],
                    glowColor: Color.white,
                    glowOpacity: 0.55,
                    bottomShade: Color(red: 0.76, green: 0.85, blue: 0.94),
                    bottomShadeOpacity: 0.16
                )
            case 95...99:
                return AtmospherePalette(
                    baseColors: [Color(red: 0.77, green: 0.79, blue: 0.91),
                                 Color(red: 0.85, green: 0.86, blue: 0.95),
                                 Color(red: 0.92, green: 0.93, blue: 0.97)],
                    glowColor: Color(red: 0.96, green: 0.80, blue: 0.42),
                    glowOpacity: 0.22,
                    bottomShade: Color(red: 0.68, green: 0.70, blue: 0.84),
                    bottomShadeOpacity: 0.22
                )
            default:
                return AtmospherePalette(
                    baseColors: [Color(red: 0.80, green: 0.89, blue: 0.97),
                                 Color(red: 0.90, green: 0.94, blue: 0.98),
                                 Color(red: 0.95, green: 0.97, blue: 0.99)],
                    glowColor: Color(red: 0.96, green: 0.92, blue: 0.78),
                    glowOpacity: 0.28,
                    bottomShade: Color(red: 0.75, green: 0.84, blue: 0.92),
                    bottomShadeOpacity: 0.16
                )
            }
        }
    }
}

// MARK: - 统一玻璃感卡片容器

/// 现代 iOS 通透卡片容器修饰符：半透明材质底 + 柔和圆角 + 细腻高光描边。
@MainActor
struct WeatherGlassCardModifier: ViewModifier {

    @Environment(\.colorScheme) private var colorScheme
    var cornerRadius: CGFloat = 18
    var padding: CGFloat = 14

    func body(content: Content) -> some View {
        content
            .padding(padding)
            .background(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .fill(colorScheme == .dark
                          ? Color.white.opacity(0.08)
                          : Color.white.opacity(0.76))
            )
            .overlay(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .stroke(colorScheme == .dark
                            ? Color.white.opacity(0.12)
                            : Color.white.opacity(0.88),
                            lineWidth: 0.8)
            )
    }
}

extension View {
    /// 套用统一的玻璃感天气卡片外观。
    func weatherGlassCard(cornerRadius: CGFloat = 18, padding: CGFloat = 14) -> some View {
        modifier(WeatherGlassCardModifier(cornerRadius: cornerRadius, padding: padding))
    }
}
