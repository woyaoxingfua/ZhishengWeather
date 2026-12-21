//
//  ThemePalette.swift
//  Core / UI  [App + Widget 共用]
//
//  配色值类型 + 配色解析**纯函数**。
//  仅使用 SwiftUI（无 UIKit），以保证可被 Widget target 编译。
//
//  · ThemePalette   ：一套 7 色配色（运行时可整包替换）。
//  · ThemePaletteID ：配色标识（解析结果）。
//  · resolve(...)   ：(外观档位, 系统深浅) → 配色标识（纯函数，分支只在这一处）。
//
//  三支配色：
//    · legacyDark —— v0.1.0 深色配色基线（重构零视觉变化的回归守卫断言用；
//                    业务不再引用，仅测试断言其分量与重构前逐位一致）。
//    · dark       —— 深色 · 打磨磷光（中性近黑 + 薄荷绿数据色）。
//    · light      —— 浅色 · 清冷翡翠（冷灰纸 + 翡冷翠数据色）。
//

import SwiftUI

/// 一套完整的界面配色（7 个语义色）。
///
/// 为什么做成值类型而非散落的静态常量：外观切换需要在运行时**整包**替换一支
/// 配色。值类型 + 查表（`ThemePalette.palette(for:)`）让「当前配色」只有一个
/// 真源，避免 7 个 token 各自解析、各自漂移。
struct ThemePalette {

    /// 页面背景。
    let background: Color
    /// 卡片 / 单元格底色。
    let surface: Color
    /// 主强调色（仅用于点亮数据，不铺大面积色块）。
    let accent: Color
    /// 次级强调色（次级语义，如 UV / 低温）。
    let accentSecondary: Color
    /// 主文字。
    let primaryText: Color
    /// 次级文字。
    let secondaryText: Color
    /// 分隔线 / 弱化描边。
    let divider: Color
}

/// 配色标识（解析结果）。
///
/// 绑定「解析」与「查表」的中间类型：解析只需产出标识，视图层再据此查表，
/// 避免在 body 里散落 `if/switch` 条件。
enum ThemePaletteID: String, Hashable, Codable {
    /// 深色。
    case dark
    /// 浅色。
    case light
}

extension ThemePalette {

    // MARK: - 三支配色

    /// v0.1.0 深色配色基线（**重构前 Theme 的既有颜色，逐字保留**）。
    ///
    /// 用途：回归测试断言「配色抽层忠实复刻既有颜色」（零视觉变化的证据）。
    /// 业务代码不再引用它 —— 生产深色已升级为 `.dark`（打磨磷光）。
    static let legacyDark = ThemePalette(
        background: Color(red: 0.043, green: 0.059, blue: 0.051),
        surface: Color(red: 0.086, green: 0.114, blue: 0.098),
        accent: Color(red: 0.353, green: 0.976, blue: 0.549),
        accentSecondary: Color(red: 0.251, green: 0.851, blue: 0.925),
        primaryText: Color(red: 0.902, green: 0.980, blue: 0.925),
        secondaryText: Color(red: 0.549, green: 0.678, blue: 0.604),
        divider: Color(red: 0.180, green: 0.255, blue: 0.208)
    )

    /// 深色 · 星夜蓝：深邃夜空蓝 + 明亮天蓝强调色（彻底告别旧薄荷绿）。
    static let dark = ThemePalette(
        background: Color(red: 0.0313725, green: 0.0509804, blue: 0.0941176),    // #080D18
        surface: Color(red: 0.0745098, green: 0.1098039, blue: 0.1803922),       // #131C2E
        accent: Color(red: 0.3215686, green: 0.6588235, blue: 1.0),              // #52A8FF
        accentSecondary: Color(red: 0.4627451, green: 0.7803922, blue: 1.0),     // #76C7FF
        primaryText: Color(red: 0.9450980, green: 0.9607843, blue: 0.9803922),   // #F1F5FA
        secondaryText: Color(red: 0.5607843, green: 0.6392157, blue: 0.7372549), // #8FA3BC
        divider: Color(red: 0.1215686, green: 0.1764706, blue: 0.2745098)        // #1F2D46
    )

    /// 浅色 · 清透晴空：清朗淡天蓝底 + 晴空蓝强调色（彻底告别旧墨绿）。
    static let light = ThemePalette(
        background: Color(red: 0.9333333, green: 0.9568627, blue: 0.9803922),   // #EEF4FA
        surface: Color(red: 1.0, green: 1.0, blue: 1.0),                         // #FFFFFF
        accent: Color(red: 0.1137255, green: 0.4352941, blue: 0.8862745),        // #1D6FE2
        accentSecondary: Color(red: 0.2196078, green: 0.5960784, blue: 0.9725490), // #3898F8
        primaryText: Color(red: 0.0588235, green: 0.0901961, blue: 0.1647059),   // #0F172A
        secondaryText: Color(red: 0.3529412, green: 0.4196078, blue: 0.4941176), // #5A6B7E
        divider: Color(red: 0.8627451, green: 0.9019608, blue: 0.9490196)        // #DCE6F2
    )

    // MARK: - 解析（纯函数）

    /// 由标识取配色（纯查表）。
    ///
    /// - Parameter id: 配色标识。
    /// - Returns: 对应配色。
    static func palette(for id: ThemePaletteID) -> ThemePalette {
        switch id {
        case .dark: return .dark
        case .light: return .light
        }
    }

    /// **纯函数**：外观档位 + 系统深浅 → 配色标识。
    ///
    /// 语义：显式档位（dark / light）忽略系统深浅；`system` 档位取系统深浅。
    /// 全部条件分支集中在此，视图层只做「查表 + 应用」，不在 body 内散落判断。
    ///
    /// - Parameters:
    ///   - appearance: 外观档位。
    ///   - systemScheme: 当前系统深浅。
    /// - Returns: 应生效的配色标识。
    static func resolve(appearance: AppearanceSetting,
                        systemScheme: ColorScheme) -> ThemePaletteID {
        switch appearance {
        case .dark: return .dark
        case .light: return .light
        case .system: return systemScheme == .dark ? .dark : .light
        }
    }
}
