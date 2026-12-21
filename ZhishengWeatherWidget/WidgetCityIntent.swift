//
//  WidgetCityIntent.swift
//  Core / Logic  [App + Widget 共用]
//
//  F-C 桌面小组件城市选择：Intent 三件套
//  （WidgetCityEntity + WidgetCityQuery + WidgetCitySelectionIntent）。
//
//  ⚠️ 纪律：本文件住在 `Core/Logic`，由 project.yml 自动挂入主 App 与 Widget
//  两个 target（与 `Core/Logic/WidgetRefreshIntent.swift` 同路径同惯例）。
//
//  ⚠️ **归因更正（2026-09，勿再按旧注释推理）**：
//  本文件一度被判定为「小组件永远无数据」的根因，理由是"Intent 必须在主 App
//  target 也有定义"。**该归因已被证伪，不要再把它当结论引用**：
//  · 真正成立的搬 Core 理由是 `openAppWhenRun = true`（见
//    `WidgetRefreshIntent.swift` 文件头「注意：AppIntent 需同时编译进主 App target
//    与 Widget target」段）—— 那要求 Intent 进**主 App target**，
//    因为系统在主 App 进程执行 `perform()`。
//  · 而本类型是 `WidgetConfigurationIntent`，**没有** `openAppWhenRun`，只在
//    **widget 进程**里被系统反序列化。故"`WidgetRefreshIntent` 需要进 app target"
//    这条纪律**不适用于本类型**，把它当同一条属过度泛化。
//  · 且该归因**解释不了**「用户在编辑界面能正常选城市并保存」—— 若类型定义缺失，
//    选择器本身就该坏。
//
//  ✅ 当前**最强的候选根因**（代码级、可复现的机制）：本类型**缺 initializer**。
//  非可选 `@Parameter` 且无 `default:` 时，Apple 要求默认值由 init 提供；
//  缺 init → 系统读回配置时退回 `defaultQuery.defaultResult()`（= `followApp`
//  哨兵）→ **用户选了什么都被静默替换成默认值**。修法见下方
//  `WidgetCitySelectionIntent.init`。
//  ⚠️ 仍**未在真机验证**（本仓唯一编译门禁是 CI，验不了真机）—— 措辞按「候选」
//  而非「已修好」：真机装上后若仍无数据，说明另有原因，别把这处当已定论。
//
//  ⚠️ 另：WidgetKit 占位渲染会系统套一层 `redacted(reason: .placeholder)`，
//  把内容涂成点阵方块 —— 连「未选择城市」这类文案都看不见，**导致此前两次误判根因**。
//  故**6 个**内容根视图（Small / Medium / Large + Accessory
//  Circular / Rectangular / Inline）都挂了 `.unredacted()`（分别见
//  `ZhishengWeatherWidget/{Small,Medium,Large}WeatherView.swift` 与
//  `AccessoryWeatherViews.swift`，每文件 1 处），让占位与空态照常显示
//  `WidgetCopy` 的文案，下次真机上一眼就能看出卡在哪一步。
//
//  ── 真机判别器（City 名 + 现象位，三态互斥，一眼可分）────────────────────
//  ⚠️ **默认状态（未选城市）不能用来判断修复是否成功**：默认哨兵走
//  `followApp` 分支，而 App Group 容器在侧载产物上恒不可用
//  → `followAppOutcome` 必然 `.needsConfiguration` → 「默认没数据」是**预期**行为，
//  与本缺陷是否修好**无关**。必须**选一个具体城市**再看。
//  判据（判据落在 `WidgetCopy.cityText` + `conditionText`）：
//    · 标题 `—`（cityText 皆 nil → city==nil）+「暂无数据」 → **配置回读仍坏**
//      （city 退回哨兵；本文件 init 未生效或系统持久化层另有问题）；
//    · 标题「杭州」+ `--°` +「未能获取天气」 → **读回成功、取数链路坏**
//      （`.fetchFailed`，问题在 WidgetWeatherService / 网络，与配置无关）；
//    · 标题「杭州」+ 真实温度 → **全通，本轮修法命中**。
//  有了 `.unredacted()`，这一行标题在真机上**可见** —— 这正是本轮加它的主要收益。
//
//  ⚠️「禁联网」硬规则（**绝对规则，不设例外**）：本文件所有方法
//  （`suggestedEntities()` / `entities(for:)` / `defaultResult()`）
//  **只允许纯本地读**（经 `AppGroupStore` 读共享容器；容器不可用 → 只剩哨兵 +
//  内置目录），**禁止任何网络类型引用**；`qa-static-check.sh` SC-40 保持零命中。
//
//  ⚠️ 同源的「禁定位」硬规则（P1-C7 / AC-C15② / AC-C17）：本文件**禁止**引用
//  `CoreLocation` 或 `WidgetLocationProviding`。「当前位置」在本文件里**只是一个
//  静态哨兵项**（`WidgetCityEntity.currentLocation`）：
//    · **恒出现**（不查权限、不看设备状态 —— 候选列表的内容不得依赖运行时状态，
//      否则配置界面的行为不确定，且 CI 与真机必然分歧）；
//    · **不定位**（真正的取点在 `WeatherProvider.timeline`，那才是允许的 IO 路径）。
//  故本文件即便把「当前位置」加进候选，也**零新增 IO**。
//
//  依据：AC-C8（docs/handover/PRD-zhisheng-ios-P1.md §4.4(a)）——
//  「配置解析是纯本地读 + 纯函数映射，不允许任何网络请求」；对应真机判据 F-C-8
//  （飞行模式 + 断 App Group 下，编辑小组件界面仍能打开、不卡死）。
//
//  【C2 撤回声明（team lead 裁定，2026-09-17）】本文件曾一度被
//  docs/handover/ARCH-zhisheng-ios-widget-selfsufficiency.md 的 `废弃-3`
//  **单方面收窄**为「仅 C2（配置界面的城市名搜索，即字符串查询）允许联网」。
//  该收窄**已被否决并撤回**（注意：是**否决**，不是「收窄」）。撤回理由三条：
//    ① 越权：收窄一条已批准、且挂真机判据的 AC，属 AC 拥有者（PM）的权限，
//       架构师 / 实现者无权自行废止；
//    ② 不可验：F-C-8 只能在真机验（本仓唯一编译门禁是 CI，验不了真机），
//       带着不可验证的卡死风险去违一条明文禁令，不成立；
//    ③ 非必要：C2 不是「选择器不为空」的必要条件 —— `suggestedEntities()`
//       已是「哨兵 + 容器城市 + 内置目录（34 城）」，去掉 C2 照样选得到真实城市。
//  另：URLSession 默认超时 60s，在小组件配置界面的执行预算下是**真实卡死风险**。
//  替代方案（内置目录扩容至地级市 / 「当前位置」配置项）见上述 ARCH 文档
//  「裁定记录」一节；本文件不再包含任何联网方法。
//
//  关键裁定：
//  - R-C1：Intent 参数为**非可选** `WidgetCityEntity` + 哨兵实体默认值，
//    不用"可选参数 + nil 默认"（iOS 17 各小版本对 optional parameter 的
//    "清除"交互不一致，属不可控面；哨兵让"跟随 App"成为候选列表第一项）。
//  - 零自管持久化（AC-C4 / F-C-11）：参数值由系统 per-instance 存取，
//    本文件既不写共享 key 也不按 family 分桶。
//  - `WidgetCityEntity` 的**存储形状不变**（id / name / subtitle 三个字段，
//    不加不减）：旧实例由系统按 per-instance 持久化，形状不变即天然兼容；
//    解析所需的坐标就在 `id` 字符串里（规范坐标回填，ARCH §10）。
//

