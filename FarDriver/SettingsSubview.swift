//
//  SettingsSubview.swift
//  设置子页面容器
//
//  按 page 分发到具体设置内容。
//  所有原来的 @AppStorage 状态都集中放在这里，
//  避免拆散后状态失效。
//

import SwiftUI

struct SettingsSubview: View {

    let page: SettingsPage
    @ObservedObject var mgr: ControllerManager
    @ObservedObject var themeMgr: ThemeManager
    @ObservedObject var gps: GpsSpeed

    // MARK: - 状态（从原 SettingsView 搬过来）

    @State private var url = ""
    @State private var showAppearance = false
    @State private var showBootSound = false
    @State private var showBootVideo = false
    @State private var showDashLayout = false

    @AppStorage("dataSource") private var dataSource: DataSource = .fardriver
    @AppStorage("obdAutoConnect") private var obdAutoConnect: Bool = true
    @AppStorage("obdTankLitres") private var obdTankLitres: Double = 50
    @AppStorage("obdShowFuelGauge") private var obdShowFuelGauge: Bool = true
    @AppStorage("obdIsDiesel") private var obdIsDiesel: Bool = false
    @AppStorage(AlarmThreshold.coolantHighKey) private var coolantHigh: Double = 105
    @AppStorage(AlarmThreshold.batteryLowKey) private var batteryLow: Double = 11.8
    @AppStorage("gearDisplayMode") private var gearDisplayMode: GearDisplayMode = .auto
    @AppStorage("gearboxMode") private var gearboxMode: GearboxMode = .auto
    @AppStorage("dashShowGear") private var showGear: Bool = true
    @AppStorage("dashShowFuelConsumption") private var showFuelConsumption: Bool = true
    @AppStorage("speedSource.obd") private var speedSourceObd: SpeedSource = .obd
    @AppStorage("speedSource.ym") private var speedSourceYm: SpeedSource = .obd
    @AppStorage("speedSource.moto") private var speedSourceMoto: SpeedSource = .obd
    @AppStorage("adapterModel") private var adapterModel: AdapterModel = .auto
    @AppStorage("gpsRefreshRate") private var gpsRefreshRate: GpsRefreshRate = .fast

    @State private var showObdDebug = false
    @State private var autoProbeOnOpen = false
    @AppStorage("obdProtocol") private var obdProtocol: Int = 0

    var body: some View {
        Form {
            switch page {
            case .appearance:  appearancePage
            case .vehicle:     vehiclePage
            case .dash:        dashPage
            case .diagnosis:   diagnosisPage
            case .connection:  connectionPage
            }
        }
        .navigationTitle(page.title)
        .navigationBarTitleDisplayMode(.inline)
        .sheet(isPresented: $showObdDebug) {
            ObdDebugView(themeMgr: themeMgr, autoStartProbe: autoProbeOnOpen)
        }
        .sheet(isPresented: $showAppearance) {
            AppearanceView(themeMgr: themeMgr)
        }
        .sheet(isPresented: $showDashLayout) {
            DashLayoutEditorView(themeMgr: themeMgr)
        }
        .sheet(isPresented: $showBootSound) {
            BootSoundView(themeMgr: themeMgr)
        }
        .sheet(isPresented: $showBootVideo) {
            BootVideoView(themeMgr: themeMgr)
        }
    }

    // MARK: - ① 外观与启动

