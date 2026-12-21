//
//  WeatherViewModel.swift
//  ZhishengWeather（主 App target）
//
//  @Observable + @MainActor 视图模型。
//  F-B 多城市改造（ARCH-FB §3.2）：
//    - 持有 CityDirectory（城市目录纯逻辑）+ 双共享 key 持久化（D-1）；
//    - refresh 定位流：定位成功才 upsert"当前位置"（AC-B3），取数坐标 = 选中城市；
//    - 新增 select / addAndSelect / remove / moveDisplayedCities / toggleFavorite 动作；
//    - **R-3（本轮最高回归风险）**：snapshot.location 的覆盖源 = 选中城市
//      （`selectedCity.locationInfo`），而非定位结果 —— 遗漏会导致切换城市后
//      主屏与小组件 header 仍显示"当前位置/北京"。
//
//  红线（全部保留，未动）：State 枚举结构、`@MainActor @Observable`、
//  `isRefreshing` 门闩、冷启动缓存预填、失败降级分支（refresh 路径）、
//  refreshIfNeeded 新鲜度窗口。
//

import Foundation
import Observation
import WidgetKit

@MainActor
@Observable
final class WeatherViewModel {

    /// 界面状态。
    enum State: Equatable {
        /// 首次加载（无任何内容）。
        case loading
        /// 已加载（展示 `snapshot`）。
        case loaded(WeatherSnapshot)
        /// 失败（可携带上次缓存用于降级展示）。
        case failed(cached: WeatherSnapshot?, message: String)
    }

    /// 当前状态。
    private(set) var state: State = .loading
    /// 最近一次定位结果（UI 不直接消费；header 用 snapshot.location）。
    private(set) var location: LocationInfo = .beijing
    /// 定位相关提示（本轮：权限被拒不再静默）。
    ///
    /// 由 `FaultDomain.classify(locationOutcome:)` 纯裁定：只有「权限被拒 / 受限」
    /// 才有文案；未作答 / 单次失败保持既有静默回落（不打扰用户）。nil = 无提示。
    private(set) var locationNotice: String? = nil
    /// App Group 共享容器故障提示（本轮：写失败 / 容器不可用不再静默）。
    ///
    /// nil = 正常；非 nil = 需要让用户知道的共享容器问题（小组件可能读不到数据）。
    private(set) var storageIssue: String? = nil

    /// 城市目录（F-B）：数组顺序即展示顺序（D-2）。
    private(set) var directory: CityDirectory
    /// 会话内"最近一次已知温度"缓存（AC-B16，裁定：不跨启动持久化，冷启动 `--`）。
    private(set) var snapshotsByCity: [String: WeatherSnapshot] = [:]

    /// 当前选中城市的时区（D-4 时间渲染用，方案 b）。
    ///
    /// `LocationInfo` 无时区字段，故时区从**选中的 `City`** 派生（不改模型 / 不改载荷）。
    /// 缺省 / 非法 IANA 标识 → 设备时区（`WeatherTimeFormatter` 内裁定，保持既有行为）。
    var selectedTimeZone: TimeZone {
        WeatherTimeFormatter.timeZone(for: directory.selectedCity)
    }

    /// 新鲜度窗口（秒）的只读访问器：供诊断面板 / 陈旧提示复用**同一个**常量，
    /// 避免在别处再写一个「15 分钟」字面量（诊断面板属于本轮新增消费方）。
    var freshnessWindowInterval: TimeInterval { freshnessWindow }

    /// 共享容器里的主载荷是否已超过新鲜度窗口（主屏「陈旧提示」用）。
    ///
    /// 数据源 = `SharedWeatherPayload.updatedAt`（Widget 读的同一份载荷），
    /// 阈值复用主循环的 `freshnessWindow`，不新增第二个数字。
    /// 无载荷（从未成功落盘）→ false（此时由 .loading / .failed 分支表达，不叠加提示）。
    ///
    /// 本轮（可诊断性）：**陈旧判定式**下沉到 Core 纯函数 `StalePolicy.isStale`
    /// （严格大于阈值才算陈旧，可边界单测），本处只负责取「数据时刻 + 阈值」两个入参，
    /// 不再各自写一遍算术，避免「一处改了别处没改」的同源漂移。
    /// 注意：nil（无载荷）在本处仍按既有语义返回 false（不叠加提示），
    /// 故先做 nil 短路，不直接吃 `StalePolicy` 的「nil → 陈旧」约定。
    var isCachedPayloadStale: Bool {
        guard let updated = store.updatedAt else { return false }
        return StalePolicy.isStale(lastUpdated: updated, now: Date(), threshold: freshnessWindow)
    }

    private let service: WeatherProviding
    private let store: AppGroupStore
    private let locationProvider: LocationProvider
    /// 空气质量第二链路（A2-1，独立域名，与天气链路物理分离）。
    private let airService: AirQualityProviding
    /// 空气质量（A2-1）：**仅存于 VM，不进 WeatherSnapshot/共享容器**
    /// （ARCH-A2 §1.1①，Widget 载荷契约零改动）。nil = 未加载/取数失败/无关数据。
    private(set) var airQuality: AirQuality? = nil
    /// 空气链路的**独立状态**（本轮：失败必须在屏上表现为「该链路失败」，
    /// 而不是整卡静默消失）。失败只写本属性，**绝不触碰 `state`**。
    private(set) var airState: SourceState = .idle

    /// 官方预警第六链路服务（`www.nmc.cn`，免 Key；与天气链路物理分离）。
    private let alarmService: NmcAlarmProviding

