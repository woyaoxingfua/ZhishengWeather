//
//  ThemePaletteTests.swift
//  ZhishengWeatherTests
//
//  配色解析（纯函数）+ 外观偏好归一化 + 「深色抽层零视觉变化」回归守卫。
//
//  · resolve(appearance:systemScheme:)：穷举「外观档位 × 系统深浅」全组合。
//  · AppearancePreference：缺失键 / 未知值（"neon"）一律回退 "system"；
//    且只写 **App 本地 UserDefaults**，**不得**写入 App Group 共享容器。
//  · legacyDark 分量 == 重构前 Theme 的既有颜色（证明 Commit 1 零视觉变化）。
//
//  隔离纪律（对齐 AppIconSwitcherTests）：外观偏好相关用例只读写自己的独立
//  suite（`zs.test.theme.<UUID>`），tearDown 清空；**不写** `UserDefaults.standard`。
//

import XCTest
import Foundation
import SwiftUI
import UIKit
@testable import ZhishengWeather

@MainActor
final class ThemePaletteTests: XCTestCase {

    private var defaults: UserDefaults!
    private var suiteName: String!
    /// 被测对象：读与写绑**同一个**注入 store。
    private var appearance: AppearancePreference!

    override func setUpWithError() throws {
        try super.setUpWithError()
        // 每个用例从「缺失键」的独立 suite 出发，避免跨用例污染。
        suiteName = "zs.test.theme.\(UUID().uuidString)"
        defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        appearance = AppearancePreference(defaults: defaults)
        Theme.activePalette = .dark
    }

    override func tearDown() {
        if let defaults, let suiteName {
            defaults.removePersistentDomain(forName: suiteName)
        }
        defaults = nil
        suiteName = nil
        appearance = nil
        Theme.activePalette = .dark
        super.tearDown()
    }

    // MARK: - resolve 纯函数：全组合

    /// 显式「深色」档位：忽略系统深浅（系统浅色）。
    func testResolveDarkWithLightSystemYieldsDark() {
        XCTAssertEqual(ThemePalette.resolve(appearance: .dark, systemScheme: .light), .dark)
    }

    /// 显式「深色」档位：忽略系统深浅（系统深色）。
    func testResolveDarkWithDarkSystemYieldsDark() {
        XCTAssertEqual(ThemePalette.resolve(appearance: .dark, systemScheme: .dark), .dark)
    }

    /// 显式「浅色」档位：忽略系统深浅（系统深色）。
    func testResolveLightWithDarkSystemYieldsLight() {
        XCTAssertEqual(ThemePalette.resolve(appearance: .light, systemScheme: .dark), .light)
    }

    /// 显式「浅色」档位：忽略系统深浅（系统浅色）。
    func testResolveLightWithLightSystemYieldsLight() {
        XCTAssertEqual(ThemePalette.resolve(appearance: .light, systemScheme: .light), .light)
    }

    /// 「跟随系统」档位：系统浅色 → 浅色。
    func testResolveSystemWithLightSystemYieldsLight() {
        XCTAssertEqual(ThemePalette.resolve(appearance: .system, systemScheme: .light), .light)
    }

    /// 「跟随系统」档位：系统深色 → 深色。
    func testResolveSystemWithDarkSystemYieldsDark() {
        XCTAssertEqual(ThemePalette.resolve(appearance: .system, systemScheme: .dark), .dark)
    }

    // MARK: - 外观偏好：缺失键 / 未知值 → system

    /// 缺失键 → "system"（默认跟随系统）。
    func testAbsentAppearanceKeyYieldsSystem() {
        defaults.removeObject(forKey: AppearancePreference.key)
        XCTAssertEqual(appearance.appearance(), .system)
        XCTAssertEqual(appearance.appearance().rawValue, "system")
    }

    /// 未知存储值（如 "neon"）→ 回退 "system"。
    func testUnknownAppearanceValueFallsBackToSystem() {
        XCTAssertEqual(AppearancePreference.normalized("neon"), .system)
        defaults.set("neon", forKey: AppearancePreference.key)
        XCTAssertEqual(appearance.appearance(), .system)
    }

