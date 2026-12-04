//
//  RpmSmoothConfig.swift
//  转速平滑与预测的配置（用户可调）
//
//  背景：
//    OBD 转速平均 0.8 秒才来一个新点，中间靠「预测式补间」让画面连续。
//    但不同人喜好不同：
//      · 有人喜欢有惯性感（平滑度高、外推强）
//      · 有人喜欢即时响应（平滑度低、不预测）
//
//  所以把两个核心参数开放出来：
//
//    smoothness    平滑度（0.10 ~ 0.80）
//                  越大追得越快越跟脚，但可能抖
//                  越小越柔和，但可能「拖」
//
//    extrapolation 预测时长（0 ~ 1.5 秒）
//                  0 = 不预测，只追真实值（最准但最卡）
//                  1.2 = 默认，外推 1.2 秒（流畅但有轻微超前）
//

import Foundation
import Combine

struct RpmSmoothConfig: Codable, Equatable {

    /// 平滑度：每帧追赶比例
    ///
    ///   0.15 很柔（约 0.28 秒到 90%）
    ///   0.30 默认（约 0.08 秒）
    ///   0.60 很跟脚（约 0.03 秒）
    var smoothness: Double = 0.30

    /// 预测时长（秒）
    ///
    ///   0    不预测
    ///   0.5  保守
    ///   1.2  默认
    ///   1.5  激进
    var extrapolation: Double = 1.2

    static let `default` = RpmSmoothConfig()

    /// 平滑度描述
    var smoothnessLabel: String {
        if smoothness < 0.2 { return "柔和" }
        if smoothness < 0.4 { return "标准" }
        if smoothness < 0.55 { return "跟脚" }
        return "极跟脚"
    }

    /// 预测描述
    var extrapolationLabel: String {
        if extrapolation <= 0.01 { return "关闭" }
        if extrapolation < 0.7 { return "保守" }
        if extrapolation < 1.35 { return "标准" }
        return "激进"
    }

    // MARK: - 存取

    private static let key = "rpmSmoothConfig"

    static func load() -> RpmSmoothConfig {
        guard let data = UserDefaults.standard.data(forKey: key),
              let v = try? JSONDecoder().decode(RpmSmoothConfig.self, from: data) else {
            return .default
        }
        return v
    }

    static func save(_ v: RpmSmoothConfig) {
        guard let data = try? JSONEncoder().encode(v) else { return }
        UserDefaults.standard.set(data, forKey: key)
    }
}

/// 全局访问点
final class RpmSmoothStore: ObservableObject {
    static let shared = RpmSmoothStore()

    @Published var config: RpmSmoothConfig {
        didSet {
            RpmSmoothConfig.save(config)
        }
    }

    private init() {
        config = RpmSmoothConfig.load()
    }
}