    /// 官方预警**第七链路补源**服务（`weather.com.cn`，字段级富化用）。
    ///
    /// ⚠️ **它不是"又一个预警源"**：列表仍由 `alarmService`（NMC）独家负责
    /// （实测两者互不包含，理由见 `OfficialWarningEnrichment` 文件头），
    /// 本服务只负责把 NMC 条目上**缺的那些字段**（防御指南正文等）补上。
    /// 故它**不参与**四态判定，也不影响列表条数。
    private let alarmDetailService: WeatherCnAlarmProviding
    /// 官方预警四态（**直接持有**，不进 `WeatherSnapshot`/共享容器 ——
    /// 预警是**列表**且随时增删，落进快照契约会给小组件带来无谓耦合）。
    ///
    /// ⚠️ 失败**绝不**退化成 `.none`：取数失败 → `.stale(.fetchFailed)`，
    /// 否则用户会在真正有红色预警时看到"无预警"（内容错误，见 `OfficialWarning`）。
    ///
    /// ⚠️ **初值刻意是 `.unavailable` 而非 `.none`**：四态里**没有** `.idle`
    /// （"还没取数"不属于用户能理解的四态之一）。
    /// 但把初值设成 `.none` 就是**谎报"没有预警"** —— 那恰是本链路存在的
    /// 理由所要消灭的缺陷。故初值取 `.unavailable`，并且
    /// `displayedOfficialWarning` 在**首次取数完成前返回 nil**
    /// （卡根本不渲染），从根上避免"未取数就被当成无预警"。
    private(set) var officialWarningState: OfficialWarningState = .unavailable
    /// 官方预警**归属城市** id（跨城串号守卫，与 `ensembleCityID` 同款纪律）。
    private var officialWarningCityID: String? = nil
    /// 官方预警最近一次取数**尝试**时刻（既是新鲜度判据的基准，也让 UI 知道
    /// "已经取过了" —— `nil` 表示**从未取数**，此时不渲染卡片）。
    private var lastOfficialWarningFetchAt: Date? = nil

    /// 集合预报第三链路服务（独立域名 `ensemble-api.open-meteo.com`，独立慢节奏）。
    private let ensembleService: EnsembleProviding
    /// 集合预报（本特性）：**仅存于 VM，不进 WeatherSnapshot / 共享容器**。
    /// nil = 未加载 / 取数失败 / 不归属当前选中城市。
    private(set) var ensemble: EnsembleForecast? = nil
    /// 集合链路的**独立状态**（同 `airState`：失败可见，但不触碰主 `state`）。
    private(set) var ensembleState: SourceState = .idle
    /// `ensemble` 归属的城市 id（跨城串号守卫，见 `displayedEnsemble`）。
    private var ensembleCityID: String? = nil
    /// 最近一次集合取数**尝试**时刻（配额守卫：本调用等价 4.0 次额度）。
    private var lastEnsembleFetchAt: Date? = nil

    /// 雨伞提醒调度器（本地通知副链路；副作用出口，绝不触碰 `state`）。
    /// 权限懒请求 / 开关读写 / 固定 id 替换全部内聚在调度器里（见其文件头）。
    private let reminderScheduler: UmbrellaReminderScheduler

    /// 实时活动管理器（取数成功后推送最新数据进正在进行的活动；仅更新不启动）。
    /// 副作用出口，与主链路隔离：更新失败由管理器自身诊断留痕，绝不触碰 `state`、
    /// 绝不反噬天气刷新（与雨伞提醒副链路同款纪律）。
    private let activityManager: WeatherActivityManager

    // MARK: - 海洋第四源（海浪 + 潮汐，一次请求两样）

    /// 海洋链路服务（`marine-api.open-meteo.com`，免 Key、独立子域名）。
    private let marineService: MarineProviding

    /// 潮汐领域模型（**仅存于 VM**，不进 `WeatherSnapshot`/共享容器 ——
    /// 与 `AirQuality`/`EnsembleForecast` 同纪律，Widget 载荷契约零改动）。
    /// nil = 未加载/ 取数失败 / 该城市无潮汐数据。
    private(set) var tide: TideForecast? = nil

    /// 海洋链路的**独立状态**（同 `airState`：失败可见，但不触碰主 `state`）。
    private(set) var marineState: SourceState = .idle

    /// `tide` 归属的城市 id（跨城串号守卫，同 `ensembleCityID` 纪律）。
    private var tideCityID: String? = nil

    /// 仅当潮汐结果归属当前选中城市时返回（防切城后旧城潮汐串号）。
    ///
    /// ⚠️ 这里**同时**是"内陆城市不显示潮汐卡"的**唯一**闸门：
    /// 内陆坐标由 `MarineEndpoint.requestEligibility` 判据**不联网**、
    /// 服务端即便放行也回**全 null** → `TideForecast.isEffectivelyEmpty == true`
    /// → 本处返回 nil → `TideCard` 根本不渲染（**不是**渲染"暂无潮汐"）。
    var displayedTide: TideForecast? {
        guard let id = directory.selectedID, id == tideCityID else { return nil }
        guard let tide, !tide.isEffectivelyEmpty else { return nil }
        return tide
    }

    /// 仅当集合结果归属当前选中城市时返回（防切城后旧城集合串号，P1-A 纪律平移）。
    var displayedEnsemble: EnsembleForecast? {
        guard let id = directory.selectedID, id == ensembleCityID else { return nil }
        return ensemble
    }

    /// 雨伞提醒调度器（设置页「提醒」区块的开关读写入口；只读透传，
    /// 写路径全部收敛在调度器自身）。
    var reminderSchedulerForSettings: UmbrellaReminderScheduler {
        reminderScheduler
    }

    /// 雷达链路用的坐标（**与本类取数口径逐字一致**的唯一只读出口）。
    ///
    /// 为什么需要这个出口：降水雷达是**独立链路**（App 侧 `RadarCardModel`
    /// 自持状态，不进本 VM），但它的坐标**必须**与主链路同源 —— 否则会出现
    /// "主屏显示杭州的天气、雷达地图却画在北京"这类串号。
    ///
    /// 口径与 `refresh()` 里那段**完全相同**（刻意复制而非抽方法：
    /// `refresh()` 是热路径且带 R-3 回归风险注释，就地保持不动更安全）：
    /// 选中城市为「当前位置」且定位**未**回落到默认 → 用定位新坐标；
    /// 否则用选中城市存储坐标。
    ///
    /// ⚠️ 这里用的是**属性** `location`（`private(set) var LocationInfo`），
    /// **不是** `refresh()` 里的局部常量 `resolved` —— 那个局部量在方法作用域内，
    /// 属性区访问不到（曾误写 `resolved.isFallback` 导致 CI 编译不过，
    /// run 37460108230）。语义等价：`location` 就是 `refresh()` 结束时
    /// `location = resolved` 赋完的值。
    var resolvedCoordinateForRadar: (latitude: Double, longitude: Double) {
        guard let selectedCity = directory.selectedCity else {
            return (location.latitude, location.longitude)
        }
        let useResolved = selectedCity.isCurrentLocation && !location.isFallback
        return useResolved
            ? (location.latitude, location.longitude)
            : (selectedCity.latitude, selectedCity.longitude)
    }