    /// 大小写不敏感归一化：存储 "LIGHT" 仍解析为 .light。
    func testAppearanceNormalizationIsCaseInsensitive() {
        XCTAssertEqual(AppearancePreference.normalized("LIGHT"), .light)
        XCTAssertEqual(AppearancePreference.normalized("Dark"), .dark)
    }

    /// 合法值往返（三档全覆盖）。
    func testAppearanceRoundTrip() {
        for setting in AppearanceSetting.allCases {
            appearance.setAppearance(setting)
            XCTAssertEqual(appearance.appearance(), setting)
        }
    }

    /// 持久化键名稳定，且**只**写注入的 App 本地 store，不入共享容器。
    func testAppearanceKeyIsAppLocalNotSharedContainer() {
        XCTAssertEqual(AppearancePreference.key, "zs.weather.appearance")

        let standardBefore = UserDefaults.standard.string(forKey: AppearancePreference.key)

        appearance.setAppearance(.light)
        XCTAssertEqual(defaults.string(forKey: AppearancePreference.key), "light")
        // 注入缝完整：写只进注入 suite，standard 一位都没动。
        XCTAssertEqual(UserDefaults.standard.string(forKey: AppearancePreference.key),
                       standardBefore,
                       "写入不得落到 UserDefaults.standard")

        // 小组件只跟随系统，App 的「外观」设置不得写进 App Group 共享容器
        // （只读检查，不写共享容器）。
        let shared = UserDefaults(suiteName: AppGroup.identifier)
        XCTAssertNil(shared?.string(forKey: AppearancePreference.key))
    }

    // MARK: - AppearanceStore：注入缝（SettingsView 初值的唯一来源）

    /// 初值必须来自**注入的** store（SettingsView 的 @State 走 `appearance.setting`）。
    func testAppearanceStoreRestoresFromInjectedStore() {
        appearance.setAppearance(.light)
        let store = AppearanceStore(defaults: defaults)
        XCTAssertEqual(store.setting, .light)
    }

    /// 写入只落注入的 store：读与写同一条缝，不污染 `.standard`。
    func testAppearanceStoreWritesToInjectedStoreOnly() {
        let standardBefore = UserDefaults.standard.string(forKey: AppearancePreference.key)
        let store = AppearanceStore(defaults: defaults)

        store.set(.dark)

        XCTAssertEqual(store.setting, .dark)
        XCTAssertEqual(defaults.string(forKey: AppearancePreference.key), "dark")
        XCTAssertEqual(UserDefaults.standard.string(forKey: AppearancePreference.key),
                       standardBefore,
                       "AppearanceStore 写入不得落到 UserDefaults.standard")
    }

    // MARK: - Commit 1 回归守卫：深色抽层「零视觉变化」

    /// legacyDark 的 7 个分量必须与重构前 Theme 的既有颜色逐位一致。
    ///
    /// 期望值 = 重构前 `Theme` 的原始字面量（独立于实现重新写出，避免自证）。
    func testLegacyDarkPaletteMatchesPreRefactorTheme() {
        assertRGB(ThemePalette.legacyDark.background, 0.043, 0.059, 0.051)
        assertRGB(ThemePalette.legacyDark.surface, 0.086, 0.114, 0.098)
        assertRGB(ThemePalette.legacyDark.accent, 0.353, 0.976, 0.549)
        assertRGB(ThemePalette.legacyDark.accentSecondary, 0.251, 0.851, 0.925)
        assertRGB(ThemePalette.legacyDark.primaryText, 0.902, 0.980, 0.925)
        assertRGB(ThemePalette.legacyDark.secondaryText, 0.549, 0.678, 0.604)
        assertRGB(ThemePalette.legacyDark.divider, 0.180, 0.255, 0.208)
    }

    // MARK: - 三支配色与 Theme token 解析