    @ViewBuilder
    private var appearancePage: some View {
        Section {
            Toggle("打开 App 直接进竞技仪表", isOn: Binding(
                get: { BluetoothMemory.launchInSportMode },
                set: { BluetoothMemory.launchInSportMode = $0 }
            ))
        } header: {
            Text("启动")
        } footer: {
            Text("打开后，App 一启动就切到竞技风格并横屏，直接当仪表用。\n进入时会播放一次开机自检动画：速度 0→299，转速 0→满量程，故障灯全亮。")
        }

        Section {
            Button {
                showBootVideo = true
            } label: {
                HStack {
                    Image(systemName: "film.stack")
                        .foregroundStyle(themeMgr.color(.rpm))
                    Text("开机动画")
                        .foregroundStyle(themeMgr.foreground)
                    Spacer()
                    Text(BootVideo.shared.hasVideo ? "已上传" : "未设置")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        } header: {
            Text("开机动画")
        }

        Section {
            Button {
                showBootSound = true
            } label: {
                HStack {
                    Image(systemName: "speaker.wave.2.fill")
                        .foregroundStyle(themeMgr.color(.ok))
                    Text("自检音效")
                        .foregroundStyle(themeMgr.foreground)
                    Spacer()
                    Text(BootSound.shared.hasSound ? "已上传" : "未设置")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        } header: {
            Text("音效")
        }

        Section {
            Button {
                showAppearance = true
            } label: {
                HStack {
                    Image(systemName: "paintpalette.fill")
                        .foregroundStyle(themeMgr.color(.rpm))
                    Text("外观（背景 / 颜色）")
                        .foregroundStyle(themeMgr.foreground)
                    Spacer()
                    Text(themeMgr.isLight ? "浅色" : "深色")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            Button {
                showDashLayout = true
            } label: {
                HStack {
                    Image(systemName: "rectangle.grid.2x2.fill")
                        .foregroundStyle(themeMgr.color(.power))
                    Text("仪表布局")
                        .foregroundStyle(themeMgr.foreground)
                    Spacer()
                    Text("调整")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        } header: {
            Text("个性化")
        }
    }

    // MARK: - ② 车辆与适配器

    @ViewBuilder
    private var vehiclePage: some View {
        // 数据源
        Section {
            ForEach(visibleDataSources) { src in
                Button {
                    switchDataSource(to: src)
                } label: {
                    HStack(spacing: 10) {
                        Image(systemName: src.icon)
                            .font(.system(size: 16))
                            .foregroundStyle(dataSource == src ? themeMgr.color(.ok) : themeMgr.secondary)
                            .frame(width: 24)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(src.title)
                                .font(.subheadline)
                                .foregroundStyle(themeMgr.foreground)
                            Text(src.subtitle)
                                .font(.caption2)
                                .foregroundStyle(themeMgr.secondary)
                        }
                        Spacer(minLength: 4)
                        if dataSource == src {
                            Image(systemName: "checkmark.circle.fill")
                                .foregroundStyle(themeMgr.color(.ok))
                        }
                    }
                    .padding(.vertical, 2)
                }
                .buttonStyle(.plain)
            }
        } header: {
            Text("数据源")
        } footer: {
            Text("只启用一个数据源，避免两个蓝牙设备抢连接。\n\n· 远驱：电动车/电摩，读控制器数据\n· OBD2（汽车）：用 ELM327 适配器读汽车数据\n· OBD2（摩托车）：同一套适配器，默认用 KWP2000")
        }

        // OBD 专属设置
        if dataSource.isObdFamily {
            obdAdapterSection
            adapterModelSection
            if dataSource != .motorcycle {
                speedSourceSection
            }
            if speedSource == .gps || dataSource == .motorcycle {
                gpsRateSection
            }
            protocolSection
            obdParamSection
            gearboxSection
            alarmSection
        }
    }

    private var visibleDataSources: [DataSource] {
        DataSource.allCases.filter { $0 != .obdYmobd }
    }

    private var speedSource: SpeedSource {
        get {
            switch dataSource {
            case .obdYmobd:   return speedSourceYm
            case .obd2:       return speedSourceObd
            case .motorcycle: return speedSourceMoto
            case .fardriver:  return .obd
            }
        }
        nonmutating set {
            switch dataSource {
            case .obdYmobd:   speedSourceYm = newValue
            case .obd2:       speedSourceObd = newValue
            case .motorcycle: speedSourceMoto = newValue
            case .fardriver:  break
            }
        }
    }

    @ViewBuilder
    private var obdAdapterSection: some View {
        Section {
            HStack {
                Circle()
                    .fill(ObdManager.shared.status.isConnected ? Color.green : Color.gray)
                    .frame(width: 8, height: 8)
                Text(ObdManager.shared.status.text)
                    .foregroundStyle(themeMgr.foreground)
                Spacer()
                if ObdManager.shared.status.isConnected {
                    Button("断开") { ObdManager.shared.disconnect() }
                        .font(.caption)
                } else {
                    Button(ObdManager.shared.scanning ? "停止" : "扫描") {
                        if ObdManager.shared.scanning {
                            ObdManager.shared.stopScan()
                        } else {
                            ObdManager.shared.startScan()
                        }
                    }
                    .font(.caption)
                }
            }

            ForEach(ObdManager.shared.discovered, id: \.id) { dev in
                Button {
                    ObdManager.shared.connect(to: dev.id)
                } label: {
                    HStack {
                        Text(dev.name)
                            .foregroundStyle(themeMgr.foreground)
                        Spacer()
                        Text("\(dev.rssi) dBm")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                }
            }

            Button {
                autoProbeOnOpen = true
                showObdDebug = true
            } label: {
                Label("一键自动探测协议", systemImage: "wand.and.stars")
            }
        } header: {
            Text(dataSource == .motorcycle ? "摩托车 OBD 适配器" : "OBD2 适配器")
        } footer: {
            Text("支持 Vgate iCar Pro / iCar Pro 2S / V-Link / ELM327 等标准 BLE 适配器。\n适配器必须是 BLE 版（蓝牙 4.0+），经典蓝牙版 iOS 连不上。")
        }
    }

    @ViewBuilder
    private var adapterModelSection: some View {
        Section {
            ForEach(AdapterModel.allCases) { m in
                Button {
                    adapterModel = m
                } label: {
                    HStack(spacing: 10) {
                        Image(systemName: m == .auto ? "wand.and.stars" : (m == .iCarPro2S ? "bolt.fill" : "car.fill"))
                            .font(.system(size: 15))
                            .foregroundStyle(adapterModel == m ? themeMgr.color(.ok) : themeMgr.secondary)
                            .frame(width: 22)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(m.title)
                                .font(.subheadline)
                                .foregroundStyle(themeMgr.foreground)
                            Text(m.subtitle)
                                .font(.caption2)
                                .foregroundStyle(themeMgr.secondary)
                        }
                        Spacer(minLength: 4)
                        if adapterModel == m {
                            Image(systemName: "checkmark.circle.fill")
                                .foregroundStyle(themeMgr.color(.ok))
                        }
                    }
                    .padding(.vertical, 2)
                }
                .buttonStyle(.plain)
            }
        } header: {
            Text("适配器型号")
        } footer: {
            Text("决定轮询频率。新款 iCar Pro 2S 带宽大，可以更频繁地读取。\n\n· 自动识别：按实测往返时间判断（推荐）\n· iCar Pro：车速 0.4 秒 / 其它 3 秒\n· iCar Pro 2S：车速 0.15 秒 / 其它 1.2 秒")
        }
    }

    @ViewBuilder
    private var speedSourceSection: some View {
        Section {
            ForEach(SpeedSource.allCases) { s in
                Button {
                    speedSource = s
                } label: {
                    HStack(spacing: 10) {
                        Image(systemName: s.icon)
                            .font(.system(size: 15))
                            .foregroundStyle(speedSource == s ? themeMgr.color(.ok) : themeMgr.secondary)
                            .frame(width: 22)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(s.title)
                                .font(.subheadline)
                                .foregroundStyle(themeMgr.foreground)
                            Text(s.subtitle)
                                .font(.caption2)
                                .foregroundStyle(themeMgr.secondary)
                        }
                        Spacer(minLength: 4)
                        if speedSource == s {
                            Image(systemName: "checkmark.circle.fill")
                                .foregroundStyle(themeMgr.color(.ok))
                        }
                    }
                    .padding(.vertical, 2)
                }
                .buttonStyle(.plain)
            }
        } header: {
            Text("速度来源")
        } footer: {
            Text("仪表上的车速取哪个：\n· OBD 车速：读车辆 ECU 的 PID 010D\n· GPS 速度：用手机定位，刷新更快\n\n摩托车固定用 GPS。")
        }
    }

    @ViewBuilder
    private var gpsRateSection: some View {
        Section {
            Picker("刷新率", selection: Binding(
                get: { gpsRefreshRate },
                set: { gpsRefreshRate = $0 }
            )) {
                ForEach(GpsRefreshRate.allCases) { r in
                    Text(r.title).tag(r)
                }
            }
            .pickerStyle(.inline)
            .labelsHidden()
        } header: {
            Text("GPS 刷新率")
        } footer: {
            Text("iOS 不允许 App 指定 GPS 频率，这里调的是拿到定位点后数字更新的速度。\n\n· 省电：30 Hz\n· 标准：60 Hz\n· 快速：120 Hz（默认）\n· 极速：120 Hz + 追赶 85%")
        }
    }

    @ViewBuilder
    private var protocolSection: some View {
        Section {
            Picker("OBD 协议", selection: $obdProtocol) {
                ForEach(ObdManager.protocolOptions, id: \.num) { opt in
                    Text(opt.name).tag(opt.num)
                }
            }
        } header: {
            Text("通信协议")
        } footer: {
            Text(dataSource == .motorcycle
                 ? "摩托常见：KWP2000 快初始化（协议 5）→ KWP 5baud（协议 4）→ ISO 9141-2（协议 3）\n\n默认已选协议 5。读不到就依次往下试。"
                 : "如果一直「UNABLE TO CONNECT」，说明适配器找不到 ECU。\n先保持自动；不行就依次试 CAN 11位 500k → ISO 9141-2 → KWP。")
        }
    }

    @ViewBuilder
    private var obdParamSection: some View {
        Section {
            Toggle("仪表显示油表", isOn: $obdShowFuelGauge)
            Toggle("柴油车", isOn: $obdIsDiesel)

            HStack {
                Text("油箱容量")
                    .foregroundStyle(themeMgr.foreground)
                Slider(value: $obdTankLitres, in: 5...150, step: 1)
                Text(String(format: "%.0f L", obdTankLitres))
                    .font(.system(.caption, design: .monospaced))
                    .foregroundStyle(.secondary)
                    .frame(width: 50)
            }
        } header: {
            Text("OBD2 参数")
        } footer: {
            Text("OBD2 标准不直接给油量和功率。\n· 剩余油量 = 燃油液位% × 油箱容量\n· 功率按「燃油消耗率 × 热值 × 效率」估算，仅供参考")
        }
    }

    @ViewBuilder
    private var gearboxSection: some View {
        Section {
            Toggle("显示档位框", isOn: $showGear)
            Toggle("显示百公里油耗", isOn: $showFuelConsumption)

            if showGear {
                ForEach(GearboxMode.allCases) { m in
                    Button {
                        gearboxMode = m
                    } label: {
                        HStack(spacing: 10) {
                            Image(systemName: m == .auto ? "a.circle" : "m.circle")
                                .font(.system(size: 16))
                                .foregroundStyle(gearboxMode == m ? themeMgr.color(.ok) : themeMgr.secondary)
                                .frame(width: 22)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(m.title)
                                    .font(.subheadline)
                                    .foregroundStyle(themeMgr.foreground)
                                Text(m.subtitle)
                                    .font(.caption2)
                                    .foregroundStyle(themeMgr.secondary)
                            }
                            Spacer(minLength: 4)
                            if gearboxMode == m {
                                Image(systemName: "checkmark.circle.fill")
                                    .foregroundStyle(themeMgr.color(.ok))
                            }
                        }
                        .padding(.vertical, 2)
                    }
                    .buttonStyle(.plain)
                }
            }
        } header: {
            Text("变速箱类型")
        } footer: {
            Text("决定仪表上档位框的样式。\n\n自动挡：显示 «Gear: P/R/N/D»，挂手动挡时显示 M1~M6。\n手动挡：只显示当前档位字符。\n\n百公里油耗靠 PID 5E 算，很多车不报这一项，可以关掉。")
        }
    }

    @ViewBuilder
    private var alarmSection: some View {
        Section {
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text("水温高于")
                        .foregroundStyle(themeMgr.foreground)
                    Spacer()
                    Text(String(format: "%.0f °C", coolantHigh))
                        .font(.system(.footnote, design: .monospaced))
                        .foregroundStyle(themeMgr.color(.warn))
                }
                Slider(value: $coolantHigh, in: 80...130, step: 1)
                    .tint(themeMgr.color(.warn))
            }
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text("电瓶电压低于")
                        .foregroundStyle(themeMgr.foreground)
                    Spacer()
                    Text(String(format: "%.1f V", batteryLow))
                        .font(.system(.footnote, design: .monospaced))
                        .foregroundStyle(themeMgr.color(.warn))
                }
                Slider(value: $batteryLow, in: 9.0...13.0, step: 0.1)
                    .tint(themeMgr.color(.warn))
            }
            Button {
                coolantHigh = 105
                batteryLow = 11.8
            } label: {
                Label("恢复默认（105°C / 11.8V）", systemImage: "arrow.counterclockwise")
            }
        } header: {
            Text("故障灯阈值")
        } footer: {
            Text("超过水温阈值 → 水温灯亮\n低于电压阈值 → 电瓶灯亮\n\n每个数据源独立保存。")
        }
    }

    // MARK: - ③ 仪表与行程

    @ViewBuilder
    private var dashPage: some View {
        // 速度校准
        Section {
            Text("这个功能在「远驱」模式的仪表里")
                .font(.caption)
                .foregroundStyle(themeMgr.secondary)
        } header: {
            Text("速度校准")
        } footer: {
            Text("远驱模式专用：显示速度 = 转速换算值 × 微调系数。\nOBD 模式直接用 ECU 或 GPS 速度，不需要校准。")
        }

        // 行程统计（ymobd 数据源已隐藏，这里也不显示它）
        Section {
            ForEach(TripLedger.allCases.filter { $0 != .obdYmobd }) { l in
                TripRow(ledger: l)
            }
        } header: {
            Text("行程统计")
        } footer: {
            Text("每个数据源独立记账，互不干扰。\n· 远驱（电摩）：里程 + 百公里电耗（kWh/100km）\n· OBD 系列：里程 + 百公里油耗（L/100km）\n\n展开可以配置发动机参数（缸数/排量/车型/涡轮）。")
        }

        Section {
            Button(role: .destructive) {
                TripMeter.shared.resetAll()
            } label: {
                Label("清空全部行程统计", systemImage: "arrow.counterclockwise")
            }
        }
    }

    // MARK: - ④ 诊断

    @ViewBuilder
    private var diagnosisPage: some View {
        Section {
            Button {
                ObdManager.shared.readDtc()
            } label: {
                HStack {
                    Image(systemName: "exclamationmark.triangle")
                        .foregroundStyle(themeMgr.color(.warn))
                    Text("读取故障码")
                        .foregroundStyle(themeMgr.foreground)
                    Spacer()
                    if ObdManager.shared.dtcReading {
                        ProgressView()
                    }
                }
            }
            .disabled(!ObdManager.shared.status.isConnected)

            Button(role: .destructive) {
                ObdManager.shared.clearDtc()
            } label: {
                HStack {
                    Image(systemName: "trash")
                    Text("清除故障码")
                    Spacer()
                    if ObdManager.shared.dtcClearing {
                        ProgressView()
                    }
                }
            }
            .disabled(!ObdManager.shared.status.isConnected)

            if !ObdManager.shared.dtcCodes.isEmpty {
                ForEach(ObdManager.shared.dtcCodes, id: \.self) { code in
                    Text(code)
                        .font(.system(.caption, design: .monospaced))
                        .foregroundStyle(themeMgr.color(.warn))
                }
            }
        } header: {
            Text("故障码")
        } footer: {
            Text("清除故障码会同时清掉「就绪状态」，年检前请勿清除。")
        }

        Section {
            Button {
                autoProbeOnOpen = false
                showObdDebug = true
            } label: {
                Label("OBD2 调试（看通信日志）", systemImage: "doc.text.magnifyingglass")
                    .foregroundStyle(themeMgr.foreground)
            }
        } header: {
            Text("调试")
        } footer: {
            Text("看到完整的 AT 指令收发、握手过程、支持的 PID 列表。")
        }
    }

    // MARK: - ⑤ 连接

    @ViewBuilder
    private var connectionPage: some View {
        Section {
            Toggle("自动连接控制器", isOn: $mgr.autoConnect)
        } header: {
            Text("蓝牙")
        } footer: {
            Text("关闭后不会自动搜索控制器，需要手动点「搜索蓝牙」")
        }

        Section {
            Toggle("记住控制器，搜到就自动连", isOn: Binding(
                get: { BluetoothMemory.autoConnectController },
                set: { BluetoothMemory.autoConnectController = $0 }
            ))
            if let n = BluetoothMemory.lastControllerName, !n.isEmpty {
                HStack {
                    Text("上次连接")
                        .foregroundStyle(themeMgr.foreground)
                    Spacer()
                    Text(n)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        } header: {
            Text("蓝牙记忆")
        }

        // ANT 保护板蓝牙过滤
        Section {
            Toggle("只显示名字含 ANT 的设备", isOn: Binding(
                get: { AntBmsManager.filterByName },
                set: { AntBmsManager.filterByName = $0 }
            ))
        } header: {
            Text("ANT 保护板")
        } footer: {
            Text("打开时只列出名字带 ANT 的蓝牙设备，避免列表里混进无关设备。\n关闭后显示扫描到的全部 BLE 设备（调试用）。\n\n注：已记住的保护板即使名字不含 ANT 也能自动连上。")
        }

        Section {
            Toggle("OBD 适配器自动连接", isOn: $obdAutoConnect)
        } header: {
            Text("OBD 连接")
        } footer: {
            Text("打开后，切到 OBD 数据源时自动连接上次的设备。")
        }
    }

    // MARK: - 切换数据源

    private func switchDataSource(to src: DataSource) {
        guard src != dataSource else { return }
        let wasObd = dataSource.isObdFamily
        let willObd = src.isObdFamily

        if wasObd && willObd {
            ObdManager.shared.disconnect()
        }

        DataSource.current = src
        dataSource = src
        TripMeter.shared.syncWithDataSource()
        RpmDisplayStore.shared.syncWithDataSource()

        switch src {
        case .fardriver:
            ObdManager.shared.disconnect()
            if BluetoothMemory.autoConnectBms {
                AntBmsManager.shared.startScan()
            }
        case .obdYmobd, .obd2, .motorcycle:
            ControllerManager.shared.disconnect()
            AntBmsManager.shared.disconnect()
            if ObdManager.autoConnect, ObdManager.lastDeviceID != nil {
                ObdManager.shared.reconnect()
            } else {
                ObdManager.shared.startScan()
            }
        }
    }
}