    /// 防止并发重复刷新。
    private var isRefreshing = false

    /// 回到前台时的「新鲜度」阈值：15 分钟内不重复取数。
    private let freshnessWindow: TimeInterval = 15 * 60

    /// 集合取数节奏：3 小时。**独立于 15 分钟主循环**（配额纪律，PRD §4.1）：
    /// 本调用等价 **4.0 次**额度 → 3h ⇒ ≤8 次/日 ⇒ 32 次等价调用/日 ≈ 日预算
    /// （10,000）的 0.32%。集合指引变化缓慢，无需更密；更密只会白烧额度。
    private let ensembleCadence: TimeInterval = 3 * 60 * 60

    /// ⚠️ default 参数在调用方的非隔离上下文求值（Swift 并发模型），
    /// `LocationProvider()` 是 @MainActor 隔离 init，直接作 default 会挂编译
    /// （CI 实测）。故 default 用 nil，真正创建移到 init 体内——init 体内
    /// 已处于 @MainActor 隔离，合法。
    init(service: WeatherProviding = WeatherService(),
         store: AppGroupStore = AppGroupStore(),
         locationProvider: LocationProvider? = nil,
         airService: AirQualityProviding = AirQualityService(),
         ensembleService: EnsembleProviding = EnsembleService(),
         alarmService: NmcAlarmProviding = NmcAlarmService(),
         alarmDetailService: WeatherCnAlarmProviding = WeatherCnAlarmService(),
         marineService: MarineProviding = MarineService(),
         reminderScheduler: UmbrellaReminderScheduler? = nil,
         activityManager: WeatherActivityManager? = nil) {
        self.service = service
        self.store = store
        self.locationProvider = locationProvider ?? LocationProvider()
        self.airService = airService
        self.ensembleService = ensembleService
        // ⚠️ `MarineService` 是普通 actor（非 @MainActor 隔离 init），
        // 故可作 default 参数直接求值（同 `airService` / `ensembleService`）。
        self.marineService = marineService
        // ⚠️ `NmcAlarmService` 是普通 actor（非 @MainActor 隔离 init），
        // 故可作 default 参数直接求值（同 `airService` / `ensembleService`）。
        self.alarmService = alarmService
        // ⚠️ 同 `alarmService`：`WeatherCnAlarmService` 是普通 actor
        // （非 @MainActor 隔离 init），故可作 default 参数直接求值。
        self.alarmDetailService = alarmDetailService
        // ⚠️ 同 LocationProvider：@MainActor 隔离 init 不能作 default 参数
        //（default 在调用方非隔离上下文求值），故 default 用 nil、体内创建。
        self.reminderScheduler = reminderScheduler ?? UmbrellaReminderScheduler()
        // ⚠️ 同款陷阱：WeatherActivityManager 也是 @MainActor 隔离 init，
        // default 用 nil、体内创建（否则 default 参数在非隔离上下文求值会挂编译）。
        self.activityManager = activityManager ?? WeatherActivityManager()

        // ── F-B：载入城市目录（AC-B1 / F-B-1）────────────────────────────
        // 三分支裁定（F-B 核验后补）：
        //   .loaded  → 直接采用（selectedID 坏值由 CityDirectory 回退第一项，不落盘覆盖）；
        //   .missing → 键缺失（首次启动）→ 初始目录 [北京] + 选中北京，并**立即落盘**
        //              （写入的是合法初始结构，不违反"不清数据"纪律）；
        //   .corrupt → 坏 JSON → 仅内存回退初始目录，**绝不落盘覆盖**（字节保全 /
        //              防误伤 / 纪律一致），打日志便于排查，留待用户显式操作时修正。
        switch store.loadCities() {
        case .loaded(let storedCities):
            directory = CityDirectory(cities: storedCities, selectedID: store.selectedCityID)
        case .missing:
            directory = CityDirectory.initial()
            do {
                try store.saveCities(directory.cities)
            } catch {
                print("[WeatherViewModel] 初始化城市列表写入失败：\(error)")
            }
        case .corrupt:
            print("[WeatherViewModel] 城市列表 JSON 损坏：本次启动使用内存初始目录，不覆盖既有数据")
            directory = CityDirectory.initial()
        }

        // 冷启动预填缓存，避免无网络时白屏（原有逻辑保留）。
        if let cached = store.loadSnapshot() {
            self.state = .loaded(cached)
            self.location = cached.location
            // 同步给实时活动管理器缓存：即使冷启动离线立即打开开关，也有真实数据可展示。
            if let selectedCity = directory.selectedCity {
                self.activityManager.cacheLatest(snapshot: cached, city: selectedCity)
            }
            // 会话缓存冷启动为空（AC-B16：不做跨启动持久化），此处不填充。
        }
    }

    // MARK: - 定位刷新流（refresh）