import AppIntents
import Foundation
import WidgetKit

/// 配置界面里的一个城市选项。
struct WidgetCityEntity: AppEntity, Identifiable, Codable, Sendable {

    /// "跟随 App"哨兵 id；唯一真源在 Core 的 `WidgetCityResolver.followAppID`
    /// （R-C5：与 `City.makeID` 产物 "%.2f,%.2f" 格式互斥），此处仅转发，
    /// 全仓禁止再写 "follow-app" 字面量。
    static let followAppID = WidgetCityResolver.followAppID

    /// "当前位置"哨兵 id；唯一真源在 Core 的 `WidgetCityResolver.currentLocationID`
    /// （R-C6：与 `City.makeID` 产物、与 `followAppID` 三者互斥），此处仅转发，
    /// 全仓禁止再写 "current-location" 字面量。
    static let currentLocationID = WidgetCityResolver.currentLocationID

    /// 哨兵实体（候选列表第一项；AC-C1 / AC-C2）。
    static let followApp = WidgetCityEntity(id: followAppID, name: "跟随 App", subtitle: nil)

    /// 「当前位置」哨兵实体（候选列表第二项；AC-C14 / AC-C15②）。
    ///
    /// ⚠️ **恒出现**：不查权限、不定位、不联网（见文件头「禁定位」规则）。
    /// 展示名取自 Core 的 `WidgetLocationResolver.currentLocationName`（AC-C14 明文的
    /// 「当前位置」），避免两处各写一套名字。
    static let currentLocation = WidgetCityEntity(
        id: currentLocationID,
        name: WidgetLocationResolver.currentLocationName,
        subtitle: nil)