    /// Theme token 经 activePalette 解析：切到浅色 → token 变为浅色值。
    func testThemeTokensFollowActivePalette() {
        Theme.activePalette = ThemePalette.palette(for: .light)
        assertRGB(Theme.background, hex(0xEE), hex(0xF4), hex(0xFA))
        assertRGB(Theme.accent, hex(0x1D), hex(0x6F), hex(0xE2))
        assertRGB(Theme.primaryText, hex(0x0F), hex(0x17), hex(0x2A))

        Theme.activePalette = ThemePalette.palette(for: .dark)
        assertRGB(Theme.background, hex(0x08), hex(0x0D), hex(0x18))
        assertRGB(Theme.accent, hex(0x52), hex(0xA8), hex(0xFF))
        assertRGB(Theme.primaryText, hex(0xF1), hex(0xF5), hex(0xFA))
    }

    /// 浅色 · 清透晴空：7 个分量与给定 hex 精确一致。
    func testLightPaletteMatchesSpecifiedHex() {
        assertRGB(ThemePalette.light.background, hex(0xEE), hex(0xF4), hex(0xFA))
        assertRGB(ThemePalette.light.surface, hex(0xFF), hex(0xFF), hex(0xFF))
        assertRGB(ThemePalette.light.accent, hex(0x1D), hex(0x6F), hex(0xE2))
        assertRGB(ThemePalette.light.accentSecondary, hex(0x38), hex(0x98), hex(0xF8))
        assertRGB(ThemePalette.light.primaryText, hex(0x0F), hex(0x17), hex(0x2A))
        assertRGB(ThemePalette.light.secondaryText, hex(0x5A), hex(0x6B), hex(0x7E))
        assertRGB(ThemePalette.light.divider, hex(0xDC), hex(0xE6), hex(0xF2))
    }

    /// 深色 · 星夜蓝：7 个分量与给定 hex 精确一致。
    func testDarkPaletteMatchesSpecifiedHex() {
        assertRGB(ThemePalette.dark.background, hex(0x08), hex(0x0D), hex(0x18))
        assertRGB(ThemePalette.dark.surface, hex(0x13), hex(0x1C), hex(0x2E))
        assertRGB(ThemePalette.dark.accent, hex(0x52), hex(0xA8), hex(0xFF))
        assertRGB(ThemePalette.dark.accentSecondary, hex(0x76), hex(0xC7), hex(0xFF))
        assertRGB(ThemePalette.dark.primaryText, hex(0xF1), hex(0xF5), hex(0xFA))
        assertRGB(ThemePalette.dark.secondaryText, hex(0x8F), hex(0xA3), hex(0xBC))
        assertRGB(ThemePalette.dark.divider, hex(0x1F), hex(0x2D), hex(0x46))
    }

    // MARK: - 工具

    /// 8bit hex 分量 → 0…1。
    private func hex(_ value: Int) -> Double {
        Double(value) / 255.0
    }

    /// 断言 `Color` 的 sRGB 分量（经 UIColor 桥接提取）等于期望值。
    ///
    /// 容差 1e-3：覆盖 Color↔UIColor↔sRGB 的浮点/色彩空间往返误差，
    /// 同时仍把分量钉在规格的三位小数精度上（相邻 8bit 档相差 ≈0.0039，
    /// 远大于该容差，不会把相邻色误判为相等）。
    private func assertRGB(_ color: Color,
                           _ red: Double,
                           _ green: Double,
                           _ blue: Double,
                           accuracy: Double = 1e-3,
                           file: StaticString = #filePath,
                           line: UInt = #line) {
        let uiColor = UIColor(color)
        var r: CGFloat = 0
        var g: CGFloat = 0
        var b: CGFloat = 0
        var a: CGFloat = 0
        let resolved = uiColor.getRed(&r, green: &g, blue: &b, alpha: &a)
        XCTAssertTrue(resolved, "无法解析颜色分量：\(uiColor)", file: file, line: line)
        XCTAssertEqual(Double(r), red, accuracy: accuracy, file: file, line: line)
        XCTAssertEqual(Double(g), green, accuracy: accuracy, file: file, line: line)
        XCTAssertEqual(Double(b), blue, accuracy: accuracy, file: file, line: line)
    }
}