    /// 冷启动 / 下拉刷新：定位 → upsert 目录 → 按选中城市取数 → 落盘 → 刷新 Widget。
    func refresh() async {
        guard !isRefreshing else { return }
        isRefreshing = true
        defer { isRefreshing = false }

        // 仅在「确实没有任何可展示内容」时才切回 loading。
        // state 为 .loaded 或缓存非空时都必须保留当前内容，否则下拉刷新会先闪一下
        // loading（缓存瞬间消失），违反 PRD P0-10 AC④「失败时仍展示最后一次缓存」。
        let hasDisplayableContent: Bool
        switch state {
        case .loaded:
            hasDisplayableContent = true
        case .failed(let cached, _):
            hasDisplayableContent = cached != nil
        case .loading:
            hasDisplayableContent = false
        }
        if !hasDisplayableContent {
            state = .loading
        }

        let resolved = await locationProvider.requestLocation()
        location = resolved
        // 本轮：定位权限被拒 / 受限不再静默（未作答 / 单次失败仍静默回落默认城市，不打扰用户）。
        // 裁定与文案都在 Core 纯逻辑里（可单测），这里只做投影。
        locationNotice = FaultDomain.classify(locationOutcome: locationProvider.lastOutcome)
            .map { FaultDomain.message(for: $0) }

        // ── F-B（AC-B3）：定位真实成功才 upsert"当前位置"；被拒/失败/超时 → no-op ──
        if !resolved.isFallback {
            if directory.upsertCurrentLocation(resolved) {
                saveCitiesQuietly()
            }
        }

        // upsert 可能改变选中项 id（"当前位置"项坐标更新 → 规范化 id 变化），重新取。
        guard let selectedCity = directory.selectedCity else { return }

        // ── F-B（§3.2③）：取数坐标。
        // 选中城市为"当前位置"且定位成功 → 用 resolved 新坐标（upsert 已同步，
        // 此处显式取 resolved 作双保险）；否则用选中城市存储坐标。
        let useResolved = selectedCity.isCurrentLocation && !resolved.isFallback
        let latitude = useResolved ? resolved.latitude : selectedCity.latitude
        let longitude = useResolved ? resolved.longitude : selectedCity.longitude

        do {
            // 诊断：主天气链路上报 —— 尝试在请求前打点，成败在各自分支打点（纯追加，
            // 不改失败隔离；记录器绝不向本方法抛错）。
            await LinkHealthRecorder.shared.recordAttempt(.forecast, at: Date())
            var snapshot = try await service.fetch(latitude: latitude,
                                                   longitude: longitude)
            await LinkHealthRecorder.shared.recordSuccess(.forecast, at: Date())
            // 设置页「多源管理 › 今日用量」计数（`SourceHealthTracker`，与 `LinkHealthRecorder`
            // 是**两套账**：后者只管链路成败、不持久化、不计数）。
            // ⚠️ 只在**取数成功后**自增，失败绝不加（否则数字虚高）。
            await SourceHealthTracker.shared.recordSuccess(.openMeteoForecast, at: Date())
            // ── R-3（最高回归风险，改造即必踩）────────────────────────────
            // 快照 location 的覆盖源 = **选中城市**（selectedCity.locationInfo），
            // 不是定位结果。若沿用旧行为"用定位结果覆盖"，用户切到"杭州"后
            // 主屏与小组件 header 仍会显示"当前位置/北京"（静态检查抓不到，
            // 要等真机 F-B-7/F-B-11 才暴露）。
            snapshot.location = selectedCity.locationInfo

            // AC-B16：会话内记忆该城市最近一次已知温度。
            snapshotsByCity[selectedCity.id] = snapshot

            // D-4（Widget 时区补齐）：把选中城市的 IANA 时区随快照写入共享载荷，
            // Widget 才能在异地城市按当地时区渲染时刻（缺省 → Widget 回退设备时区）。
            let payload = SharedWeatherPayload(snapshot: snapshot, updatedAt: Date(),
                                               timeZoneIdentifier: selectedCity.timeZoneIdentifier)
            do {
                try store.save(payload)
                // 本轮：写入恢复正常 → 清除既有共享容器故障提示（自愈，避免陈旧告警挂屏）。
                storageIssue = nil

                // 落盘成功但共享容器不可用 = 小组件永远读不到，且系统不会报任何错，
                // 是自签名/重签名环节最常见的坑，这里主动提示。
                if !AppGroupStore.isSharedContainerAvailable {
                    print("[WeatherViewModel] 警告：App Group 容器不可用（\(AppGroup.identifier)），"
                          + "小组件将读不到数据。请确认两个 target 的 entitlements 均含该 group，"
                          + "且重签名时保留了 com.apple.security.application-groups。")
                }
            } catch {
                // 写失败不再静默（本轮）：投影到 `storageIssue`，主屏据此提示「小组件可能读不到数据」。
                // 失败域裁定与文案仍在 Core 纯逻辑（FaultDomain），这里只做投影。
                storageIssue = Self.message(for: WeatherError.appGroup(error.localizedDescription))
            }

            WidgetCenter.shared.reloadAllTimelines()
            // A2-1：天气链路成功后顺序触发空气第二链路（独立 Task，失败绝不反噬天气）。
            // 触发时机在落盘之后（ARCH-A2 §2.3），便于失败隔离测试断言顺序性。
            let airCity = selectedCity
            Task { await loadAir(for: airCity) }
            // 集合第三链路（独立 Task；内部自带 3h 慢节奏守卫，不随 15min 主循环刷新）。
            let ensembleCity = selectedCity
            Task { await loadEnsemble(for: ensembleCity) }
            // 官方预警第六链路（独立 Task；失败绝不反噬天气，且失败在屏上可见为 .stale）。
            let alarmCity = selectedCity
            Task { await loadOfficialWarnings(for: alarmCity) }
            // 海洋第四源（海浪 + 潮汐，一次请求两样；内陆城市判据不通过则不联网）。
            let marineCity = selectedCity
            Task { await loadMarine(for: marineCity) }
            // 雨伞提醒副链路（本地通知；纯副作用，绝不触碰 state，失败静默降级）。
            scheduleUmbrellaReminderIfNeeded(for: snapshot, city: selectedCity)
            // 过期丢弃（P1-A）：刷新期间用户若切换城市，当前结果已非选中城市，丢弃不应用，
            // 避免把旧城市的快照覆盖到新选中的界面。
            guard directory.selectedID == selectedCity.id else { return }
            state = .loaded(snapshot)
            // 取数成功 → 把真实数据推进正在进行的实时活动（仅更新，不启动）。
            // 放在 selectedID 校验之后：只推送「选中城市」的最新数据，不把过期旧城结果塞进活动。
            await pushLiveActivity(for: snapshot, city: selectedCity)
        } catch {
            await LinkHealthRecorder.shared.recordFailure(.forecast, at: Date(),
                                                          message: Self.message(for: error))
            let cached = store.loadSnapshot()
            state = .failed(cached: cached, message: Self.message(for: error))
        }
    }

