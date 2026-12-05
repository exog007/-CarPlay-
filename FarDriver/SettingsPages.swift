//
//  SettingsPages.swift
//  设置页的子页面（按分类拆分）
//
//  首页只放分类入口，点进去才是具体设置。
//  这样一屏能看全，不用滑很久。
//
//  分类：
//    1. 外观与启动  —— 启动模式、开机动画、音效、主题配色
//    2. 车辆与适配器 —— 数据源、适配器型号、协议、变速箱、故障灯阈值
//    3. 仪表与行程  —— 速度校准、行程统计
//    4. 诊断        —— 故障码、OBD2 调试
//    5. 连接        —— 蓝牙、蓝牙记忆
//

import SwiftUI

// MARK: - 子页面枚举

enum SettingsPage: String, Identifiable, CaseIterable {
    case appearance
    case vehicle
    case dash
    case diagnosis
    case connection

    var id: String { rawValue }

    var title: String {
        switch self {
        case .appearance: return "外观与启动"
        case .vehicle:    return "车辆与适配器"
        case .dash:       return "仪表与行程"
        case .diagnosis:  return "诊断"
        case .connection: return "连接"
        }
    }

    var subtitle: String {
        switch self {
        case .appearance: return "启动方式、开机动画、音效、配色主题"
        case .vehicle:    return "数据源、适配器型号、通信协议、变速箱、故障灯阈值"
        case .dash:       return "速度校准、行程统计与油耗"
        case .diagnosis:  return "故障码读取与清除、OBD2 调试日志"
        case .connection: return "蓝牙扫描、记住上次设备"
        }
    }

    var icon: String {
        switch self {
        case .appearance: return "paintpalette.fill"
        case .vehicle:    return "car.fill"
        case .dash:       return "gauge.with.dots.needle.67percent"
        case .diagnosis:  return "stethoscope"
        case .connection: return "antenna.radiowaves.left.and.right"
        }
    }

    var color: Color {
        switch self {
        case .appearance: return .purple
        case .vehicle:    return .blue
        case .dash:       return .orange
        case .diagnosis:  return .red
        case .connection: return .green
        }
    }
}