    /// Apple 规范形式：AppIntents 编译期抽取器要求 name 为字面量；
    /// 直接 `= "城市"` 会触发 "Expect a compile-time constant literal"（CI 实测）。
    static var typeDisplayRepresentation = TypeDisplayRepresentation(name: "城市")

    static var defaultQuery = WidgetCityQuery()

    /// City.id 或哨兵 id。
    var id: String
    /// 展示名（"杭州" / "跟随 App"）。
    var name: String
    /// 去歧义副标题（"中国 · 浙江"），nil 安全（AC-B20：缺省绝不渲染 "null"）。
    var subtitle: String?

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(title: "\(name)",
                              subtitle: subtitle.map { "\($0)" })
    }

    /// City → Entity（同序同源映射的唯一入口，AC-C1"按 App 内排序"）。
    /// - Parameter city: 目录中的城市。
    /// - Returns: 配置界面选项。
    static func make(_ city: City) -> WidgetCityEntity {
        // 副标题消歧：country / admin1 有则拼"中国 · 浙江"，缺省不渲染占位。
        let subtitle: String?
        switch (city.country, city.admin1) {
        case let (country?, admin1?):
            subtitle = "\(country) · \(admin1)"
        case let (country?, nil):
            subtitle = country
        case let (nil, admin1?):
            subtitle = admin1
        case (nil, nil):
            subtitle = nil
        }
        return WidgetCityEntity(id: city.id, name: city.name, subtitle: subtitle)
    }
}

/// 候选查询。
///
/// 三条方法（`suggestedEntities` / `entities(for:)` / `defaultResult`）**全部纯本地读**，
/// 不含任何网络类型引用（AC-C8：配置解析禁止发起网络请求）；判定逻辑全部在 Core
/// 纯函数（`WidgetCityCatalog` / `WidgetBuiltInCities`），本类型只做 1 行 `map`。
///
/// ⚠️ 本类型**不**符合「配置界面的字符串搜索协议」（C2）—— 那会引入
/// 配置路径联网，违反 AC-C8（详见文件头 C2 撤回声明）。
struct WidgetCityQuery: EntityQuery {

    /// 配置 picker 候选 = **[跟随 App, 当前位置] + 可见城市**（口径见下）。
    ///
    /// 两个哨兵**恒为前两项**且顺序固定：① 「跟随 App」是默认值（AC-C2），
    /// ② 「当前位置」**恒出现**（AC-C15②：不按权限动态隐藏 —— 隐藏会让人以为
    /// 功能不存在；且候选列表内容不得依赖运行时设备状态）。
    ///
    /// 可见城市 = 容器城市（保持共享容器数组顺序 = App 内顺序，AC-C1）
    ///          + 内置城市中**未在容器出现**的（C1 顺序）。
    /// 为什么要拼 C1：App Group 容器在未签名侧载产物上永久为空 → 只列容器城市时
    /// 候选只剩哨兵（一个真实城市都没有），用户**无法主动选择**任何城市。
    /// 注意 C1 **不是**替用户默认城市：只有用户**主动选中**才生效
    /// （决策 #4：绝不静默替换成别的城市）。
    func suggestedEntities() async throws -> [WidgetCityEntity] {
        let container = WidgetCityCatalog.rawCities(from: AppGroupStore().loadCities())
        let visible = WidgetCityCatalog.visibleCities(container: container,
                                                     builtIn: WidgetBuiltInCities.cities)
        return [WidgetCityEntity.followApp, WidgetCityEntity.currentLocation]
            + visible.map(WidgetCityEntity.make)
    }