    // MARK: - 城市动作（F-B 新增）

    /// 切换选中城市（AC-B12 / F-B-7）。
    /// 立即落盘选中 id，**保留当前展示内容（禁全屏 loading）**；
    /// 取数失败 → 回退选中 id（防 header 与数据错位）并置 .failed。
    /// - Parameter id: 目标城市 id。
    func select(_ id: String) async {
        // 注意：不在此处用 `isRefreshing` 门闩拦截（P1-A 修复）——即便有刷新在途也应
        // 立即响应用户切城，过期结果由 fetchAndApply / refresh 内的 selectedID 校验丢弃。
        guard let previousID = directory.selectedID else { return }
        guard directory.select(id), let city = directory.selectedCity else { return }

        isRefreshing = true
        defer { isRefreshing = false }

        saveSelectedCityIDQuietly()
        await fetchAndApply(for: city, fallbackID: previousID)
    }

    /// 添加搜索结果并选中（AC-B5 / AC-B8）。去重判定由 CityDirectory.add 裁定。
    /// - Parameter city: 搜索结果构造的城市。
    func addAndSelect(_ city: City) async {
        // 同上（P1-A 修复）：不拦截用户操作，过期结果由 fetchAndApply 内 selectedID 校验丢弃。
        let previousID = directory.selectedID

        let added = directory.add(city)
        if added {
            saveCitiesQuietly()
        }
        guard let selected = directory.selectedCity else { return }

        isRefreshing = true
        defer { isRefreshing = false }

        saveSelectedCityIDQuietly()
        await fetchAndApply(for: selected, fallbackID: previousID)
    }

    /// 删除城市（AC-B10 / AC-B11 / F-B-9）。
    /// "至少保留一个城市"由 CityDirectory.remove 裁定（no-op 返回 false）；
    /// 删除当前选中 → 目录自动回退选中 → 立即对回退后的选中城市取数 + 落盘 + reload。
    /// - Parameter id: 要删除的城市 id。
    func remove(_ id: String) async {
        // 同上（P1-A 修复）：不拦截用户操作，过期结果由 fetchAndApply 内 selectedID 校验丢弃。
        let wasSelected = (directory.selectedID == id)
        guard directory.remove(id) else { return }

        saveCitiesQuietly()
        guard wasSelected, let newSelected = directory.selectedCity else { return }

        saveSelectedCityIDQuietly()

        isRefreshing = true
        defer { isRefreshing = false }
        await fetchAndApply(for: newSelected, fallbackID: nil)
    }

    /// 展示序拖动（A2-6 星标置顶后的唯一入口，D-1 连带修复）。
    /// `.onMove` 给出的 offsets/toOffset 是 **`displayCities` 展示序**，
    /// 由 `CityDirectory.moveDisplay` 按 id 解析后落到存储序，避免置顶后错位。
    /// - Parameters:
    ///   - fromOffsets: 展示序中被拖动行原索引集。
    ///   - toOffset: 展示序中的目标偏移。
    func moveDisplayedCities(fromOffsets: IndexSet, toOffset: Int) {
        directory.moveDisplay(fromOffsets: fromOffsets, toOffset: toOffset)
        saveCitiesQuietly()
    }

    /// 切换城市收藏星标（A2-6）：显式用户操作 → 立即落盘（PRD §3.4）。
    /// 展示置顶由 `CityDirectory.displayCities` 读取时派生，此处不改写数组顺序。
    /// - Parameter id: 目标城市 id。
    func toggleFavorite(_ id: String) {
        directory.toggleFavorite(id)
        saveCitiesQuietly()
    }

    // MARK: - 回到前台节流

    /// 回到前台：仅当缓存过期时才刷新（原有逻辑不变）。
    func refreshIfNeeded() async {
        if let updated = store.updatedAt, Date().timeIntervalSince(updated) < freshnessWindow {
            return
        }
        await refresh()
    }

    /// 消费 Widget 强刷标志位并强制刷新（A1-7）。
    /// 由 `ZhishengWeatherApp` 在 scenePhase `.active` 时优先调用：有标志位则绕过
    /// `refreshIfNeeded` 的新鲜度节流强制刷新；无则交由 `refreshIfNeeded` 节流。
    /// - Returns: 是否确有强刷请求并已（强制）触发；false 表示无待办，调用方转 `refreshIfNeeded`。
    func consumePendingForceRefreshAndRefresh() async -> Bool {
        guard store.consumePendingForceRefresh() else { return false }
        // 显式用户意图（点 Widget 刷新按钮）：即便有刷新在途也强制重新取数。
        // 先清门闩，确保 refresh() 不被自身的 isRefreshing 去重拦截；
        // 过期结果由 refresh() 内的 selectedID 校验丢弃。
        isRefreshing = false
        await refresh()
        return true
    }

    // MARK: - Private

