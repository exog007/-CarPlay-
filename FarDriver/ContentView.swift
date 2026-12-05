//
//  ContentView.swift
//  主界面：仪表盘 + 连接控制 + 上传设置
//

import SwiftUI
import UIKit

struct ContentView: View {
    @StateObject private var mgr = ControllerManager.shared
    @StateObject private var bms = AntBmsManager.shared
    @StateObject private var themeMgr = ThemeManager.shared
    @StateObject private var gps = GpsSpeed.shared
    /// 当前数据源（决定竖屏顶部是否显示发动机菜单图标）
    @AppStorage("dataSource") private var dataSource: DataSource = .fardriver
    /// OBD2 管理器（图标颜色反映连接状态）
    @ObservedObject private var obd = ObdManager.shared
    @State private var showSettings = false
    @State private var showBms = false
    /// OBD2 竖屏数据页
    @State private var showObdGrid = false

    /// 竖屏 + OBD2 时是否显示发动机菜单入口
    ///
    /// 注意：body 内的 toolbar / overlay 里用的是局部 `landscape`
    /// （来自 GeometryReader，最准确），这个属性只用于非 body 场合。
    private var obdDataSourceSelected: Bool {
        dataSource.isObdFamily
    }

    @State private var landscapeRequested = false

    /// 「刚启动、正在等横屏生效」这个短暂窗口
    ///
    /// 只在这个窗口里用纯色遮罩盖住标准界面，
    /// 横屏一生效、或者超过 1.5 秒，就置回 false，之后正常显示界面。
    @State private var launchingSport = false

    /// 开机动画：是否处于「视频阶段」（含等待转屏的黑屏期）
    ///
    /// ⚠️ 关键：这个值必须在 View 初始化时就确定，不能等 onAppear 再设。
    /// 因为 onAppear 是在首帧渲染完才执行的 —— 那时 SportDashView 已经被创建、
    /// 它的 onAppear 也已经跑了，自检动画和音效就提前开播了。
    /// 用 @State 的初始值在 init 里算好，首帧就只渲染黑屏/视频，仪表不会提前出现。
    @State private var bootVideoPhase: Bool =
        BluetoothMemory.launchInSportMode && BootVideo.enabled && BootVideo.shared.hasVideo

    /// 正在播放视频（视频阶段里的「已经开播」子状态）
    @State private var playingBootVideo = false

    /// 最终显示的车速：控制器轮速和 GPS 融合
    private var displaySpeed: Double {
        gps.fused(with: mgr.data.speed)
    }

    /// 是不是 P 档
    ///
    /// 直接读控制器上报的 P 档状态（0xE2 的 p[0] bit0），
    /// 不再靠速度/电流推断。删掉原来的 1.5 秒静止计时逻辑。
    private var isParked: Bool {
        guard mgr.status.isConnected, mgr.data.e2Seen else { return false }
        return mgr.data.pGearOn
    }

