//
//  AdapterModel.swift
//  适配器型号选择
//
//  不同型号的 BLE 适配器吞吐能力差很多：
//
//    iCar Pro（老款）  ：BLE 4.0，38.4K，约 18-45 FPS
//    iCar Pro 2S（新款）：BLE 5.2，3.0M，约 43-76 FPS
//
//  同样一条 PID 响应只有 20 字节，实际瓶颈常在车辆 ECU 上，
//  但适配器快的话，可以同时问更多 PID、刷得更勤。
//
//  自动模式：根据实测往返时间判断，不用手动选。
//  手动模式：强制用某个型号的参数，避免自适应判断失误。
//

import Foundation

/// 适配器型号
enum AdapterModel: String, CaseIterable, Identifiable {
    /// 自动识别（按实测往返时间）
    case auto       = "auto"
    /// Vgate iCar Pro（老款）
    case iCarPro    = "icarpro"
    /// Vgate iCar Pro 2S（新款）
    case iCarPro2S  = "icarpro2s"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .auto:      return "自动识别"
        case .iCarPro:   return "iCar Pro（老款）"
        case .iCarPro2S: return "iCar Pro 2S（新款）"
        }
    }

    var subtitle: String {
        switch self {
        case .auto:
            return "按实测往返时间自动调整刷新频率"
        case .iCarPro:
            return "BLE 4.0 · 约 18-45 FPS · 保守参数"
        case .iCarPro2S:
            return "BLE 5.2 · 约 43-76 FPS · 高频参数"
        }
    }

    /// 车速刷新间隔（秒）
    var speedInterval: Double {
        switch self {
        case .auto:      return -1     // -1 表示用自适应
        case .iCarPro:   return 0.4
        case .iCarPro2S: return 0.15
        }
    }

    /// 其它仪表项（水温/电压等）刷新间隔（秒）
    var dashInterval: Double {
        switch self {
        case .auto:      return -1
        case .iCarPro:   return 3.0
        case .iCarPro2S: return 1.2
        }
    }

    /// 数据页后台数据刷新间隔（秒）
    var extraInterval: Double {
        switch self {
        case .auto:      return -1
        case .iCarPro:   return 5.0
        case .iCarPro2S: return 2.0
        }
    }

    /// 数据页每轮最多取几条后台 PID
    var maxPerCycle: Int {
        switch self {
        case .auto:      return -1
        case .iCarPro:   return 3
        case .iCarPro2S: return 8
        }
    }

    // MARK: - 存取

    private static let key = "adapterModel"

    static var current: AdapterModel {
        get {
            let raw = UserDefaults.standard.string(forKey: key) ?? ""
            return AdapterModel(rawValue: raw) ?? .auto
        }
        set {
            UserDefaults.standard.set(newValue.rawValue, forKey: key)
        }
    }
}
