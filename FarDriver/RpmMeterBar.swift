//
//  RpmMeterBar.swift
//  转速条（独立视图）
//
//  为什么单独拆出来：
//    Canvas 如果在 SportDashView.body 里，每次 smoother 刷新都会
//    让整个仪表（几十个视图）重新求值，60Hz 下就掉帧 —— 表现为转速条卡顿。
//
//    拆成独立 View 后，只有它自己观察 smoother，
//    父视图（档位、油表、底部六格……）完全不参与重绘。
//

import SwiftUI

struct RpmMeterBar: View {

    /// 转速平滑器（唯一的数据源）
    @ObservedObject var smoother: RpmSmoother

    /// 满量程
    let scaleMax: Double

    /// 爆闪配置
    let redlineConfig: RedlineConfig

    /// 爆闪相位 0~1
    let flash: Double

    /// 自检动画中
    let bootAnimating: Bool
    /// 自检进度 0~1（三角波）
    let bootProgress: Double

    let amber: Color
    let red: Color

    /// 当前显示比例 0~1
    ///
    /// 自检时按动画进度走（0 → 满 → 0），
    /// 平时跟随平滑器。
    private var ratio: Double {
        if bootAnimating {
            return min(max(bootProgress, 0), 1)
        }
        guard scaleMax > 0 else { return 0 }
        return min(max(smoother.value / scaleMax, 0), 1)
    }

    var body: some View {
        Canvas { ctx, size in
            let w = size.width
            let h = size.height
            let r = ratio
            let fillW = w * r

            let flashing = redlineConfig.enabled && r >= redlineConfig.threshold
            let k = redlineConfig.intensity

            // ① 底色
            let baseAlpha: Double = flashing ? 0.12 + flash * 0.30 * k : 0.12
            let baseColor: Color = flashing ? red : amber
            ctx.fill(Path(CGRect(x: 0, y: 0, width: w, height: h)),
                     with: .color(baseColor.opacity(baseAlpha)))

            // ② 红区（右侧 25%）
            let zoneAlpha: Double = flashing ? 0.22 + flash * 0.35 * k : 0.22
            ctx.fill(Path(CGRect(x: w * 0.75, y: 0, width: w * 0.25, height: h)),
                     with: .color(red.opacity(zoneAlpha)))

            // ③ 已填部分
            if fillW > 0 {
                let fillColor: Color
                if flashing {
                    fillColor = flash > 0.55
                        ? Color(red: 1.0,
                                green: 1.0 - 0.15 * (1 - k),
                                blue: 1.0 - 0.15 * (1 - k))
                        : red
                } else {
                    fillColor = r > 0.85 ? red : amber
                }
                ctx.fill(Path(CGRect(x: 0, y: 0, width: fillW, height: h)),
                         with: .color(fillColor))
            }

            // ④ 分隔条（20 段）
            let segCount = 20
            let segW = w / CGFloat(segCount)
            for i in 1..<segCount {
                let x = segW * CGFloat(i)
                ctx.fill(Path(CGRect(x: x - 1, y: 0, width: 2, height: h)),
                         with: .color(Color.black.opacity(0.85)))
            }

            // ⑤ 爆闪外发光
            if flashing {
                let glowW = 1.0 + flash * 2.5 * k
                ctx.stroke(
                    Path(CGRect(x: glowW / 2, y: glowW / 2,
                                width: w - glowW, height: h - glowW)),
                    with: .color(red.opacity((0.35 + flash * 0.55) * k)),
                    lineWidth: glowW
                )
            }
        }
    }
}

// MARK: - 转速数字（同样隔离）

/// 转速数字（独立视图，单独跟随 smoother 刷新）
struct RpmNumberText: View {

    @ObservedObject var smoother: RpmSmoother
    /// 自检动画期间用它接管
    let bootAnimating: Bool
    let bootProgress: Double
    let scaleMax: Double

    let fontSize: CGFloat
    let color: Color

    private var displayValue: Double {
        if bootAnimating {
            return scaleMax * bootProgress
        }
        return smoother.value
    }

    var body: some View {
        Text("\(Int(displayValue.rounded()))")
            .font(.system(size: fontSize, weight: .heavy, design: .monospaced))
            .foregroundStyle(color)
            .monospacedDigit()
            .lineLimit(1)
            .minimumScaleFactor(0.6)
    }
}