    /// 取数 → 覆盖 location（R-3：覆盖源 = 城市信息）→ 会话缓存 → 落盘 → reload → 更新 state。
    /// select / addAndSelect / remove 共用；失败时回退 `fallbackID` 并置 .failed（不切 loading）。
    /// - Parameters:
    ///   - city: 取数目标城市。
    ///   - fallbackID: 失败时回退到的选中城市 id；nil 表示不回退（如删除路径的自动回退已完成）。
    private func fetchAndApply(for city: City, fallbackID: String?) async {
        do {
            // 诊断：主天气链路上报（与 refresh 路径同一链路；纯追加）。
            await LinkHealthRecorder.shared.recordAttempt(.forecast, at: Date())
            var snapshot = try await service.fetch(latitude: city.latitude,
                                                   longitude: city.longitude)
            await LinkHealthRecorder.shared.recordSuccess(.forecast, at: Date())
            // 同refresh 路径：主源用量计数（失败不加）。
            await SourceHealthTracker.shared.recordSuccess(.openMeteoForecast, at: Date())
            // R-3：覆盖源 = 选中城市（与 refresh 路径同一覆盖点，ARCH-FB §3.2）。
            snapshot.location = city.locationInfo

            snapshotsByCity[city.id] = snapshot

            // D-4（Widget 时区补齐）：写入目标城市的 IANA 时区（同 refresh 路径）。
            let payload = SharedWeatherPayload(snapshot: snapshot, updatedAt: Date(),
                                               timeZoneIdentifier: city.timeZoneIdentifier)
            do {
                try store.save(payload)
                // 本轮：写入恢复正常 → 自愈清除共享容器故障提示（同 refresh 路径）。
                storageIssue = nil
                if !AppGroupStore.isSharedContainerAvailable {
                    print("[WeatherViewModel] 警告：App Group 容器不可用（\(AppGroup.identifier)），"
                          + "小组件将读不到数据。")
                }
            } catch {
                // 写失败不再静默（本轮）：同 refresh 路径，投影到 `storageIssue`。
                storageIssue = Self.message(for: WeatherError.appGroup(error.localizedDescription))
            }

            WidgetCenter.shared.reloadAllTimelines()
            // A2-1：天气链路成功后触发空气第二链路（独立 Task，失败绝不反噬天气）。
            let airCity = city
            Task { await loadAir(for: airCity) }
            // 集合第三链路（独立 Task；3h 慢节奏守卫 + 跨城守卫见 loadEnsemble）。
            let ensembleCity = city
            Task { await loadEnsemble(for: ensembleCity) }
            // 官方预警第六链路（独立 Task；同 loadAir 的失败隔离与跨城守卫）。
            let alarmCity = city
            Task { await loadOfficialWarnings(for: alarmCity) }
            // 海洋第四源（独立 Task；同 loadAir 的失败隔离与跨城守卫）。
            let marineCity = city
            Task { await loadMarine(for: marineCity) }
            // 过期丢弃（P1-A）：取数期间用户若又切换城市，仅当选中项仍是本次目标城市才应用，
            // 否则丢弃，交由对应的 select/addAndSelect/remove 取数流程修正界面。
            guard directory.selectedID == city.id else { return }
            state = .loaded(snapshot)
            // 取数成功 → 把真实数据推进正在进行的实时活动（仅更新，不启动）。
            await pushLiveActivity(for: snapshot, city: city)
        } catch {
            await LinkHealthRecorder.shared.recordFailure(.forecast, at: Date(),
                                                          message: Self.message(for: error))
            // 切换失败：回退选中 id，避免 header 与数据错位（F-B-7）。
            if let fallbackID {
                directory.select(fallbackID)
                saveSelectedCityIDQuietly()
            }
            let cached = store.loadSnapshot()
            state = .failed(cached: cached, message: Self.message(for: error))
        }
    }

    // MARK: - 雨伞提醒副链路（本地通知）

    /// 依快照的短时降水序列调度（或替换）雨伞提醒。
    ///
    /// 失败隔离纪律（ARCH §3.2 同款）：本地通知是**副产物**，本方法**绝不**读写
    /// `state` / `airQuality` / `ensemble`，内部全部静默降级（调度器吞错仅打印）。
    /// 触发时机与 loadAir / loadEnsemble 一致：主链路成功落盘之后。
    ///
    /// 时刻口径：文案起始时刻按**选中城市时区**渲染（D-4，复用 WeatherTimeFormatter
    /// 的格式器缓存，不新建第二套格式器）——与短时降水卡的口径完全一致。
    ///
    /// - Parameters:
    ///   - snapshot: 主链路刚取回的快照（含 minutely15，可 nil）。
    ///   - city: 本次取数目标城市（文案时区来源）。
    private func scheduleUmbrellaReminderIfNeeded(for snapshot: WeatherSnapshot,
                                                  city: City) {
        let timeZone = WeatherTimeFormatter.timeZone(for: city)
        let now = Date()
        let decision = UmbrellaReminderEngine.decide(
            minutely15: snapshot.minutely15,
            now: now,
            timeText: { date in
                WeatherTimeFormatter.string(from: date, format: "HH:mm", timeZone: timeZone)
            }
        )
        let onsetDelay = decision.onset.map { $0.timeIntervalSince(now) } ?? 0
        // 独立 Task：调度含权限申请（可能挂起），绝不阻塞主刷新流收尾。
        Task { await reminderScheduler.scheduleIfDecided(decision, onsetDelay: onsetDelay) }
    }

    // MARK: - 实时活动副链路（取数成功 → 更新）

    /// 取数成功后把最新真实数据推进入正在进行的实时活动（**仅更新，不启动**）。
    ///
    /// 失败隔离纪律（与伞提醒/空气/集合同款）：实时活动是**副产物**，本方法**绝不**
    /// 读写 `state` / `airQuality` / `ensemble`，内部全部静默降级（失败由管理器诊断留痕）。
    /// 只在用户已开启实时活动时才尝试（`isEnabled` 短路）：开关关着自然没有活动，
    /// 不必每轮取数都去撞一次「尚未启动」的短句，也避免无谓的诊断留痕。
    ///
    /// - Parameters:
    ///   - snapshot: 主链路刚取回的快照（温度/天气码/更新时刻来源）。
    ///   - city: 本次取数目标城市（城市名 + 时区来源）。
    private func pushLiveActivity(for snapshot: WeatherSnapshot, city: City) async {
        // 无条件先缓存真实天气：保证用户稍后在设置页打开开关时立刻就有 4/4 真实数据，
        // 彻底根治「开启实时活动后一直显示 — / 暂无数据」的问题。
        activityManager.cacheLatest(snapshot: snapshot, city: city)
        guard activityManager.isEnabled else { return }
        await activityManager.update(from: snapshot, city: city)
    }

    // MARK: - 空气质量第二链路（A2-1）

