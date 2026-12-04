//
//  RpmSmoother.swift
//  转速平滑器（预测式）
//
//  为什么单独做一个 ObservableObject：
//    smoothRpm 之前放在 SportDashView 的 @State 里，
//    每帧变化都会让整个仪表 body 重绘。body 里有几十个视图，
//    60Hz 下 SwiftUI 来不及布局，表现为转速条「一顿一顿」。
//
//    拆成独立对象后，只有真正读 value 的视图（数字、转速条）会刷新。
//
//  ⭐ 预测式补间（本次新增）：
//
//    OBD 转速平均 0.8 秒才来一个新点。如果只是「线性追向目标」，
//    看起来就是「慢慢挪 → 突然跳 → 慢慢挪」，仍然卡。
//
//    改进：记录相邻数据点的变化率（rpm/秒），在等新点的时间里
//    按这个趋势继续外推，让画面保持匀速运动，新点到了再校正。
//
//    例：
//      t=0.0  数据 3000         ← 锚点
//      t=0.3  外推 → 3150       （还没收到新点）
//      t=0.6  外推 → 3300
//      t=0.8  数据 3400         ← 真实点到了，重设锚点
//      t=1.1  外推 → 3450
//
//    这样运动是连续的，而不是「等 → 跳」。
//

import Foundation
import Combine

final class RpmSmoother: ObservableObject {

    /// 当前显示的转速
    @Published private(set) var value: Double = 0

    /// 平滑定时器（外部启动/停止）
    var timer: Timer?

    // MARK: - 配置

    /// 配置（每次都从 store 读，改了立即生效）
    private var config: RpmSmoothConfig { RpmSmoothStore.shared.config }

    /// 基础追赶系数（每帧走剩余差值的比例）
    private var factorSmall: Double { config.smoothness }
    /// 大跳变时更跟脚
    private var factorBig: Double { min(0.85, config.smoothness * 1.67) }
    /// 多大的跳变算「大」
    private let bigJump: Double = 3000

    /// 最多外推多久（秒）
    private var maxExtrapolation: Double { config.extrapolation }

    /// 外推的速度上限（rpm/秒），防止飞出去
    private let maxTrend: Double = 8000



    // MARK: - 内部状态

    /// 上一次收到的真实目标值
    private var lastTarget: Double = -1
    /// 上一次收到真实值的时间
    private var lastTargetAt: Date?
    /// 平滑后的变化率（rpm/秒）
    private var trend: Double = 0
    /// 锚点：收到新点时记录该值作为外推基准
    private var anchorValue: Double = 0

    // MARK: - 对外

    /// 直接设值（自检结束等场景）
    func snap(to v: Double) {
        guard abs(v - value) > 0.01 else { return }
        value = v
        anchorValue = v
        lastTarget = v
        lastTargetAt = Date()
        trend = 0
    }

    /// 重置（断开重连时调用）
    func reset() {
        value = 0
        lastTarget = -1
        lastTargetAt = nil
        trend = 0
        anchorValue = 0
    }

    /// 推进一帧
    ///
    /// - Parameter target: 最新的真实转速
    func tick(target: Double) {
        let now = Date()

        // ① 收到新目标点：更新趋势与锚点
        let isNewPoint = (lastTarget < 0) || abs(target - lastTarget) > 0.5
        if isNewPoint {
            if let prevAt = lastTargetAt, lastTarget >= 0 {
                let dt = now.timeIntervalSince(prevAt)
                // 数据间隔在 0.05~2 秒之间才算有效
                if dt > 0.05, dt < 2.0 {
                    let rawTrend = (target - lastTarget) / dt
                    // 低通滤波，避免单次噪声放大
                    trend = trend * 0.35 + rawTrend * 0.65
                    trend = max(-maxTrend, min(maxTrend, trend))
                } else {
                    trend = 0
                }
            }
            lastTarget = target
            lastTargetAt = now
            anchorValue = target
        }

        // ② 算显示目标：真实值 + 趋势外推
        var displayTarget = target
        if let lastTargetAt {
            let sinceTarget = now.timeIntervalSince(lastTargetAt)
            // 新点刚来（<30ms）不外推；太久（>1.2秒）也不外推
            if sinceTarget > 0.03,
               sinceTarget < maxExtrapolation,
               abs(trend) > 20 {
                let extra = trend * min(sinceTarget, 1.0)
                // 外推幅度不超过真实值的 ±15%（至少 400rpm 余量）
                let limit = max(abs(target) * 0.15, 400)
                let clamped = max(-limit, min(limit, extra))
                displayTarget = max(0, anchorValue + clamped)
            }
        }

        // ③ 平滑追向 displayTarget
        let cur = value
        let diff = displayTarget - cur

        // 追上就吸附
        if abs(diff) < 1 {
            if cur != displayTarget { value = displayTarget }
            return
        }

        let f = abs(diff) > bigJump ? factorBig : factorSmall
        let next = cur + diff * f

        // 变化太小不刷（省重绘）
        if abs(next - cur) > 0.5 {
            value = next
        }
    }
}
