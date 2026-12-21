//
//  OfflineNmcAlarmStub.swift
//  ZhishengWeatherTests
//
//  供单元测试注入的离线官方预警桩：立即返回空列表，绝不向 `www.nmc.cn` 发起真实网络请求。
//

import Foundation
@testable import ZhishengWeather

struct OfflineNmcAlarmStub: NmcAlarmProviding {
    func fetchAllWarnings(timeZone: TimeZone?) async throws -> [OfficialWarningItem] {
        []
    }
}