    /// 拉取空气质量（独立 Task，R5 隔离）：
    /// 失败只置 `airQuality = nil`，**绝不触碰 `state`**（天气主屏不受空气 API 影响）；
    /// 成功赋值前以 `selectedID` 守门，丢弃滞后于切城的过期结果（P1-A 纪律平移）。
    private func loadAir(for city: City) async {
        // 诊断：空气链路上报（纯追加；成功在 fetch 后、失败在本 catch 内打点）。
        await LinkHealthRecorder.shared.recordAttempt(.airQuality, at: Date())
        do {
            let aq = try await airService.fetch(latitude: city.latitude,
                                                longitude: city.longitude)
            await LinkHealthRecorder.shared.recordSuccess(.airQuality, at: Date())
            // 空气源用量计数（设置页「今日用量」；失败不加）。
            await SourceHealthTracker.shared.recordSuccess(.openMeteoAirQuality, at: Date())
            guard directory.selectedID == city.id else { return }
            airQuality = aq
            airState = .loaded
        } catch {
            // 空气失败 = 无空气卡，天气 state 不动（AC-A2-4 / R-A2-1）。
            await LinkHealthRecorder.shared.recordFailure(.airQuality, at: Date(),
                                                          message: error.localizedDescription)
            airQuality = nil
            // 本轮：失败在屏上**可见**（该链路自己的降级位），文案取自 FaultDomain 单一真源。
            airState = .failed(Self.message(for: error))
        }
    }

    // MARK: - 海洋第四源（海浪 + 潮汐，一次请求两样）

    /// 拉取海洋要素（独立 Task，R5 失败隔离，形状照 `loadAir`）。
    ///
    /// ⚠️ **绝不触碰 `state`**：海洋链路挂掉不影响天气主屏。
    /// ⚠️ **一次请求两样**：海浪（`current`）与潮汐（`minutely_15`）在**同一响应体**里
    ///   （实测），故**不**开第二条链路 —— 那会多烧一次配额。
    /// ⚠️ **内陆城市不联网**：`MarineEndpoint.requestEligibility` 判据不通过时
    ///   service 直接回空（不抛错），`tide` 落`TideForecast.empty`
    ///   → `displayedTide` 返回 nil → **潮汐卡根本不渲染**
    ///   （**不是**渲染"暂无潮汐"，那会让内陆用户以为数据缺失）。
    ///
    /// - Parameter city: 本次取数目标城市。
    private func loadMarine(for city: City) async {
        do {
let result = try await marineService.fetch(latitude: city.latitude,
                longitude: city.longitude)
            // 海洋源用量计数。
            // ⚠️ **计数点在跨城守卫之前**（有意）：`fetch` 成功即计数，与结果
            // 是否会被丢弃无关 —— 请求确实发出去了。只有 throw（真失败）才不加。
            // ⚠️ 内陆城市 service **不联网**直接回空（`requestEligibility` 判据），
            // 那条路径也走这里，故它会计数 —— 这是**如实**的：service 被调用了一次。
            await SourceHealthTracker.shared.recordSuccess(.marineForecast, at: Date())
            // 跨城守卫：丢弃滞后于切城的过期结果（P1-A 纪律平移，同 loadAir）。
            guard directory.selectedID == city.id else { return }
            // ⚠️ 海浪（`result.wave`）本轮**不接UI**：既有 marine 链路从未接进主屏
            //   （实测全仓无`WaveCard`），本轮只把潮汐落地。仍保留 wave 槽位，
            //   以免将来接海浪卡时再改一次 service 签名。
            tide = result.tide
            marineState = .loaded
            tideCityID = city.id
        } catch {
            // 海洋失败 = 无潮汐卡，天气 state 不动（R5隔离）。
            tide = nil
            marineState = .failed(Self.message(for: error))
        }
    }

    // MARK: - 官方预警链路（第六源 · 中国气象局 NMC）

    /// 拉取官方预警（独立 Task，R5 失败隔离，照 `loadAir` 形状）。
    ///
    /// ⚠️ **绝不触碰 `state`**：预警链路挂掉不影响天气主屏。
    /// ⚠️ **失败不静默**：catch 里置 `.stale(.fetchFailed)`，
    /// **绝不**置 `.none`（那会把"取不到"说成"没有预警"）。
    /// - Parameter city: 本次取数目标城市（提供市名做筛选 + 时区解析发布时间）。
    private func loadOfficialWarnings(for city: City) async {
        lastOfficialWarningFetchAt = Date()
        do {
            let timeZone = WeatherTimeFormatter.timeZone(for: city)
            // 一次拉**全国**列表（实测当日 161 条 ≈ 45 KB，免 Key），
            // 筛选在本地做 —— 免得为每个城市各发一次请求。
            let all = try await alarmService.fetchAllWarnings(timeZone: timeZone)
            // 官方预警源用量计数（列表端点成功即计数）。
            // ⚠️ 计数点在跨城守卫与 `enrich` 之前：请求成功就计数，
            // 后续的本地筛选 / 正文补源失败都不影响「这次请求成功了」这个事实。
            await SourceHealthTracker.shared.recordSuccess(.nmcAlarm, at: Date())
            let matched = NmcAlarmMapper.warnings(in: all,
                                                  matchingCityName: city.name,
                                                  cityCode: nil)
            // 第七源字段级补源（实测接线：此前`enrich` 无生产调用方，
            // 正文永远拿不到 —— 故在此接入）。
            // ⚠️ **补源失败绝不改变四态**：列表来自 NMC 且已取数成功，
            // 正文取不到只是"这条少了防御指南"，**不是**"预警数据不可信"。
            // 若把补源失败并进下面的 catch，会把真实存在的预警画成
            // 「预警数据获取失败」—— 那是**内容错误**（用户会以为没有预警）。
            // 故补源单独 try，失败即"字段保持 nil"，由 UI 如实说明。
            let enriched = await enrichOfficialWarnings(matched, timeZone: timeZone)
            // 跨城串号守卫（P1-A纪律平移）：切城中返回的旧结果直接丢弃。
            guard directory.selectedID == city.id else { return }
            officialWarningCityID = city.id
            officialWarningState = OfficialWarningState.resolve(items: enriched,
                                                                latestIssuedAt: enriched
                                                                    .compactMap(\.issuedAt)
                                                                    .max(),
                                                                now: Date())
        } catch {
            guard directory.selectedID == city.id else { return }
            officialWarningCityID = city.id
            // ⚠️ 文案取自 FaultDomain 单一真源（同loadAir）。
            officialWarningState = .stale(reason: .fetchFailed(Self.message(for: error)))
        }
    }