    /// 系统恢复既有配置值时调用（配置界面的**唯一**回显路径）。
    ///
    /// 必须与解析层同源接 C0/C1（含规范坐标回填），否则「用内置城市 / 坐标配置的实例」在编辑界面
    /// 会被**错误回显成哨兵**（系统只按 id 查回实体）。
    /// 回显优先级：哨兵 → 容器城市 → 内置城市 → 规范坐标回填（名称为 id 串）
    /// →哨兵（怪值兜底）。
    /// ⚠️ **不要**把这个兜底读成"与 `WidgetCityResolver.resolveOutcome` 的
    /// `.needsConfiguration` 语义对齐、因而合理"——**两者并不对齐**，且本兜底
    /// 有一个远比"显示错"严重的代价，见下方 ⚠️⚠️ 段。简言之：解析层给
    /// `.needsConfiguration` 只是**如实说"没城市"**，而本兜底会**改写用户的选择**。
    ///
    /// ⚠️ 已知限制（ARCH §10-3 / A10）：坐标回填路径拿不到展示名（系统只给 id，
    /// 旧实体不携带 city 记录），故用**坐标串本身**作确定性名称；该路径只出现在
    /// 「用户搜到过、但既不在容器也不在内置目录」的城市上。时区同样缺失 →
    /// 时刻渲染回退设备时区（既有安全行为，绝不硬编码偏移）。
    ///
    /// ⚠️⚠️ **下面那个 `return .followApp` 兜底会「覆盖」用户的选择，不只是显示问题**
    /// （2026-09 补记，勿按"仅回显错误"理解）：
    /// 本方法**不只**用于界面回显 —— 系统反序列化 per-instance 配置时，会拿
    /// `entities(for:)` 的返回值**回写**该实例的配置。所以一旦某个 id 落到这个兜底，
    /// 用户**原本选中的真实城市会被哨兵悄悄替换掉**（配置被改写，不是显示错）。
    /// 已知当前**不触发**，但**理由不是「id 必规范」**（`City.id` 是 `var`，且`City`
    /// 是 `Codable`，合成 `init(from:)` 会从 JSON **直接解id**、不经 `makeID`，
    /// 故容器里一份id 写成 `"30.250,120.170"` 的 JSON 就能产出非规范 id）。
    /// 真正让「当前不触发」成立的是**侧载渠道上容器恒空**：
    ///   · 容器不可用 → `AppGroupStore.loadCities()` 返 `.missing`
    ///     （`Core/Storage/AppGroupStore.swift` 里`loadCities()` 首个 guard 的
    ///     `else` 分支）→ `WidgetCityCatalog.rawCities` 对 `.missing/.corrupt`
    ///     给 `[]` → **容器数组必为空**，故 widget 侧**根本没有解码路径**；
    ///   · 用户在配置界面选中的 id，来自 `suggestedEntities()` 里的
    ///     `WidgetCityEntity.make(city)`，而那些 `City` 全部出自
    ///     `WidgetBuiltInCities.cities` / `City.init` → 必是 `makeID` 产物。
    /// 而两条还原分支恰好覆盖得住：`city(forID:)` 命中内置目录，
    /// `city(fromCanonicalID:)` 兜**规范**坐标串（往返稳定）。
    /// ⚠️ 两条**够不着**的情形（故别把结论说过头）：**非规范坐标串**会被
    /// `city(fromCanonicalID:)` 拒绝（`WidgetCityCatalog.city(fromCanonicalID:name:)`
    /// 尾部那句 `guard City.makeID(lat,lon) == id else { return nil }` 要求
    /// **逐字相等**，非规范反例见该函数文档的「严格性」段）→ 落到本兜底。
    /// 另：内置目录漂移 / 城市改名（id 变化）同样会踩到。
    /// 这两种情形的正确处置都是**升级 id 映射表**（把旧 id 迁到新 id），
    /// **而不是**让兜底静默改掉用户的选择。
    func entities(for identifiers: [String]) async throws -> [WidgetCityEntity] {
        let container = WidgetCityCatalog.rawCities(from: AppGroupStore().loadCities())
        return identifiers.map { id in
            guard id != WidgetCityEntity.followAppID else { return .followApp }
            guard id != WidgetCityEntity.currentLocationID else { return .currentLocation }
            if let city = WidgetCityCatalog.city(forID: id,
                                                container: container,
                                                builtIn: WidgetBuiltInCities.cities) {
                return WidgetCityEntity.make(city)
            }
            if let city = WidgetCityCatalog.city(fromCanonicalID: id, name: id) {
                return WidgetCityEntity.make(city)
            }
            return .followApp
        }
    }

    /// 默认值 = 哨兵（AC-C2：不是硬编码北京）。
    func defaultResult() async -> WidgetCityEntity? {
        WidgetCityEntity.followApp
    }
}

/// 小组件配置 Intent（三 family 共用同一类型，F-C-9 防线）。
struct WidgetCitySelectionIntent: WidgetConfigurationIntent {

    // 纪律：title / description 用 Apple 示例的 static var + 字面量形式，
    // 编译期抽取器不接受非字面量表达式（CI 实测）。
    static var title: LocalizedStringResource = "城市"
    static var description = IntentDescription(
        "选择此小组件显示的城市；默认跟随主 App 当前选中城市。")

