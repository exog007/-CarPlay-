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
                // 用 fullScreenCover 而不是 sheet：
                // sheet 在横屏下每次方向变化都会重建，导致点开子设置时被弹掉。
                // fullScreenCover 是独立的全屏 controller，方向变化不重建。
                // 设置页：独立全屏 controller，打开期间禁用旋转
                .fullScreenCover(isPresented: $showSettings, onDismiss: {
                    // 关掉设置后，如果用户开了「直接进竞技仪表」就恢复横屏
                    if BluetoothMemory.launchInSportMode {
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) {
                            applyOrientation(true)
                        }
                    }
                }) {
                    SettingsView(mgr: mgr)
                        .interactiveDismissDisabled(true)
                        .onAppear {
                            print("[Settings] 打开")
                            // 打开时把设置页设成竖屏，避免横屏重建
                            if #available(iOS 16.0, *) {
                                if let scene = UIApplication.shared.connectedScenes.first as? UIWindowScene {
                                    let prefs = UIWindowScene.GeometryPreferences.iOS(interfaceOrientations: .portrait)
                                    scene.requestGeometryUpdate(prefs) { _ in }
                                    for w in scene.windows {
                                        w.rootViewController?.setNeedsUpdateOfSupportedInterfaceOrientations()
                                    }
                                }
                            }
                        }
                        .onDisappear {
                            print("[Settings] 关闭")
                        }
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
                print("[ContentView] onAppear, showSettings=\(showSettings), landscapeRequested=\(landscapeRequested)")
                // 设置页打开时不要旋转：旋转会重建视图树，把设置页弹掉
                guard !showSettings else {
                    print("[ContentView] onAppear - 设置页打开中，跳过旋转")
                    return
                }
                // 记下用户上次选的横屏状态
                landscapeRequested = UserDefaults.standard.bool(forKey: "forceLandscape")
                if landscapeRequested {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
                        // 再检查一次，避免这 0.35 秒里用户打开了设置
                        guard !showSettings else { return }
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
                if BluetoothMemory.launchInSportMode && !showSettings {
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
        // 诊断日志：看在什么情况下被调用
        print("[Orientation] applyOrientation(\(landscape)) showSettings=\(showSettings)")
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
                    ForEach(SettingsPage.allCases) { page in
                        NavigationLink {
                            SettingsSubview(page: page,
                                             mgr: mgr,
                                             themeMgr: themeMgr,
                                             gps: gps)
                        } label: {
                            HStack(spacing: 12) {
                                Image(systemName: page.icon)
                                    .font(.system(size: 16))
                                    .foregroundStyle(page.color)
                                    .frame(width: 28)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(page.title)
                                        .font(.subheadline)
                                        .foregroundStyle(themeMgr.foreground)
                                    Text(page.subtitle)
                                        .font(.caption2)
                                        .foregroundStyle(themeMgr.secondary)
                                        .fixedSize(horizontal: false, vertical: true)
                                }
                            }
                            .padding(.vertical, 4)
                        }
                    }
                } header: {
                    Text("设置分类")
                } footer: {
                    Text("点进对应分类调整。\n\n当前数据源：\(dataSource.title)")
                }

                // 说明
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