    /// 第七源字段级补源（**绝不抛错、绝不丢条目**）。
    ///
    /// - Parameters:
    ///   - items: NMC 已按城市筛出的条目（通常 0~ 数条）。
    ///   - timeZone: 发布地时区（注入给秒级发布时间解析用）。
    /// - Returns: 补源后的条目；**任何失败都原样返回入参**。
    ///
    /// ## 为什么整体`try?` 而不是让错误上抛
    /// 实测该通道**限频严**（详情端点串行 + 间隔，见 `WeatherCnAlarmProviding`），
    /// 失败是**预期内**的常态而非异常。而列表条目来自 NMC 且**已取数成功** ——
    /// 正文取不到只意味着"这条少了防御指南"，把它升级成"预警数据不可信"
    /// 会让用户以为没有预警，那是**内容错误**。故：失败 = 字段保持 nil。
    ///
    /// ## 为什么空列表直接返回（不发请求）
    /// `fetchDetails` 对空数组已保证"不发任何请求"；这里提前返回是为了
    /// 连actor 调用都不发生——本城市无预警时不该有任何网络开销。
    private func enrichOfficialWarnings(_ items: [OfficialWarningItem],
                                        timeZone: TimeZone?) async -> [OfficialWarningItem] {
        guard !items.isEmpty else { return items }
        // 只对**本城市命中的条目**取详情：实测详情端点限频严，
        // 对全国 137 条全量拉取不可行（这也正是该服务只接受点名列表的原因）。
        let alertIDs = items.map(\.id)
        guard let details = try? await alarmDetailService.fetchDetails(forAlertIDs: alertIDs),
              !details.isEmpty else { return items }
        return OfficialWarningEnrichment.enrich(items, with: details, timeZone: timeZone)
    }

    /// 官方预警状态（**仅当已取过数且归属当前选中城市时**返回，否则 nil）。
    ///
    /// - Returns: nil = **从未取数**（卡片不渲染）或归属别的城市。
    ///   刻意用 nil 表达"还没取数"而不是 `.none` —— 后者会被读成"没有预警"。
    var displayedOfficialWarning: OfficialWarningState? {
        guard lastOfficialWarningFetchAt != nil,
              let id = directory.selectedID,
              id == officialWarningCityID else { return nil }
        return officialWarningState
    }

    // MARK: - 集合预报第三链路（Ensemble，额度 4.0倍）

    /// 拉取集合预报（独立 Task，R5 隔离 + 配额守卫）：
    ///  - **慢节奏**：同一城市 3 小时内不重复取数（`ensembleCadence`）——本调用等价
    ///    4.0 次额度，**绝不随 15 分钟主循环刷新**（PRD §4.1）；
    ///  - **跨城守卫**：切城时立即清空旧值并改写归属 id，避免旧城集合串号到新城界面；
    ///  - **失败隔离**：失败只置 `ensemble = nil`，**绝不触碰 `state`**；
    ///  - **过期丢弃**：成功赋值前以 `selectedID` 守门（P1-A 纪律平移）。
    /// - Parameter city: 取数目标城市。
    private func loadEnsemble(for city: City) async {
        // 慢节奏守卫：同城且未到 3h，直接跳过（不发起 4.0 倍请求）。
        if ensembleCityID == city.id,
           let last = lastEnsembleFetchAt,
           Date().timeIntervalSince(last) < ensembleCadence {
            return
        }
        // 切城：清空旧城集合，避免旧数据在新城界面短暂展示（归属 id 立即改写）。
        if ensembleCityID != city.id {
            ensemble = nil
        }
        // 成败均先打点，避免失败时在 15min 主循环里高频重试 4.0 倍端点（配额纪律）。
        ensembleCityID = city.id
        lastEnsembleFetchAt = Date()

        // 诊断：集合链路上报（慢节奏守卫**跳过**时不计为一次尝试）。
        await LinkHealthRecorder.shared.recordAttempt(.ensemble, at: Date())
        do {
            let forecast = try await ensembleService.fetch(latitude: city.latitude,
                                                           longitude: city.longitude)
            await LinkHealthRecorder.shared.recordSuccess(.ensemble, at: Date())
            guard directory.selectedID == city.id else { return }
            ensemble = forecast
            ensembleState = .loaded
        } catch {
            // 集合失败 = 无集合区块，天气 state 不动（隔离纪律）。
            await LinkHealthRecorder.shared.recordFailure(.ensemble, at: Date(),
                                                          message: error.localizedDescription)
            ensemble = nil
            // 本轮：失败在屏上**可见**（该链路自己的降级位），文案取自 FaultDomain 单一真源。
            ensembleState = .failed(Self.message(for: error))
        }
    }

    /// 静默写城市列表（失败仅打印，不打断流程）。
    private func saveCitiesQuietly() {
        do {
            try store.saveCities(directory.cities)
        } catch {
            print("[WeatherViewModel] 写入城市列表失败：\(error)")
        }
    }

    /// 静默写选中城市 id（失败仅打印，不打断流程）。
    private func saveSelectedCityIDQuietly() {
        guard let id = directory.selectedID else { return }
        do {
            try store.saveSelectedCityID(id)
        } catch {
            print("[WeatherViewModel] 写入选中城市失败：\(error)")
        }
    }

    /// 错误 → 面向用户的文案（**唯一入口**）。
    ///
    /// 本轮（可诊断性修复）把分类与文案全部下沉到 Core 纯逻辑
    /// （`FaultDomain.classify` + `FaultDomain.message(for:)`）：视图 / VM 不再
    /// 各自拼错误句子，避免再次出现「一处改了、别处没改」的同源漂移。
    /// - Parameter error: 任意取数错误。
    /// - Returns: 按故障域给出的可操作中文短句。
    private static func message(for error: Error) -> String {
        FaultDomain.message(for: FaultDomain.classify(error))
    }
}