    /// 非可选（R-C1）。**禁止加 `default:`**——AppIntents 要求 default 为
    /// 编译期字面量，静态属性会挂编译（CI 实测）；默认值改由本类型下方的
    /// `init()` 在**函数体内**赋值（哨兵 = `WidgetCityEntity.followApp`，
    /// 与 `WidgetCityQuery.defaultResult()` 同口径，AC-C2：不是硬编码北京）。
    ///
    /// ⚠️ 既然默认值已由 `init()` 提供，就**不要再依赖 `defaultResult()`
    /// 来兜读回** —— 二者只是恰好同值，不是同一机制（详见 `init()` 的注释）。
    /// 可选（符合 Apple `WidgetConfigurationIntent` 对 `@Parameter` 类型的要求，
    /// 消除编译器警告）；默认值仍由下方无参 `init()` 赋为 `.followApp` 哨兵。
    @Parameter(title: "城市")
    var city: WidgetCityEntity?

    /// 底色三档（A3-5，AC-A3-11）：透明 / 玻璃 / 不透明。
    /// 系统按 per-instance 持久化；默认"玻璃"（与 A1 前视觉一致）。
    @Parameter(title: "底色", default: WidgetBackgroundStyle.glass)
    var backgroundStyle: WidgetBackgroundStyle

    /// ⚠️ **必须有这个 initializer**（2026-09 真机缺陷修点，勿删）。
    ///
    /// Apple 明文要求：`@Parameter` 若是**非可选**且**没有 `default:`**，
    /// 该默认值**必须由 intent 的 initializer 提供**。缺initializer 时，
    /// 系统反序列化 per-instance 配置会退回 `WidgetCityQuery.defaultResult()`
    /// ——也就是 `followApp` 哨兵，**无论用户在编辑界面选了什么**。
    ///
    /// 缺陷链（本条注释存在的全部理由）：
    ///   `configuration.city.id == followAppID`
    ///     → `WidgetCityResolver.mode(forEntityID:)` 判为 `.followApp`
    ///     → `followAppOutcome(container:)`（侧载产物 App Group 容器不可用，
    ///       `selectedID` 恒 nil）→ `.needsConfiguration`
    ///     → `WidgetDataResolver`「无城市就不取数」→ **零网络请求**
    ///     → 小组件**永远** `--°` / 「暂无数据」。
    /// 而用户在编辑界面**能正常选择城市并保存**（选择器本身工作正常），
    /// 只有「读回来」这一步被静默替换成默认值 —— 这正是本缺陷的特征签名。
    ///
    /// ⚠️ 为什么**不能**改成 `@Parameter(default:)` 来省掉这个 init：
    /// `default:` 要求**编译期字面量**，而哨兵是静态属性
    /// `WidgetCityEntity.followApp`（非字面量）—— 加了会挂编译（R-C1，CI 实测）。
    /// `init` 里的赋值是**运行时求值**的普通 Swift，不受该限制，故走 init。
    ///
    /// 默认值与 `WidgetCityQuery.defaultResult()`（AC-C2 哨兵）、以及
    /// `backgroundStyle` 的 `default: .glass` 三者**必须同口径**。
    /// 同仓库 `WidgetRefreshIntent` 也有 `init() {}`，属同一纪律。
    ///
    /// ⚠️ **必须是「无参」init，不能写成带默认参数的形式**（CI 实测，
    /// run 37034221227）：写成
    /// `init(city: WidgetCityEntity = .followApp, backgroundStyle: ... = .glass)`
    /// 语法合法，但 Swift **不会**把它当成 `init()`，还会**阻止编译器合成**
    /// 无参初始化器 → AppIntents 判定该类型不符合协议：
    /// `error: type 'WidgetCitySelectionIntent' does not conform to protocol 'AppIntent'`。
    /// 故默认值在函数体内赋值，与 `WidgetRefreshIntent.init() {}` 保持同形。
    init() {
        self.city = .followApp
        self.backgroundStyle = .glass
    }
}

/// 小组件底色三档（AppIntents 参数枚举）。
enum WidgetBackgroundStyle: String, AppEnum, CaseIterable, Sendable {
    case transparent
    case glass
    case opaque

    static var typeDisplayRepresentation = TypeDisplayRepresentation(name: "底色")

    static var caseDisplayRepresentations: [WidgetBackgroundStyle: DisplayRepresentation] {
        [.transparent: "柔光磨砂", .glass: "天空渐变", .opaque: "纯净实底"]
    }
}