    var body: some View {
        GeometryReader { geo in
            let landscape = geo.size.width > geo.size.height
            let sportMode = (themeMgr.theme.dashStyle == .sport)
            let fullscreenDash = landscape && sportMode
            NavigationStack {
                Group {
                    if bootVideoPhase {
                        // 开机动画阶段：视频还没开播时是纯黑，开播后是视频
                        if playingBootVideo {
                            BootVideoPlayerView {
                                // 播完 → 退出视频阶段，才让仪表出现
                                playingBootVideo = false
                                bootVideoPhase = false
                            }
                        } else {
                            ZStack { Color.black.ignoresSafeArea() }
                        }
                    } else if landscape && sportMode {
                        // 竞技风格：整屏铺满，不要导航栏、不要 ScrollView
                        //
                        // 之前套了 ScrollView + minHeight(高-60)，还会被导航栏压住顶部，
                        // 导致顶部那一排信息被挡住。这里直接铺满，并隐藏导航栏。
                        SportDashView(mgr: mgr, themeMgr: themeMgr, gps: gps)
                            .toolbar(.hidden, for: .navigationBar)
                            .background(Color(hex: themeMgr.theme.sportBgHex).ignoresSafeArea())
                    } else if launchingSport && sportMode && !landscape {
                        // 只在「刚启动、正在等横屏生效」的这一瞬间显示遮罩，
                        // 避免闪一下标准界面。用户手动切回竖屏时 launchingSport 已经是 false，
                        // 正常走下面的标准界面，不会卡在转圈。
                        ZStack {
                            Color(hex: themeMgr.theme.sportBgHex).ignoresSafeArea()
                            ProgressView()
                                .tint(themeMgr.color(.power))
                        }
                    } else {
                        ScrollView {
                            VStack(spacing: 12) {
                                statusCard
                                if landscape {
                                    // 横屏标准：左速度 / 中档位 / 右电压功率
                                    landscapePanel
                                } else {
                                    gearRow
                                    mainGauges
                                    tempRow
                                    batteryRow
                                }
                            }
                            .padding()
                            .animation(.easeInOut(duration: 0.2), value: landscape)
                        }
                        .scrollContentBackground(.hidden)
                        .background(themeMgr.backgroundView)
                        // 竖屏 + OBD2：右下角浮动按钮，作为数据页的第二入口
                        // （顶部 toolbar 图标有时不显示，这里保证一定能打开）
                        .overlay(alignment: .bottomTrailing) {
                            if !landscape && dataSource.isObdFamily {
                                Button {
                                    showObdGrid = true
                                } label: {
                                    Image(systemName: "engine.combustion")
                                        .font(.system(size: 22, weight: .semibold))
                                        .foregroundStyle(obd.status.isConnected
                                                         ? themeMgr.color(.ok)
                                                         : themeMgr.foreground)
                                        .padding(14)
                                        .background(.ultraThinMaterial, in: Circle())
                                        .overlay {
                                            Circle()
                                                .stroke((obd.status.isConnected
                                                         ? themeMgr.color(.ok)
                                                         : themeMgr.secondary).opacity(0.35),
                                                        lineWidth: 1)
                                        }
                                }
                                .buttonStyle(.plain)
                                .padding(.trailing, 16)
                                .padding(.bottom, 16)
                            }
                        }
                    }
                }
                .navigationTitle(fullscreenDash ? "" : "Darian")
                .navigationBarTitleDisplayMode(.inline)
                // 注意：这里**不能**用 .toolbar(.hidden) 隐藏整条导航栏，
                // 否则顶部的横竖屏 / 切换 / BMS / 设置按钮会全部消失。
                // 只把标题清空就够了，按钮必须留着。
                .toolbar {
                    ToolbarItem(placement: .topBarLeading) {
                        Button {
                            rotateScreen(currentLandscape: landscape)
                        } label: {
                            Image(systemName: landscape
                                  ? "rectangle.portrait.rotate"
                                  : "rectangle.landscape.rotate")
                        }
                    }
                    // 竖屏 + OBD2 模式：发动机图标作为数据菜单开关
                    //
                    // ⚠️ 不能把 ToolbarItem 包在 if 里——SwiftUI 对动态
                    //   ToolbarItem 支持不好，经常不刷新。这里改成始终注册，
                    //   用透明度和禁用状态控制「看不见」。
                    ToolbarItem(placement: .topBarTrailing) {
                        Button {
                            if dataSource.isObdFamily && !landscape {
                                showObdGrid = true
                            }
                        } label: {
                            Image(systemName: "engine.combustion")
                                .foregroundStyle(obd.status.isConnected
                                                 ? themeMgr.color(.ok)
                                                 : themeMgr.foreground)
                        }
                        .opacity((!landscape && dataSource.isObdFamily) ? 1 : 0)
                        .disabled(!(!landscape && dataSource.isObdFamily))
                        .allowsHitTesting(!landscape && dataSource.isObdFamily)
                    }
                    // 标准 ↔ 竞技 切换：横屏时一键换皮肤
                    if landscape {
                        ToolbarItem(placement: .topBarTrailing) {
                            Button {
                                withAnimation(.easeInOut(duration: 0.2)) {
                                    themeMgr.theme.dashStyle =
                                        (themeMgr.theme.dashStyle == .sport) ? .standard : .sport
                                }
                            } label: {
                                Image(systemName: sportMode ? "rectangle.split.3x1" : "speedometer")
                                    .foregroundStyle(sportMode
                                                     ? themeMgr.color(.ok)
                                                     : themeMgr.color(.power))
                            }
                        }
                    }
                    // 蚂蚁 BMS
                    ToolbarItem(placement: .topBarTrailing) {
                        Button {
                            showBms = true
                        } label: {
                            Image(systemName: "battery.100percent.bolt")
                                .foregroundStyle(bms.connected ? themeMgr.color(.ok) : themeMgr.foreground)
                        }
                    }
                    ToolbarItem(placement: .topBarTrailing) {
                        Button {
                            showSettings = true
                        } label: {
                            Image(systemName: "gearshape")
                        }
                    }
                }
                .sheet(isPresented: $showSettings) {
                    SettingsView(mgr: mgr)
                }
                .fullScreenCover(isPresented: $showBms) {
                    AntBmsView(bms: bms, themeMgr: themeMgr)
                }
                .sheet(isPresented: $showObdGrid) {
                    ObdGridView(themeMgr: themeMgr)
                }
            }
            .preferredColorScheme(themeMgr.isLight ? .light : .dark)
            .onAppear {
                // 记下用户上次选的横屏状态
                landscapeRequested = UserDefaults.standard.bool(forKey: "forceLandscape")
                if landscapeRequested {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
                        applyOrientation(true)
                    }
                }
                // 启动 GPS 车速（会弹一次定位授权）
                gps.start()
                // 打开 App 就不自动息屏，方便骑行时一直看仪表
                UIApplication.shared.isIdleTimerDisabled = true

                // ── 启动直接进竞技仪表 ──
                // 关键：分三步走，尽量把「主界面闪一下」压到最短
                //   ① App 启动的那一刻就切好风格（存储层已设），这里做兜底
                //   ② 立刻申请横屏，不留延迟
                //   ③ launchingSport 只在等横屏的这一小段时间里为 true
                if BluetoothMemory.launchInSportMode {
                    themeMgr.theme.dashStyle = .sport
                    landscapeRequested = true
                    UserDefaults.standard.set(true, forKey: "forceLandscape")

                    // 打开「等横屏」窗口，最多持续 1.5 秒
                    launchingSport = true
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
                        launchingSport = false
                    }

                    // 立即请求横屏
                    applyOrientation(true)
                    // 再补一次，防止首次调用时窗口还没挂好
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
                        applyOrientation(true)
                    }

                    // ── 开机动画 ──
                    // bootVideoPhase 已经在 init 里置好了，这里只负责延后开播。
                    if bootVideoPhase {
                        // bootVideoPhase 为 true 时 launchingSport 不用管，
                        // 界面已经是纯黑/视频，仪表压根没被创建。
                        launchingSport = false
                        // 等横屏完全生效再开始播，避免视频被竖屏裁切
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) {
                            playingBootVideo = true
                        }
                    }
                }
            }
            .onDisappear {
                // 离开主界面时恢复系统自动息屏，别把电耗光
                UIApplication.shared.isIdleTimerDisabled = false
            }
            // 竞技仪表顶部悬浮按钮：切回竖屏
            .onReceive(NotificationCenter.default.publisher(for: .sportExitToPortrait)) { _ in
                rotateScreen(currentLandscape: true)
            }
            // 竞技仪表顶部悬浮按钮：打开设置
            .onReceive(NotificationCenter.default.publisher(for: .sportOpenSettings)) { _ in
                showSettings = true
            }        }
    }

    // MARK: - 横竖屏切换

    private func rotateScreen(currentLandscape: Bool) {
        let target = !currentLandscape
        // 用户手动转屏时立刻退出「等横屏」窗口，
        // 否则切到竖屏会一直显示加载圈。
        launchingSport = false
        landscapeRequested = target
        UserDefaults.standard.set(target, forKey: "forceLandscape")
        applyOrientation(target)
    }

    private func applyOrientation(_ landscape: Bool) {
        guard let scene = UIApplication.shared.connectedScenes.first as? UIWindowScene else { return }

        // iOS 16+ 的正式接口：直接请求屏幕几何方向
        if #available(iOS 16.0, *) {
            let prefs = UIWindowScene.GeometryPreferences.iOS(
                interfaceOrientations: landscape ? .landscapeRight : .portrait
            )
            scene.requestGeometryUpdate(prefs) { error in
                // 旋转失败（比如被别的东西锁住）就把开关状态退回去
                print("旋转失败：\(error.localizedDescription)")
            }
            // 让 SwiftUI 重新算布局
            for window in scene.windows {
                window.rootViewController?.setNeedsUpdateOfSupportedInterfaceOrientations()
            }
        } else {
            UIDevice.current.setValue(
                landscape ? UIInterfaceOrientation.landscapeRight.rawValue
                          : UIInterfaceOrientation.portrait.rawValue,
                forKey: "orientation"
            )
            UIViewController.attemptRotationToDeviceOrientation()
        }
    }

    // MARK: - 状态卡片

    private var statusCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Circle()
                    .fill(mgr.status.isConnected ? themeMgr.color(.ok) : Color.gray)
                    .frame(width: 10, height: 10)
                Text(mgr.status.text)
                    .font(.subheadline)
                    .foregroundStyle(themeMgr.foreground)
                Spacer()
                Button {
                    if mgr.status.isConnected {
                        mgr.disconnect()
                    } else if mgr.status == .scanning {
                        mgr.stopScan()
                    } else {
                        mgr.startScan()
                    }
                } label: {
                    Text(mgr.status.isConnected ? "断开" : (mgr.status == .scanning ? "停止" : "搜索蓝牙"))
                        .font(.subheadline.bold())
                        .padding(.horizontal, 16)
                        .padding(.vertical, 6)
                        .background(mgr.status.isConnected
                                    ? themeMgr.color(.warn).opacity(0.2)
                                    : themeMgr.color(.rpm))
                        .foregroundStyle(mgr.status.isConnected ? themeMgr.color(.warn) : Color.white)
                        .clipShape(Capsule())
                }
            }

            // 搜索到的设备列表：已连接后自动收起
            if !mgr.status.isConnected && !mgr.discovered.isEmpty {
                Divider().background(themeMgr.secondary.opacity(0.3))
                Text("搜索到 \(mgr.discovered.count) 个设备，点一下连接：")
                    .font(.caption)
                    .foregroundStyle(themeMgr.secondary)
                ForEach(mgr.discovered, id: \.id) { dev in
                    Button {
                        mgr.connect(to: dev.id)
                    } label: {
                        HStack {
                            Image(systemName: "dot.radiowaves.left.and.right")
                                .font(.caption)
                                .foregroundStyle(themeMgr.color(.rpm))
                            Text(dev.name)
                                .font(.subheadline)
                                .foregroundStyle(themeMgr.foreground)
                            Spacer()
                            Text("\(dev.rssi) dBm")
                                .font(.caption2)
                                .foregroundStyle(themeMgr.secondary)
                        }
                        .padding(.vertical, 6)
                        .padding(.horizontal, 10)
                        .background(themeMgr.isLight ? Color.black.opacity(0.06) : Color.white.opacity(0.08))
                        .clipShape(RoundedRectangle(cornerRadius: 8))
                    }
                }
            }

            // 错误信息
            if let e = mgr.uploadError {
                Text(e)
                    .font(.caption2)
                    .foregroundStyle(themeMgr.color(.power))
                    .fixedSize(horizontal: false, vertical: true)
            }

            // 蓝牙记忆诊断：告诉你记忆了什么、开关开没开
            if !mgr.status.isConnected {
                if let lastName = BluetoothMemory.lastControllerName, !lastName.isEmpty {
                    HStack(spacing: 5) {
                        Image(systemName: BluetoothMemory.autoConnectController
                              ? "pin.circle.fill" : "pin.slash")
                            .font(.caption2)
                            .foregroundStyle(BluetoothMemory.autoConnectController
                                             ? themeMgr.color(.ok) : themeMgr.secondary)
                        Text(BluetoothMemory.autoConnectController
                             ? "记忆：\(lastName)（搜到自动连）"
                             : "记忆：\(lastName)（自动连已关）")
                            .font(.caption2)
                            .foregroundStyle(themeMgr.secondary)
                            .lineLimit(1)
                        Spacer(minLength: 0)
                    }
                } else {
                    Text("还没记住控制器，连一次就会记住")
                        .font(.caption2)
                        .foregroundStyle(themeMgr.secondary)
                }
            }

            // GPS 速度表状态：没授权时提示一下，不然用户以为功能没做
            if gps.enabled && !gps.authorized {
                HStack(spacing: 6) {
                    Image(systemName: "location.slash")
                        .font(.caption2)
                        .foregroundStyle(themeMgr.color(.warn))
                    Text("GPS 车速需要定位权限，点这里去设置")
                        .font(.caption2)
                        .foregroundStyle(themeMgr.color(.warn))
                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
                .onTapGesture {
                    if let url = URL(string: UIApplication.openSettingsURLString) {
                        UIApplication.shared.open(url)
                    }
                }
            }

            // 定位授权了就自动开定位，不用用户再点
            if gps.enabled && gps.authorized && !gps.hasFix {
                Text("GPS 正在搜星…（室外几秒后出速度）")
                    .font(.caption2)
                    .foregroundStyle(themeMgr.secondary)
            }
        }
        .padding()
        .background(themeMgr.cardBG)
        .clipShape(RoundedRectangle(cornerRadius: 14))
        .overlay {
            RoundedRectangle(cornerRadius: 14)
                .stroke(themeMgr.cardStroke, lineWidth: 1)
        }
    }

    // MARK: - 横屏主面板

    /// 横屏布局：左边速度表 / 中间很窄的 P + 123 档 / 右边电压和实时功率
    private var landscapePanel: some View {
        HStack(alignment: .top, spacing: 12) {
            speedometerLarge
                .frame(maxWidth: .infinity)

            gearColumn
                .frame(width: 78)

            VStack(spacing: 12) {
                StatCard(
                    title: "电压",
                    value: String(format: "%.1f", mgr.data.voltage),
                    unit: "V",
                    color: themeMgr.color(.voltage),
                    theme: themeMgr
                )
                StatCard(
                    title: "实时功率",
                    value: powerText,
                    unit: "W",
                    color: mgr.data.isRegen ? themeMgr.color(.ok) : themeMgr.color(.power),
                    theme: themeMgr
                )
                tempRow
            }
            .frame(maxWidth: .infinity)
        }
    }

    /// 功率文字：回收时带负号
    private var powerText: String {
        let p = Int(mgr.data.power)
        return mgr.data.power < -1 ? "−\(abs(p))" : "\(p)"
    }

    /// 大号速度表（GPS + 轮速融合）
    private var speedometerLarge: some View {
        let kmh = displaySpeed
        return VStack(spacing: 6) {
            HStack(spacing: 4) {
                Text("速度")
                    .font(.system(size: 12))
                    .foregroundStyle(themeMgr.secondary)
                if gps.isContributing {
                    Image(systemName: "location.fill")
                        .font(.system(size: 9))
                        .foregroundStyle(themeMgr.color(.ok))
                }
            }
            Spacer(minLength: 0)
            Text("\(Int(kmh.rounded()))")
                .font(.system(size: 82, weight: .bold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(themeMgr.foreground)
                .minimumScaleFactor(0.4)
                .lineLimit(1)
            Text("km/h")
                .font(.system(size: 13))
                .foregroundStyle(themeMgr.secondary)
            Spacer(minLength: 0)
            // 速度条，一眼看出快慢
            GeometryReader { g in
                ZStack(alignment: .leading) {
                    Capsule()
                        .fill(themeMgr.isLight
                              ? Color.black.opacity(0.08)
                              : Color.white.opacity(0.12))
                    Capsule()
                        .fill(themeMgr.color(.ok))
                        .frame(width: max(0, min(1, kmh / 100)) * g.size.width)
                }
            }
            .frame(height: 8)
            .animation(.easeOut(duration: 0.15), value: kmh)
        }
        .padding(14)
        .frame(maxHeight: .infinity)
        .background(themeMgr.cardBG)
        .clipShape(RoundedRectangle(cornerRadius: 14))
        .overlay {
            RoundedRectangle(cornerRadius: 14)
                .stroke(themeMgr.cardStroke, lineWidth: 1)
        }
    }

    /// 中间窄列：P 档 + 1/2/3 档
    private var gearColumn: some View {
        // P 档信号还没在协议里找到，先按「车速 0 且没电流」判定
        let parked = mgr.status.isConnected
                     && abs(mgr.data.current) < 0.5
                     && displaySpeed < 1.0
        let gear = mgr.data.gear
        return VStack(spacing: 8) {
            Text(parked ? "P" : " ")
                .font(.system(size: 22, weight: .heavy, design: .rounded))
                .foregroundStyle(.black)
                .frame(maxWidth: .infinity)
                .frame(height: 38)
                .background(
                    RoundedRectangle(cornerRadius: 8)
                        .fill(parked ? themeMgr.color(.warn) : Color.clear)
                )

            ForEach([3, 2, 1], id: \.self) { g in
                let on = (gear == g) && !parked
                Text("\(g)")
                    .font(.system(size: 18, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(on ? Color.black : themeMgr.foreground.opacity(gear == 0 ? 0.18 : 0.4))
                    .frame(maxWidth: .infinity)
                    .frame(height: 38)
                    .background(
                        RoundedRectangle(cornerRadius: 8)
                            .fill(on ? themeMgr.color(.rpm)
                                     : (themeMgr.isLight ? Color.black.opacity(0.06)
                                                         : Color.white.opacity(0.10)))
                    )
            }

            Spacer(minLength: 0)
        }
        .padding(8)
        .frame(maxHeight: .infinity)
        .background(themeMgr.cardBG)
        .clipShape(RoundedRectangle(cornerRadius: 14))
        .overlay {
            RoundedRectangle(cornerRadius: 14)
                .stroke(themeMgr.cardStroke, lineWidth: 1)
        }
    }

    // MARK: - 档位

    /// 档位条：1/2/3 三格，亮到当前档位
    ///
    /// 遥控器本身是几档就只显示几档。gearbox 为 0 表示还没收到数据，
    /// 这时整条压暗，不和「1 档」混淆。
    private var gearRow: some View {
        let gear = mgr.data.gear
        let hasData = gear >= 1
        return HStack(spacing: 8) {
            Image(systemName: "gearshift.layout.sixspeed")
                .font(.system(size: 14))
                .foregroundStyle(themeMgr.secondary)

            Text("档位")
                .font(.system(size: 11))
                .foregroundStyle(themeMgr.secondary)

            HStack(spacing: 6) {
                ForEach(1...3, id: \.self) { g in
                    Text("\(g)")
                        .font(.system(size: 12, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(g == gear
                                         ? Color.black
                                         : themeMgr.foreground.opacity(hasData ? 0.45 : 0.18))
                        .frame(width: 26, height: 22)
                        .background(
                            RoundedRectangle(cornerRadius: 6)
                                .fill(g == gear
                                      ? themeMgr.color(.rpm)
                                      : (themeMgr.isLight ? Color.black.opacity(0.06)
                                                          : Color.white.opacity(0.10)))
                        )
                }
            }

            Spacer(minLength: 0)

            // 右边放回收提示，省一行
            if mgr.data.isRegen {
                Text("回收")
                    .font(.system(size: 10, weight: .bold))
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(themeMgr.color(.ok))
                    .foregroundStyle(.black)
                    .clipShape(Capsule())
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(themeMgr.cardBG)
        .clipShape(RoundedRectangle(cornerRadius: 14))
        .overlay {
            RoundedRectangle(cornerRadius: 14)
                .stroke(themeMgr.cardStroke, lineWidth: 1)
        }
    }

    // MARK: - 主仪表（转速 + 功率）

    private var mainGauges: some View {
        HStack(spacing: 12) {
            GaugeCard(
                title: "电机转速",
                value: "\(Int(mgr.data.rpm))",
                unit: "rpm",
                color: themeMgr.color(.rpm),
                progress: min(mgr.data.rpm / 8000, 1),
                theme: themeMgr
            )
            GaugeCard(
                title: "实时功率",
                value: "\(Int(mgr.data.power))",
                unit: "W",
                color: themeMgr.color(.power),
                progress: min(mgr.data.power / 5000, 1),
                theme: themeMgr
            )
        }
    }

    // MARK: - 温度

    private var tempRow: some View {
        HStack(spacing: 12) {
            StatCard(
                title: "MOS 温度",
                value: "\(mgr.data.mosTemp)",
                unit: "°C",
                color: mgr.data.mosTemp > 60 ? themeMgr.color(.warn) : themeMgr.color(.mosTemp),
                warn: mgr.data.mosTemp > 60,
                showTriangleWarning: mgr.data.mosTemp > 60,
                theme: themeMgr
            )
            StatCard(
                title: "电机温度",
                value: "\(mgr.data.motorTemp)",
                unit: "°C",
                color: mgr.data.motorTemp > 50 ? themeMgr.color(.warn) : themeMgr.color(.motorTemp),
                warn: mgr.data.motorTemp > 50,
                showEngineWarning: mgr.data.motorTemp > 50,
                theme: themeMgr
            )
        }
    }

    // MARK: - 电池

    private var batteryRow: some View {
        HStack(spacing: 12) {
            StatCard(
                title: "电压",
                value: String(format: "%.1f", mgr.data.voltage),
                unit: "V",
                color: themeMgr.color(.voltage),
                theme: themeMgr
            )
            StatCard(
                title: "电流",
                value: String(format: "%.1f", mgr.data.current),
                unit: "A",
                color: mgr.data.isRegen ? themeMgr.color(.ok) : themeMgr.color(.current),
                theme: themeMgr
            )
        }
    }

}

// MARK: - 仪表卡

struct GaugeCard: View {
    let title: String
    let value: String
    let unit: String
    let color: Color
    let progress: Double
    var theme: ThemeManager?

    var body: some View {
        VStack(spacing: 8) {
            Text(title)
                .font(.caption)
                .foregroundStyle(theme?.secondary ?? .secondary)
            ZStack {
                Circle()
                    .stroke(theme?.isLight == true
                            ? Color.black.opacity(0.08)
                            : Color.white.opacity(0.12),
                            lineWidth: 10)
                Circle()
                    .trim(from: 0, to: progress)
                    .stroke(color, style: StrokeStyle(lineWidth: 10, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                    .animation(.easeOut(duration: 0.3), value: progress)
                VStack(spacing: 2) {
                    Text(value)
                        .font(.system(size: 32, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(theme?.foreground ?? .white)
                    Text(unit)
                        .font(.caption2)
                        .foregroundStyle(theme?.secondary ?? .secondary)
                }
            }
            .frame(height: 130)
        }
        .padding()
        .frame(maxWidth: .infinity)
        .background(theme?.cardBG ?? Color(white: 0.12))
        .clipShape(RoundedRectangle(cornerRadius: 14))
        .overlay {
            RoundedRectangle(cornerRadius: 14)
                .stroke(theme?.cardStroke ?? Color.clear, lineWidth: 1)
        }
    }
}

// MARK: - 数据卡

struct StatCard: View {
    let title: String
    let value: String
    let unit: String
    let color: Color
    var warn: Bool = false
    /// MOS 温度超限：红三角 + 白色感叹号
    var showTriangleWarning: Bool = false
    /// 电机温度超限：黄色水温/发动机故障灯
    var showEngineWarning: Bool = false
    var theme: ThemeManager?

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 4) {
                Text(title)
                    .font(.caption)
                    .foregroundStyle(theme?.secondary ?? .secondary)
                if showTriangleWarning {
                    TriangleWarningIcon()
                }
                if showEngineWarning {
                    EngineWarningIcon()
                }
                Spacer(minLength: 0)
            }
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(value)
                    .font(.system(size: 28, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(warn ? (theme?.color(.warn) ?? .red) : color)
                Text(unit)
                    .font(.caption2)
                    .foregroundStyle(theme?.secondary ?? .secondary)
            }
        }
        .padding()
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(warn
                    ? (theme?.color(.warn) ?? .red).opacity(0.12)
                    : (theme?.cardBG ?? Color(white: 0.12)))
        .clipShape(RoundedRectangle(cornerRadius: 14))
        .overlay {
            if warn {
                RoundedRectangle(cornerRadius: 14)
                    .stroke((theme?.color(.warn) ?? .red).opacity(0.5), lineWidth: 1)
            }
        }
    }
}




// MARK: - 设置

struct SettingsView: View {
    @ObservedObject var mgr: ControllerManager
    @ObservedObject var themeMgr: ThemeManager = .shared
    /// GPS（速度校准要用实测速度做参考）
    @ObservedObject var gps: GpsSpeed = .shared
    @Environment(\.dismiss) private var dismiss
    @State private var url = ""
    @State private var showAppearance = false
    @State private var showBootSound = false
    @State private var showBootVideo = false
    /// 当前数据源（远驱 / OBD2）
    @AppStorage("dataSource") private var dataSource: DataSource = .fardriver
    /// OBD2 自动连接开关
    @AppStorage("obdAutoConnect") private var obdAutoConnect: Bool = true
    /// 油箱容量
    @AppStorage("obdTankLitres") private var obdTankLitres: Double = 50
    /// OBD2 模式是否显示右侧油表
    @AppStorage("obdShowFuelGauge") private var obdShowFuelGauge: Bool = true
    /// 柴油车
    @AppStorage("obdIsDiesel") private var obdIsDiesel: Bool = false

    /// 档位显示方式
    @AppStorage("gearDisplayMode") private var gearDisplayMode: GearDisplayMode = .auto
    /// 是否显示档位框
    @AppStorage("dashShowGear") private var showGear: Bool = true
    /// 是否显示百公里油耗
    @AppStorage("dashShowFuelConsumption") private var showFuelConsumption: Bool = true
    /// 速度来源（按数据源隔离，用 storageKey 后缀区分）
    @AppStorage("speedSource.obd") private var speedSourceObd: SpeedSource = .obd
    @AppStorage("speedSource.ym") private var speedSourceYm: SpeedSource = .obd
    @AppStorage("speedSource.moto") private var speedSourceMoto: SpeedSource = .obd

    /// 设置页里可见的数据源
    ///
    /// ymobd 暂时隐藏：适配器换成 iCar Pro 2S 后走标准 OBD2 即可，
    /// 那个模式是给老的特殊适配器（B02-Z）用的。
    /// 想恢复就把这里改回 DataSource.allCases。
    private var visibleDataSources: [DataSource] {
        DataSource.allCases.filter { $0 != .obdYmobd }
    }

    /// 适配器型号（影响轮询频率）
    @AppStorage("adapterModel") private var adapterModel: AdapterModel = .auto

    /// 单个数据源的故障灯阈值块
    @ViewBuilder
    private func alarmBlock(for src: DataSource) -> some View {
        let isCurrent = DataSource.current == src
        let temp = AlarmThreshold.coolantHigh(src)
        let volt = AlarmThreshold.batteryLow(src)
        let isEV = (src == .fardriver)

        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: src.icon)
                    .font(.system(size: 12))
                    .foregroundStyle(isCurrent ? themeMgr.color(.ok) : themeMgr.secondary)
                Text(src.shortTitle)
                    .font(.subheadline)
                    .foregroundStyle(themeMgr.foreground)
                if isCurrent {
                    Text("当前")
                        .font(.system(size: 9, weight: .bold))
                        .padding(.horizontal, 5)
                        .padding(.vertical, 1)
                        .background(themeMgr.color(.ok).opacity(0.18))
                        .foregroundStyle(themeMgr.color(.ok))
                        .clipShape(Capsule())
                }
                Spacer()
                Text(String(format: "%.0f°C · %.1fV", temp, volt))
                    .font(.system(size: 10, design: .monospaced))
                    .foregroundStyle(themeMgr.secondary)
            }

            // 温度阈值
            HStack(spacing: 6) {
                Text(isEV ? "电机温度" : "水温")
                    .font(.caption2)
                    .foregroundStyle(themeMgr.secondary)
                    .frame(width: 50, alignment: .leading)
                Slider(value: Binding(
                    get: { AlarmThreshold.coolantHigh(src) },
                    set: { AlarmThreshold.setCoolantHigh($0, for: src) }
                ), in: 60...150, step: 1)
                .tint(themeMgr.color(.warn))
            }

            // 电压阈值
            HStack(spacing: 6) {
                Text(isEV ? "电池电压" : "电瓶电压")
                    .font(.caption2)
                    .foregroundStyle(themeMgr.secondary)
                    .frame(width: 50, alignment: .leading)
                Slider(value: Binding(
                    get: { AlarmThreshold.batteryLow(src) },
                    set: { AlarmThreshold.setBatteryLow($0, for: src) }
                ), in: isEV ? 50...80 : 9.0...13.0, step: isEV ? 0.5 : 0.1)
                .tint(themeMgr.color(.warn))
            }
        }
        .padding(.vertical, 4)
    }

    /// 启动时如果选的是已隐藏的 ymobd，自动切回标准 OBD2
    private func migrateHiddenSource() {
        if dataSource == .obdYmobd {
            DataSource.current = .obd2
            dataSource = .obd2
        }
    }

    /// GPS 刷新率档位（全局设置，不分数据源）
    @AppStorage("gpsRefreshRate") private var gpsRefreshRate: GpsRefreshRate = .fast

    /// 刷新率摘要文字（单独提出来，避免 Form 表达式过于复杂）
    private var gpsRateSummary: String {
        String(format: "%.0f Hz · 追 %.0f%%",
               gpsRefreshRate.timerHz,
               gpsRefreshRate.smoothFactor * 100)
    }

    /// 当前数据源对应的速度来源（读写自动路由）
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
    /// 变速箱类型（自动挡 / 手动挡）
    @AppStorage("gearboxMode") private var gearboxMode: GearboxMode = .auto
    /// OBD2 调试面板
    @State private var showObdDebug = false
    /// 打开调试页时是否立刻开始协议探测
    @State private var autoProbeOnOpen = false
    /// OBD 协议编号（0 = 自动）
    /// OBD 协议：走动态 Binding（汽车/摩托各存一份，切换数据源自动切换）
    /// 布局编辑器
    @State private var showDashLayout = false
    /// 布局存储（显示摘要用）
    @ObservedObject private var layoutStore = DashLayoutStore.shared

    /// 个性化区块右侧的布局摘要
    private var layoutSummary: String {
        let l = layoutStore.layout
        if l == .reset { return "默认" }
        return String(format: "X%.2f Y%.2f", l.scaleX, l.scaleY)
    }
    /// OBD 管理器（设置页要显示连接状态和发现的设备）
    @ObservedObject private var obd = ObdManager.shared

    private var obdConnected: Bool { obd.status.isConnected }

    private var obdFuelText: String {
        guard let l = obd.fuelLitres else { return "—" }
        return String(format: "%.1f L", l)
    }

    /// 燃油液位百分比（PID 2F 原始值）
    private var obdFuelLevelText: String {
        guard let pct = obd.reading.fuelLevel else { return "无数据" }
        guard pct >= 0, pct <= 105 else { return "无数据" }
        return String(format: "%.0f %%", pct)
    }

    private var obdPowerText: String {
        guard let kw = obd.estimatedPowerKW else { return "—" }
        return String(format: "%.1f kW", kw)
    }

    private var bindingObdAutoConnect: Binding<Bool> {
        Binding(
            get: { ObdManager.autoConnect },
            set: {
                ObdManager.autoConnect = $0
                obdAutoConnect = $0
            }
        )
    }

    private var bindingTank: Binding<Double> {
        Binding(
            get: { obdTankLitres },
            set: { obdTankLitres = max(1, min(500, $0)); ObdManager.tankLitres = max(1, min(500, $0)) }
        )
    }

    private var bindingDiesel: Binding<Bool> {
        Binding(get: { obdIsDiesel }, set: { obdIsDiesel = $0; ObdManager.isDiesel = $0 })
    }

    /// OBD 协议：读写当前数据源对应的 key
    ///
    /// 汽车存在 obdProtocol，摩托存在 motoProtocol，
    /// 切换数据源时 Picker 自动显示各自的值。
    private var bindingObdProtocol: Binding<Int> {
        Binding(
            get: { ObdManager.protocolNumber },
            set: { ObdManager.protocolNumber = $0 }
        )
    }

    /// 切换数据源：停掉另一个，启动新的
    private func switchDataSource(to src: DataSource) {
        guard src != dataSource else { return }

        // 汽车 ↔ 摩托：两者共用 ObdManager，必须先断开，
        // 否则新数据源会沿用旧连接的设备 ID
        let wasObd = dataSource.isObdFamily
        let willObd = src.isObdFamily

        if wasObd && willObd {
            // OBD2 ↔ 摩托：只换配置，连接要重来
            ObdManager.shared.disconnect()
        }

        DataSource.current = src
        dataSource = src

        // 行程统计切到对应账本
        TripMeter.shared.syncWithDataSource()
        // 转速显示设置切到对应数据源
        RpmDisplayStore.shared.syncWithDataSource()

        // 汽车/摩托的适配器记忆是两套，切换后重新读一次
        if willObd {
            refreshObdSettingsFromStore()
        }

        switch src {
        case .fardriver:
            // 断开 OBD2，启动控制器
            ObdManager.shared.disconnect()
            if BluetoothMemory.autoConnectBms {
                AntBmsManager.shared.startScan()
            }
        case .obdYmobd, .obd2, .motorcycle:
            // 断开控制器和 BMS，启动 OBD2
            ControllerManager.shared.disconnect()
            AntBmsManager.shared.disconnect()
            if ObdManager.autoConnect, ObdManager.lastDeviceID != nil {
                ObdManager.shared.reconnect()
            } else {
                ObdManager.shared.startScan()
            }
        }
    }

    /// 切换 OBD 数据源后，把该数据源对应的设置读回来
    private func refreshObdSettingsFromStore() {
        obdTankLitres = ObdManager.tankLitres
        obdIsDiesel = ObdManager.isDiesel
        obdAutoConnect = ObdManager.autoConnect
    }
    /// 速度微调系数（存 UserDefaults，改了解码器立刻生效）
    @AppStorage("speedTrim") private var speedTrim: Double = 1.0
    /// GPS 校准结果提示
    @State private var calibrateMessage: String? = nil

    /// 用 GPS 实测速度反算微调系数
    ///
    /// 原理：rawSpeed 是转速换算出的未修正值，GPS 是对地真实速度。
    /// 系数 = GPS ÷ rawSpeed，这样显示值就正好等于 GPS 值。
    private func calibrateByGps() {
        let raw = mgr.data.rawSpeed
        let real = gps.smoothSpeed
        guard raw > 1, real > 1 else {
            calibrateMessage = "速度太低"
            return
        }
        let k = real / raw
        guard k > 0.05, k < 10 else {
            calibrateMessage = "系数异常"
            return
        }
        speedTrim = k
        calibrateMessage = String(format: "已设为 %.4f", k)
        // 3 秒后清掉提示
        DispatchQueue.main.asyncAfter(deadline: .now() + 3) {
            calibrateMessage = nil
        }
    }

    var body: some View {
        NavigationStack {
            Form {

                Section {
                    Text("启动与外观")
                        .font(.caption2.bold())
                        .foregroundStyle(themeMgr.secondary)
                        .listRowBackground(Color.clear)
                }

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
                            if BootVideo.enabled && BootVideo.shared.hasVideo {
                                Text("已开启")
                                    .font(.caption)
                                    .foregroundStyle(themeMgr.color(.ok))
                            } else if BootVideo.shared.hasVideo {
                                Text("已上传")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            } else {
                                Text("未设置")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            Image(systemName: "chevron.right")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                } header: {
                    Text("开机动画")
                } footer: {
                    Text("上传一段视频，启动时先全屏横屏播放（视频多长就播多久），播完再进入竞技仪表的自检画面。只在「直接进竞技仪表」打开时生效。")
                }

                Section {
                    Button {
                        showBootSound = true
                    } label: {
                        HStack {
                            Image(systemName: "speaker.wave.2.fill")
                                .foregroundStyle(themeMgr.color(.rpm))
                            Text("自检音效")
                                .foregroundStyle(themeMgr.foreground)
                            Spacer()
                            Text(BootSound.shared.hasSound ? "已设置" : "未设置")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            Image(systemName: "chevron.right")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                } header: {
                    Text("音效")
                } footer: {
                    Text("进入竞技仪表播放自检动画时，可以同时播放一段自定义音效。支持从相册选视频（自动抽声音）或从文件选音频。")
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
                            Image(systemName: "chevron.right")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }

                    // 仪表布局微调（XY 缩放 + 位移，带预览）
                    Button {
                        showDashLayout = true
                    } label: {
                        HStack {
                            Image(systemName: "arrow.up.left.and.arrow.down.right")
                                .foregroundStyle(themeMgr.color(.rpm))
                            Text("仪表布局（缩放 / 位置）")
                                .foregroundStyle(themeMgr.foreground)
                            Spacer()
                            Text(layoutSummary)
                                .font(.system(size: 10, design: .monospaced))
                                .foregroundStyle(.secondary)
                            Image(systemName: "chevron.right")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                } header: {
                    Text("个性化")
                } footer: {
                    Text("仪表布局：横纵单独缩放 + 上下左右挪动，带实时预览。觉得内容顶边或留白多就在这里调。")
                }


                Section {
                    Text("数据源与车辆")
                        .font(.caption2.bold())
                        .foregroundStyle(themeMgr.secondary)
                        .listRowBackground(Color.clear)
                }

                Section {
                    // ymobd 数据源暂时隐藏（适配器已换成 iCar Pro 2S，走标准模式即可）
                    // 想恢复就把 visibleDataSources 改回 DataSource.allCases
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
                                        .fixedSize(horizontal: false, vertical: true)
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
                    Text("只启用一个数据源，避免两个蓝牙设备抢连接。\n\n· 远驱：电动车/电摩，读控制器数据\n· OBD2（汽车）：用 ELM327 适配器读汽车数据，支持 Vgate iCar Pro / iCar Pro 2S\n· OBD2（摩托车）：同一套适配器，默认用 KWP2000，适配器记忆和主题独立\n\n适配器必须是 BLE 版（4.0+），经典蓝牙版 iOS 连不上。切换后会自动断开另一个数据源。")
                }

                // OBD2 专属设置（只在 OBD2 模式下显示）

                if dataSource.isObdFamily {
                    Section {
                        HStack {
                            Circle()
                                .fill(obdConnected ? themeMgr.color(.ok) : Color.gray)
                                .frame(width: 9, height: 9)
                            Text(obdConnected ? "已连接 \(ObdManager.shared.deviceName)" : ObdManager.shared.status.text)
                                .font(.subheadline)
                                .foregroundStyle(themeMgr.foreground)
                            Spacer()
                            Button {
                                if obdConnected {
                                    ObdManager.shared.disconnect()
                                } else if ObdManager.shared.scanning {
                                    ObdManager.shared.stopScan()
                                } else {
                                    ObdManager.shared.startScan()
                                }
                            } label: {
                                Text(obdConnected ? "断开"
                                     : (ObdManager.shared.scanning ? "停止" : "搜索"))
                                    .font(.subheadline.bold())
                                    .padding(.horizontal, 14)
                                    .padding(.vertical, 5)
                                    .background(obdConnected
                                                ? themeMgr.color(.warn).opacity(0.2)
                                                : themeMgr.color(.rpm))
                                    .foregroundStyle(obdConnected ? themeMgr.color(.warn) : .white)
                                    .clipShape(Capsule())
                            }
                            .buttonStyle(.plain)
                        }

                        ForEach(ObdManager.shared.discovered, id: \.id) { dev in
                            Button {
                                ObdManager.shared.connect(to: dev.id)
                            } label: {
                                HStack {
                                    Image(systemName: "antenna.radiowaves.left.and.right")
                                        .font(.caption)
                                        .foregroundStyle(themeMgr.color(.rpm))
                                    Text(dev.name)
                                        .font(.footnote)
                                        .foregroundStyle(themeMgr.foreground)
                                    Spacer()
                                    Text("\(dev.rssi) dBm")
                                        .font(.caption2)
                                        .foregroundStyle(themeMgr.secondary)
                                }
                            }
                            .buttonStyle(.plain)
                        }

                        if !ObdManager.shared.scanning && ObdManager.shared.discovered.isEmpty && !obdConnected {
                            Text("点「搜索」寻找 ELM327 适配器")
                                .font(.caption)
                                .foregroundStyle(themeMgr.secondary)
                        }

                        // ── 记住的设备 ──
                        if ObdManager.hasRememberedDevice && !obdConnected {
                            Divider()
                            HStack(spacing: 8) {
                                Image(systemName: "bookmark.fill")
                                    .font(.caption)
                                    .foregroundStyle(themeMgr.color(.ok))
                                VStack(alignment: .leading, spacing: 1) {
                                    Text("已记住")
                                        .font(.caption2)
                                        .foregroundStyle(themeMgr.secondary)
                                    Text(ObdManager.shared.rememberedName)
                                        .font(.footnote)
                                        .foregroundStyle(themeMgr.foreground)
                                        .lineLimit(1)
                                }
                                Spacer()
                                Button("连接") {
                                    ObdManager.shared.reconnect()
                                }
                                .font(.footnote.bold())
                                .padding(.horizontal, 12)
                                .padding(.vertical, 4)
                                .background(themeMgr.color(.ok))
                                .foregroundStyle(.white)
                                .clipShape(Capsule())
                                .buttonStyle(.plain)
                            }
                        }
                    } header: {
                        Text(dataSource == .motorcycle ? "摩托车 OBD 适配器" : "OBD2 适配器")
                    } footer: {
                        Text(dataSource == .motorcycle
                             ? "支持 Vgate iCar Pro、V-Link、ELM327 等标准适配器。\n蓝牙名通常含 VGATE / V-LINK / OBD / ELM 等字样。\n\n摩托多用 KWP2000（协议 4/5）或 ISO 9141（协议 3），默认已选协议 5。\n插好 OBD 口、车通电后再扫描。"
                             : "支持 Vgate iCar Pro、V-Link、Veepeak、ELM327 等标准适配器。\n蓝牙名通常含 VGATE / V-LINK / OBD / ELM 等字样。\n\n连上后会自动初始化，约 3~5 秒开始出数据。\n如果连上了但读不到数据，点下面「OBD2 调试」看通信日志。")
                    }

                    Section {
                        Button {
                            // 打开调试页并立刻开始探测
                            autoProbeOnOpen = true
                            showObdDebug = true
                        } label: {
                            HStack {
                                Image(systemName: "wand.and.stars")
                                    .foregroundStyle(themeMgr.color(.ok))
                                Text("一键自动探测协议")
                                    .foregroundStyle(themeMgr.foreground)
                                Spacer()
                                Image(systemName: "chevron.right")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }

                        Button {
                            autoProbeOnOpen = false
                            showObdDebug = true
                        } label: {
                            HStack {
                                Image(systemName: "ladybug.fill")
                                    .foregroundStyle(themeMgr.color(.warn))
                                Text("OBD2 调试（看通信日志）")
                                    .foregroundStyle(themeMgr.foreground)
                                Spacer()
                                Image(systemName: "chevron.right")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    } footer: {
                        Text("连上了但读不到数据时用「一键自动探测协议」：会自动把 9 种 OBD 协议全试一遍，找到能通的就自动设好。")
                    }

                    // 适配器型号（决定轮询频率）
                    Section {
                        ForEach(AdapterModel.allCases) { m in
                            Button {
                                adapterModel = m
                            } label: {
                                HStack(spacing: 10) {
                                    Image(systemName: m == .auto
                                          ? "wand.and.stars"
                                          : (m == .iCarPro2S ? "bolt.fill" : "car.fill"))
                                        .font(.system(size: 15))
                                        .foregroundStyle(adapterModel == m
                                                         ? themeMgr.color(.ok)
                                                         : themeMgr.secondary)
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
                        Text("决定轮询频率。新款 iCar Pro 2S 带宽大，可以更频繁地读取。\n\n· 自动识别：按实测往返时间判断（推荐）\n· iCar Pro：车速 0.4 秒 / 其它 3 秒\n· iCar Pro 2S：车速 0.15 秒 / 其它 1.2 秒，数据页每轮读 8 条\n\n如果自动识别不准，可以手动指定。")
                    }

                    // 速度来源（摩托车固定 GPS，不显示）
                    if dataSource != .motorcycle {
                    Section {
                        ForEach(SpeedSource.allCases) { s in
                            Button {
                                speedSource = s
                            } label: {
                                HStack(spacing: 10) {
                                    Image(systemName: s.icon)
                                        .font(.system(size: 15))
                                        .foregroundStyle(speedSource == s
                                                         ? themeMgr.color(.ok)
                                                         : themeMgr.secondary)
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
                        Text("仪表上的车速取哪个：\n· OBD 车速：读车辆 ECU 的 PID 010D，不受手机信号影响\n· GPS 速度：用手机定位，刷新更快、起步更灵敏，但进隧道/地下室会丢\n\n选 GPS 需要开定位权限。这一项每个数据源单独记。")
                    }
                    }

                    // GPS 刷新率（只在速度来源选了 GPS 时才显示）
                    if speedSource == .gps {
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

                            HStack {
                                Text("当前")
                                    .foregroundStyle(themeMgr.foreground)
                                Spacer()
                                Text(gpsRateSummary)
                                    .font(.system(.caption, design: .monospaced))
                                    .foregroundStyle(themeMgr.color(.ok))
                            }
                        } header: {
                            Text("GPS 刷新率")
                        } footer: {
                            Text("iOS 不允许 App 直接指定 GPS 定位频率，系统会自己决定给点节奏。\n这里调的是「拿到定位点之后数字更新的速度」：\n\n· 省电：30 Hz 平滑，数字变化柔和，最省电\n· 标准：60 Hz，平衡\n· 快速：120 Hz，跟脚（默认）\n· 极速：120 Hz + 追赶 70%，最跟脚但 GPS 抖动会透出来\n\n跑高速建议用「快速」或「极速」；市区走走停停用「标准」即可。")
                        }
                    }

                    Section {
                        Picker("OBD 协议", selection: bindingObdProtocol) {
                            ForEach(ObdManager.protocolOptions, id: \.num) { opt in
                                Text(opt.name).tag(opt.num)
                            }
                        }
                    } header: {
                        Text("通信协议")
                    } footer: {
                        Text(dataSource == .motorcycle
                             ? "Vgate iCar Pro 等标准适配器都支持这些协议。\n\n摩托常见协议（按概率排序）：\n① ISO 14230-4 KWP2000 快初始化（协议 5）\n② ISO 14230-4 KWP2000 5baud（协议 4）\n③ ISO 9141-2（协议 3）\n④ CAN 11位 500k（协议 6，少数进口车）\n\n默认已选协议 5。读不到就依次往下试，或点「一键自动探测」（会按这个顺序自动试）。\n\n改完之后要断开重连才生效。"
                             : "如果调试日志里一直是「UNABLE TO CONNECT」，说明适配器找不到车的 ECU。\n\n先保持「自动」；如果不行，依次试「CAN 11位 500k」→「ISO 9141-2」→「KWP」。\n汽油车绝大多数是 CAN 11位 500k。\n\n改完之后要断开重连才生效。")
                    }

                    Section {
                        Toggle("自动连接上次的适配器", isOn: bindingObdAutoConnect)

                        if ObdManager.hasRememberedDevice {
                            HStack {
                                Text("记住的设备")
                                    .foregroundStyle(themeMgr.foreground)
                                Spacer()
                                Text(ObdManager.shared.rememberedName)
                                    .font(.footnote)
                                    .foregroundStyle(themeMgr.secondary)
                                    .lineLimit(1)
                            }
                            Button(role: .destructive) {
                                ObdManager.shared.forgetDevice()
                                obdAutoConnect = false
                            } label: {
                                Label("忘掉这个适配器", systemImage: "trash")
                            }
                        } else {
                            Text("还没有记住的适配器，连一次之后会自动记住")
                                .font(.caption)
                                .foregroundStyle(themeMgr.secondary)
                        }

                        HStack {
                            Text("油箱容量")
                                .foregroundStyle(themeMgr.foreground)
                            Spacer()
                            TextField("50", value: bindingTank, format: .number.precision(.fractionLength(0...1)))
                                .keyboardType(.decimalPad)
                                .multilineTextAlignment(.trailing)
                                .font(.system(.footnote, design: .monospaced))
                                .frame(width: 70)
                            Text("L")
                                .font(.caption)
                                .foregroundStyle(themeMgr.secondary)
                        }

                        Toggle("柴油车（影响功率估算）", isOn: bindingDiesel)

                        // 仪表右侧油表开关
                        Toggle("仪表显示油表", isOn: $obdShowFuelGauge)
                            .disabled(obd.reading.fuelLevel == nil)
                        if obd.reading.fuelLevel == nil {
                            Text("这台车没有返回燃油液位（PID 2F），油表会自动隐藏")
                                .font(.caption2)
                                .foregroundStyle(themeMgr.secondary)
                        }

                        HStack {
                            Text("燃油液位")
                                .foregroundStyle(themeMgr.foreground)
                            Spacer()
                            Text(obdFuelLevelText)
                                .font(.system(.footnote, design: .monospaced))
                                .foregroundStyle(obd.reading.fuelLevel == nil
                                                 ? themeMgr.secondary
                                                 : themeMgr.color(.ok))
                        }

                        HStack {
                            Text("剩余油量")
                                .foregroundStyle(themeMgr.foreground)
                            Spacer()
                            Text(obdFuelText)
                                .font(.system(.footnote, design: .monospaced))
                                .foregroundStyle(themeMgr.color(.ok))
                        }
                        HStack {
                            Text("估算功率")
                                .foregroundStyle(themeMgr.foreground)
                            Spacer()
                            Text(obdPowerText)
                                .font(.system(.footnote, design: .monospaced))
                                .foregroundStyle(themeMgr.color(.power))
                        }
                    } header: {
                        Text("OBD2 参数")
                    } footer: {
                        Text("OBD2 标准不直接给油量和功率。\n· 剩余油量 = 燃油液位% × 油箱容量\n· 功率按「燃油消耗率 × 热值 × 效率」估算，仅供参考")
                    }

                    // 档位显示方式（车读不到 A4 时手动指定）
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
                                        .foregroundStyle(gearboxMode == m
                                                         ? themeMgr.color(.ok)
                                                         : themeMgr.secondary)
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
                        Text("决定仪表上档位框的样式。\n\n自动挡：显示 «Gear: P/R/N/D»，挂手动挡时显示 M1~M6。\n手动挡：只显示当前档位字符。\n\n关掉「显示档位框」可以隐藏——大多数车读不到真实档位（PID A4），档位会一直停在同一个值。\n\n百公里油耗靠 PID 5E（燃油消耗率）算，很多车不报这一项，开着也一直显示 —，可以关掉。")
                    }

                    Section {
                        Picker("指定档位", selection: $gearDisplayMode) {
                            ForEach(GearDisplayMode.allCases) { m in
                                Text(m.title).tag(m)
                            }
                        }
                    } header: {
                        Text(gearboxMode == .manual ? "当前档位（手动挡）" : "指定档位")
                    } footer: {
                        if gearboxMode == .manual {
                            Text("手动挡没有 D 档概念。\n· 空挡：选「N 空挡」\n· 前进：直接选 M1 ~ M6，仪表显示对应数字\n· 倒车：选「R 倒挡」\n\n选「自动识别」时会按转速/车速推 N 或 D（D 会显示成 N）。")
                        } else {
                            Text("大多数车读不到真实档位（PID A4 不支持）。\n如果仪表档位不跟着换挡变化，在这里手动选一个固定档位，就会一直显示它。\n自动识别 = 有 A4 就用真实值，没有就按转速/车速推 D 或 N。")
                        }
                    }

                    // 故障灯阈值（四个数据源各自独立）
                    Section {
                        ForEach(DataSource.allCases) { src in
                            alarmBlock(for: src)
                        }
                    } header: {
                        Text("故障灯阈值（每个数据源独立）")
                    } footer: {
                        Text("超过温度阈值 → 温度灯亮\n低于电压阈值 → 电瓶灯亮\n\n每个数据源各记各的，切车不影响。\n\n默认值：\n· 远驱：105°C / 63V（72V 铅酸）\n· 汽车：105°C / 11.8V\n· 摩托：110°C / 11.8V")
                    }
                }

                // ── 故障码：两种模式都能用 ──
                //
                // OBD2 模式：走 ELM327 读车辆 ECU 的 DTC
                // 远驱模式：读控制器的故障码

                Section {
                    if dataSource.isObdFamily {
                        Button {
                            ObdManager.shared.readDtc()
                        } label: {
                            HStack {
                                if ObdManager.shared.dtcReading {
                                    ProgressView().scaleEffect(0.8)
                                    Text("正在读取（03/07/0A 各 3 遍）…")
                                } else {
                                    Image(systemName: "exclamationmark.triangle")
                                    Text("读取故障码")
                                }
                            }
                        }
                        .disabled(!obdConnected || ObdManager.shared.dtcReading)

                        if !ObdManager.shared.dtcCodes.isEmpty {
                            ForEach(ObdManager.shared.dtcCodes, id: \.self) { code in
                                VStack(alignment: .leading, spacing: 2) {
                                    HStack {
                                        Text(code)
                                            .font(.system(.footnote, design: .monospaced).bold())
                                            .foregroundStyle(themeMgr.color(.warn))
                                        Spacer()
                                    }
                                    Text(ObdDtcText.describe(code))
                                        .font(.caption2)
                                        .foregroundStyle(themeMgr.secondary)
                                }
                            }
                        }

                        // 待定故障码（Mode 07）
                        if !ObdManager.shared.pendingCodes.isEmpty {
                            Text("待定（灯未亮）")
                                .font(.caption2)
                                .foregroundStyle(themeMgr.color(.power))
                            ForEach(ObdManager.shared.pendingCodes, id: \.self) { code in
                                HStack {
                                    Text(code)
                                        .font(.system(.footnote, design: .monospaced))
                                        .foregroundStyle(themeMgr.color(.power))
                                    Spacer()
                                }
                            }
                        }

                        // 永久故障码（Mode 0A）
                        if !ObdManager.shared.permanentCodes.isEmpty {
                            Text("永久码（清不掉）")
                                .font(.caption2)
                                .foregroundStyle(themeMgr.secondary)
                            ForEach(ObdManager.shared.permanentCodes, id: \.self) { code in
                                HStack {
                                    Text(code)
                                        .font(.system(.footnote, design: .monospaced))
                                        .foregroundStyle(themeMgr.secondary)
                                    Spacer()
                                }
                            }
                        }

                        if ObdManager.shared.dtcCodes.isEmpty,
                           ObdManager.shared.pendingCodes.isEmpty,
                           ObdManager.shared.permanentCodes.isEmpty,
                           obdConnected, ObdManager.shared.dtcReadAt != nil {
                            Label("没有故障码", systemImage: "checkmark.circle.fill")
                                .foregroundStyle(themeMgr.color(.ok))
                                .font(.subheadline)
                        }

                        if let at = ObdManager.shared.dtcReadAt {
                            Text("最后读取：\(at.formatted(date: .omitted, time: .standard))")
                                .font(.caption2)
                                .foregroundStyle(themeMgr.secondary)
                        }

                        Button(role: .destructive) {
                            ObdManager.shared.clearDtc()
                        } label: {
                            HStack {
                                if ObdManager.shared.dtcClearing {
                                    ProgressView().scaleEffect(0.8)
                                    Text("正在清除（04 + 3 条 UDS）…")
                                } else {
                                    Image(systemName: "trash")
                                    Text("清除故障码")
                                }
                            }
                        }
                        .disabled(!obdConnected || ObdManager.shared.dtcClearing)

                        if let err = ObdManager.shared.errorMsg {
                            Text(err)
                                .font(.caption)
                                .foregroundStyle(themeMgr.color(.warn))
                        }
                    } else {
                        // 远驱模式：直接显示控制器上报的故障
                        HStack {
                            Text("当前状态")
                                .foregroundStyle(themeMgr.foreground)
                            Spacer()
                            if mgr.data.hasFault {
                                Text(mgr.data.faultText)
                                    .font(.system(.footnote, design: .monospaced))
                                    .foregroundStyle(themeMgr.color(.warn))
                                    .lineLimit(2)
                                    .multilineTextAlignment(.trailing)
                            } else {
                                Text(mgr.status.isConnected ? "无故障" : "未连接")
                                    .font(.footnote)
                                    .foregroundStyle(mgr.status.isConnected ? themeMgr.color(.ok) : themeMgr.secondary)
                            }
                        }
                        if mgr.data.faultFrameSeen, !mgr.data.faultRaw.isEmpty {
                            HStack {
                                Text("原始字节")
                                    .font(.caption)
                                    .foregroundStyle(themeMgr.secondary)
                                Spacer()
                                Text(mgr.data.faultRaw)
                                    .font(.system(size: 10, design: .monospaced))
                                    .foregroundStyle(themeMgr.secondary)
                            }
                        }
                    }
                } header: {
                    Text("故障码")
                } footer: {
                    Text(dataSource.isObdFamily
                         ? "清除故障码会同时清掉「就绪状态」，年检前请勿清除。"
                         : "远驱控制器不提供「清除故障码」接口，故障码由控制器检测到问题消失后自行消除。")
                }


                Section {
                    Text("仪表显示")
                        .font(.caption2.bold())
                        .foregroundStyle(themeMgr.secondary)
                        .listRowBackground(Color.clear)
                }

                Section {
                    HStack {
                        Text("速度微调")
                            .foregroundStyle(themeMgr.foreground)
                        Spacer()
                        Text(String(format: "×%.4f", speedTrim))
                            .font(.system(.footnote, design: .monospaced))
                            .foregroundStyle(themeMgr.color(.ok))
                    }

                    // 直接输入系数（精确到小数点后四位）
                    HStack {
                        Text("输入系数")
                            .foregroundStyle(themeMgr.foreground)
                        Spacer()
                        TextField("1.0000", value: Binding(
                            get: { speedTrim },
                            set: { speedTrim = min(10.0, max(0.05, $0)) }
                        ), format: .number.precision(.fractionLength(0...4)))
                        .keyboardType(.decimalPad)
                        .multilineTextAlignment(.trailing)
                        .font(.system(.footnote, design: .monospaced))
                        .frame(width: 90)
                    }

                    Slider(value: $speedTrim, in: 0.05...10.0, step: 0.01)
                        .tint(themeMgr.color(.ok))

                    HStack(spacing: 8) {
                        Button("÷2") { speedTrim = max(0.05, speedTrim / 2) }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                        Button("−0.1") { speedTrim = max(0.05, speedTrim - 0.1) }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                        Button("−0.01") { speedTrim = max(0.05, speedTrim - 0.01) }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                        Spacer()
                        Button("+0.01") { speedTrim = min(10.0, speedTrim + 0.01) }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                        Button("+0.1") { speedTrim = min(10.0, speedTrim + 0.1) }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                        Button("×2") { speedTrim = min(10.0, speedTrim * 2) }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                    }

                    Button {
                        speedTrim = 1.0
                    } label: {
                        Label("重置为 1.0", systemImage: "arrow.counterclockwise")
                    }

                    // ── GPS 一键校准 ──
                    HStack {
                        Text("当前转速换算")
                            .foregroundStyle(themeMgr.foreground)
                        Spacer()
                        Text(String(format: "%.2f km/h", mgr.data.rawSpeed))
                            .font(.system(.footnote, design: .monospaced))
                            .foregroundStyle(.secondary)
                    }
                    HStack {
                        Text("GPS 实测")
                            .foregroundStyle(themeMgr.foreground)
                        Spacer()
                        Text(gps.hasFix
                             ? String(format: "%.2f km/h", gps.smoothSpeed)
                             : "无 GPS 信号")
                            .font(.system(.footnote, design: .monospaced))
                            .foregroundStyle(gps.hasFix ? themeMgr.color(.rpm) : .secondary)
                    }

                    Button {
                        calibrateByGps()
                    } label: {
                        HStack {
                            Image(systemName: "location.fill.viewfinder")
                            Text("用 GPS 自动校准")
                            Spacer()
                            if let msg = calibrateMessage {
                                Text(msg)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                    .disabled(!gps.hasFix || mgr.data.rawSpeed < 3 || gps.smoothSpeed < 3)
                } header: {
                    Text("速度校准（纯转速计算）")
                } footer: {
                    Text("显示速度 = 转速换算值 × 微调系数。\nGPS 不再参与显示，只用来帮你校准系数。\n\n校准方法：骑到 20 km/h 以上保持匀速，点「用 GPS 自动校准」，会自动算出正确系数。\n也可以手动调：实际比仪表快就调大，比仪表慢就调小。")
                }

                Section {
                    ForEach(TripLedger.allCases) { l in
                        TripRow(ledger: l)
                    }
                } header: {
                    Text("行程统计")
                } footer: {
                    Text("每个数据源独立记账，互不干扰。\n· 远驱（电摩）：里程 + 百公里电耗（kWh/100km）\n· OBD 系列：里程 + 百公里油耗（L/100km）\n\n里程按车速 × 时间累加；能耗 = 累计能量 ÷ 里程 × 100。")
                }

                Section {
                    Button(role: .destructive) {
                        TripMeter.shared.resetAll()
                    } label: {
                        Label("清空全部行程统计", systemImage: "arrow.counterclockwise")
                    }
                } footer: {
                    Text("会把四个数据源的里程和能耗一起清零。只想清某一个，展开对应行点它右边的重置按钮。")
                }


                Section {
                    Text("诊断")
                        .font(.caption2.bold())
                        .foregroundStyle(themeMgr.secondary)
                        .listRowBackground(Color.clear)
                }

                Section {
                    Toggle("自动连接控制器", isOn: $mgr.autoConnect)
                } header: {
                    Text("蓝牙")
                } footer: {
                    Text("关闭后不会自动搜索控制器，需要手动点「搜索蓝牙」")
                }


                Section {
                    Text("连接与数据")
                        .font(.caption2.bold())
                        .foregroundStyle(themeMgr.secondary)
                        .listRowBackground(Color.clear)
                }

                Section {
                    Toggle("记住控制器，搜到就自动连",
                           isOn: Binding(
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
                    Toggle("记住 BMS，搜到就自动连",
                           isOn: Binding(
                            get: { BluetoothMemory.autoConnectBms },
                            set: { BluetoothMemory.autoConnectBms = $0 }
                           ))
                    if let n = BluetoothMemory.lastBmsName, !n.isEmpty {
                        HStack {
                            Text("上次连接的 BMS")
                                .foregroundStyle(themeMgr.foreground)
                            Spacer()
                            Text(n)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                } header: {
                    Text("蓝牙记忆")
                } footer: {
                    Text("打开后，App 会记住上次连过的设备。下次进入 App 搜索时，一旦发现那台设备就自动连接，不用手动点。")
                }

                Section {
                    Toggle("自动上传（每 60 秒）", isOn: $mgr.autoUpload)
                } header: {
                    Text("数据上传")
                } footer: {
                    Text("主界面的上传卡片上也有这个开关，两边同步")
                }

                Section {
                    TextField("服务器地址", text: $url)
                        .keyboardType(.URL)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                } header: {
                    Text("本地 deepseek 地址")
                } footer: {
                    Text("例如 http://192.168.100.101:38281\n手机和电脑要在同一个 WiFi 下")
                }

                Section {
                    Button("测试连接服务器") {
                        testServer()
                    }
                }

                Section("说明") {
                    Label("MOS 温度超过 60°C 亮红三角警告", systemImage: "exclamationmark.triangle.fill")
                        .font(.caption)
                    Label("电机温度超过 50°C 亮黄色发动机故障灯", systemImage: "engine.combustion.fill")
                        .font(.caption)
                    Label("电流为负表示在动能回收", systemImage: "arrow.down.circle")
                        .font(.caption)
                    Label("左上角按钮切换横屏/竖屏", systemImage: "rectangle.landscape.rotate")
                        .font(.caption)
                }

            }
            .navigationTitle("设置")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") {
                        mgr.serverBaseURL = url.trimmingCharacters(in: .whitespaces)
                        dismiss()
                    }
                }
            }
            .onAppear {
                url = mgr.serverBaseURL
                // 设置页不需要 60Hz 的实时速度，挂起平滑定时器省性能
                gps.pauseSmoothing()
            }
            .onAppear {
                // 如果选的是已隐藏的 ymobd，自动切回标准 OBD2
                migrateHiddenSource()
            }
            .onChange(of: gpsRefreshRate) { _, _ in
                // 刷新率档位变了，重建平滑定时器让新频率立刻生效
                gps.applyRefreshRate()
            }
            .onDisappear {
                // 离开设置页恢复平滑
                gps.resumeSmoothing()
                // 顺便应用最新的刷新率档位
                gps.applyRefreshRate()
            }
            .sheet(isPresented: $showAppearance) {
                AppearanceView(themeMgr: themeMgr)
            }
            .sheet(isPresented: $showDashLayout) {
                DashLayoutEditorView(themeMgr: themeMgr)
            }
            .sheet(isPresented: $showObdDebug) {
                ObdDebugView(themeMgr: themeMgr, autoStartProbe: autoProbeOnOpen)
            }
            .sheet(isPresented: $showBootSound) {
                BootSoundView(themeMgr: themeMgr)
            }
            .sheet(isPresented: $showBootVideo) {
                BootVideoView(themeMgr: themeMgr)
            }
        }
    }

    private func testServer() {
        guard let u = URL(string: url.trimmingCharacters(in: .whitespaces) + "/health") else { return }
        let manager = mgr
        URLSession.shared.dataTask(with: u) { _, resp, _ in
            DispatchQueue.main.async {
                if let http = resp as? HTTPURLResponse, http.statusCode == 200 {
                    manager.setUploadError(nil)
                    UIAlertController(title: "连接成功", message: "服务器正常", preferredStyle: .alert)
                        .presentingShow()
                } else {
                    manager.setUploadError("连不上服务器")
                }
            }
        }.resume()
    }
}

extension UIAlertController {
    func presentingShow() {
        guard let scene = UIApplication.shared.connectedScenes.first as? UIWindowScene,
              let root = scene.windows.first?.rootViewController else { return }
        var top = root
        while let p = top.presentedViewController { top = p }
        top.present(self, animated: true)
    }
}

#Preview {
    ContentView()
}
