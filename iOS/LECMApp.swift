import AVFoundation
import Foundation
import Metal
import SwiftUI
import UIKit

/// Activate the iOS playback session before Horizon/CPAL creates its output stream.
/// Without this, the first-generation LECM build can run silently even though the
/// engine has the audio feature and the sound assets are present.
@_cdecl("lecm_swift_activate_audio_session")
func lecmSwiftActivateAudioSession() -> Int32 {
    let session = AVAudioSession.sharedInstance()
    do {
        try session.setCategory(.playback, mode: .default, options: [.mixWithOthers, .allowBluetoothA2DP])
        try session.setActive(true, options: [])
        return 1
    } catch {
        NSLog("LECM audio session activation failed: %@", String(describing: error))
        return 0
    }
}

#if !LECM_ENGINE_COLD_START && !LECM_ENGINE_DIRECT_START
@main
#endif
struct LECMApp: App {
    var body: some Scene {
        WindowGroup { Launcher() }
    }
}

private struct Launcher: View {
    private enum Page: Hashable {
        case home, resources, settings
        #if LECM_ENGINE_DIRECT_START
        case servers
        #endif
    }

    @State private var page: Page = .home
    @State private var download: Task<Void, Never>?
    #if LECM_DEVICE_PREPARE
    @State private var assemblingResources = false
    #endif
    @State private var downloadText: String?
    @State private var counts: OfficialResourceDownloader.Progress?
    @AppStorage("lecm.localPlayerProfiles.v1") private var profileData = Data()
    @AppStorage("lecm.initialProfilePromptShown.v1") private var initialProfilePromptShown = false
    @State private var creatingProfile = false
    @State private var nickname = ""
    @State private var profileError: String?

    private var profiles: LocalPlayerProfiles? {
        LauncherStorage.read(profileData, empty: LocalPlayerProfiles())
    }

    #if LECM_ENGINE_COLD_START || LECM_ENGINE_DIRECT_START
    @State private var launchStatus = "使用手机上已准备好的 \(ResourceProbe.targetVersion) 资源。"
    #endif
    #if LECM_ENGINE_DIRECT_START
    @State private var startingGame = false
    @Environment(\.scenePhase) private var scenePhase
    @State private var officialOnlineCount = "查询中…"
    @State private var confirmingOfficialJoin = false
    private let officialServerAddress = "play.edgerunners.cn:31576"

    private var shouldQueryOfficialServer: Bool {
        page == .home && scenePhase == .active && !startingGame
    }
    @State private var modImportStatus: String?
    @State private var shaderImportStatus: String?
    #endif

    private let accent = Color(red: 0.99, green: 0.55, blue: 0.28)
    private let canvas = Color(red: 0.09, green: 0.06, blue: 0.05)
    private let panel = Color(red: 0.17, green: 0.11, blue: 0.09)
    private let hasMetal = MTLCreateSystemDefaultDevice() != nil

    var body: some View {
        TabView(selection: $page) {
            screen { home }
                .tabItem { Label("主页", systemImage: "house") }
                .tag(Page.home)
            screen { resources }
                .tabItem { Label("资源", systemImage: "folder") }
                .tag(Page.resources)
            #if LECM_ENGINE_DIRECT_START
            screen {
                ServersPanel(
                    launchStatus: launchStatus,
                    canJoin: download == nil && !assemblingResources && !startingGame,
                    join: { requestGameStart(server: $0) },
                    panelColor: panel
                )
            }
            .tabItem { Label("服务器", systemImage: "server.rack") }
            .tag(Page.servers)
            #endif
            screen { settings }
                .tabItem { Label("设置", systemImage: "gearshape") }
                .tag(Page.settings)
        }
        .onAppear { resumeDownloadIfNeeded() }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.didBecomeActiveNotification)) { _ in
            resumeDownloadIfNeeded()
        }
        .tint(accent)
        .preferredColorScheme(.dark)
        .onAppear { promptForInitialProfileIfNeeded() }
        #if LECM_ENGINE_DIRECT_START
        .task { WasmSandboxTest.prepareInboxes() }
        .task(id: shouldQueryOfficialServer) {
            guard shouldQueryOfficialServer else { return }
            await queryOfficialServer()
        }
        .onReceive(NotificationCenter.default.publisher(for: .lecmLauncherRestored)) { notification in
            startingGame = false
            if let failure = notification.object as? String {
                launchStatus = "无法打开游戏：\(failure)"
            } else {
                launchStatus = "已返回启动器。"
            }
        }
        #endif
        .alert("新建离线档案", isPresented: $creatingProfile) {
            TextField("玩家昵称", text: $nickname)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
            Button("取消", role: .cancel) {}
            Button("创建", action: addProfile)
        } message: {
            Text("使用 3–16 位英文字母、数字或下划线。")
        }

    }

    private func screen<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20, content: content)
                .frame(maxWidth: 580, alignment: .leading)
                .padding(.horizontal, 20)
                .padding(.vertical, 24)
                .frame(maxWidth: .infinity)
        }
        .background(canvas.ignoresSafeArea())
    }

    private var home: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("LECM / 开发预览")
                .font(.system(.caption, design: .monospaced).weight(.semibold))
                .foregroundStyle(accent)

            VStack(alignment: .leading, spacing: 10) {
                Text("游玩")
                    .font(.system(.largeTitle, design: .rounded).weight(.black))
                    .accessibilityAddTraits(.isHeader)
                Text("Minecraft: Java Edition")
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(.white.opacity(0.88))
                Text("目标版本  " + ResourceProbe.targetVersion)
                    .font(.system(.caption, design: .monospaced).weight(.medium))
                    .foregroundStyle(accent)
            }
            .padding(24)
            .frame(maxWidth: .infinity, minHeight: 220, alignment: .bottomLeading)
            .background {
                GeometryReader { proxy in
                    ZStack {
                        panel
                        Image("HomeHero")
                            .resizable()
                            .scaledToFill()
                            .frame(width: proxy.size.width, height: proxy.size.height)
                            .accessibilityHidden(true)
                        LinearGradient(
                            colors: [.black.opacity(0.84), .black.opacity(0.30), .clear],
                            startPoint: .bottomLeading, endPoint: .topTrailing
                        )
                    }
                    .clipped()
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))

            #if LECM_ENGINE_COLD_START || LECM_ENGINE_DIRECT_START
            Button { requestGameStart() } label: {
                Label("开始游戏", systemImage: "play.fill")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            #if LECM_ENGINE_DIRECT_START
            .disabled(download != nil || assemblingResources || startingGame)
            #else
            .disabled(download != nil || assemblingResources)
            #endif

            Text(launchStatus)
                .font(.footnote)
                .foregroundStyle(.secondary)

            #if LECM_ENGINE_DIRECT_START
            officialServerCard
            #endif
            #else
            Button { } label: {
                Label("开始游戏", systemImage: "play.fill")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .disabled(true)
            .accessibilityHint("Horizon 游戏入口尚未接入")

            Text("此预览版可下载资源，暂不支持启动游戏。")
                .font(.footnote)
                .foregroundStyle(.secondary)

            #endif
        }
    }

    #if LECM_ENGINE_DIRECT_START
    private var officialServerCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("LECM 官方服务器")
                .font(.title2.weight(.heavy))
                .accessibilityAddTraits(.isHeader)
            Text("当前在线人数  " + officialOnlineCount)
                .font(.system(.caption, design: .monospaced).weight(.medium))
                .foregroundStyle(accent)
                .monospacedDigit()

            Button { confirmingOfficialJoin = true } label: {
                Label("加入服务器", systemImage: "arrow.right.circle.fill")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .disabled(download != nil || assemblingResources || startingGame)
        }
        .padding(24)
        .frame(maxWidth: .infinity, minHeight: 220, alignment: .bottomLeading)
        .background {
            GeometryReader { proxy in
                ZStack {
                    panel
                    Image("OfficialServerHero")
                        .resizable()
                        .scaledToFill()
                        .frame(width: proxy.size.width, height: proxy.size.height)
                        .accessibilityHidden(true)
                    LinearGradient(
                        colors: [.black.opacity(0.68), .black.opacity(0.20), .clear],
                        startPoint: .bottomLeading, endPoint: .topTrailing
                    )
                }
                .clipped()
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
        .alert("确认加入服务器？", isPresented: $confirmingOfficialJoin) {
            Button("取消", role: .cancel) {}
            Button("确认加入") {
                guard download == nil, !assemblingResources, !startingGame else { return }
                requestGameStart(server: officialServerAddress)
            }
        } message: {
            Text("确认后将打开游戏并连接 LECM 官方服务器。")
        }
    }

    private func queryOfficialServer() async {
        officialOnlineCount = "查询中…"
        let address = officialServerAddress
        while !Task.isCancelled {
            let status = await Task.detached(priority: .utility) {
                ServerStatus.read(address)
            }.value
            guard !Task.isCancelled else { return }
            if let online = status?.online, let maximum = status?.maximum {
                officialOnlineCount = "\(online)/\(maximum)"
            } else {
                officialOnlineCount = "暂无数据"
            }
            do {
                try await Task.sleep(for: .seconds(30))
            } catch {
                return
            }
        }
    }
    #endif

    #if LECM_ENGINE_COLD_START || LECM_ENGINE_DIRECT_START
    private func requestGameStart(server: String? = nil) {
        do {
            #if LECM_ENGINE_DIRECT_START
            try EngineColdStart.checkResources()
            guard !startingGame, download == nil, !assemblingResources else { return }
            startingGame = true
            launchStatus = "正在检查模组与光影…"
            Task {
                let imports = await Task.detached(priority: .userInitiated) {
                    (WasmSandboxTest.syncMods(), WasmSandboxTest.syncShaders())
                }.value
                modImportStatus = imports.0
                shaderImportStatus = imports.1
                func post(_ name: UnsafePointer<CChar>?, _ length: Int) -> Int32 {
                    if let server {
                        return server.withCString { lecm_horizon_request_join(name, length, $0, server.utf8.count) }
                    }
                    return lecm_horizon_request_start(name, length)
                }
                let posted: Int32
                if let name = profiles?.selected?.name {
                    posted = name.withCString { post($0, name.utf8.count) }
                } else {
                    posted = post(nil, 0)
                }
                guard posted == 1 else {
                    startingGame = false
                    launchStatus = "无法开启 Horizon，请重试。"
                    return
                }
                launchStatus = server == nil ? "正在打开 Horizon…" : "正在启动游戏并连接服务器…"
            }
            #else
            try EngineColdStart.request()
            launchStatus = "启动请求已保存。请从 App 切换器划掉 LECM，再点图标重新打开。"
            #endif
        } catch DevicePreparedResources.LaunchInputError.incompletePrivateResources {
            launchStatus = "还没有准备好的资源。请先在「资源」页下载并准备；已下载文件会继续复用。"
        } catch DevicePreparedResources.LaunchInputError.missingBlockTags {
            launchStatus = "资源缺少方块标签。请在「资源」页重新准备。"
        } catch {
            #if LECM_ENGINE_DIRECT_START
            launchStatus = "无法打开 Horizon。请先检查游戏资源和存档目录。"
            #else
            launchStatus = "无法保存启动请求或准备存档目录。请检查可用空间后重试。"
            #endif
        }
    }
    #endif

    private var resources: some View {
        VStack(alignment: .leading, spacing: 16) {
            heading("游戏资源", "在 iPhone 上下载并准备游戏资源。LECM 不附带游戏文件。")

            Text("优先使用国内 BMCLAPI；镜像失败时回退 Mojang 官方源。可能占用数百 MB。")
                .font(.footnote)
                .foregroundStyle(.secondary)

            VStack(alignment: .leading, spacing: 12) {
                Label("游戏下载", systemImage: "arrow.down.circle")
                    .font(.headline)
                    .accessibilityAddTraits(.isHeader)
                if let downloadText {
                    Text(downloadText)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                resourceDownloadButton
                if let counts, download != nil {
                    Text("已校验 \(counts.verifiedFiles) / \(counts.totalFiles) 个文件")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
                if download != nil && !isPreparingResources {
                    Button("停止下载", role: .cancel) {
                        UserDefaults.standard.removeObject(forKey: downloadIntent)
                        download?.cancel()
                    }
                    .buttonStyle(.bordered)
                }
                #if LECM_DEVICE_PREPARE
                if download == nil {
                    Text("下载在前台运行；切到后台或强制关闭可能暂停。回到前台会继续核验已下载文件。")
                        .font(.footnote).foregroundStyle(.secondary)
                }
                #endif
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(18)
            .background(panel, in: RoundedRectangle(cornerRadius: 18))
            .overlay {
                RoundedRectangle(cornerRadius: 18)
                    .strokeBorder(accent.opacity(0.22), lineWidth: 1)
                    .allowsHitTesting(false)
            }

            #if LECM_ENGINE_DIRECT_START
            ResourceAddOnCards(
                cardColor: panel, modImportStatus: modImportStatus, shaderImportStatus: shaderImportStatus
            )
            #endif
        }
    }

    private var isPreparingResources: Bool {
        #if LECM_DEVICE_PREPARE
        assemblingResources
        #else
        false
        #endif
    }

    private var canStartDownload: Bool {
        #if LECM_ENGINE_DIRECT_START
        if startingGame { return false }
        #endif
        return download == nil && !isPreparingResources
    }

    private var resourceDownloadButton: some View {
        let busy = download != nil
        let progress = downloadProgress
        let fraction = progress?.fraction
        let percent = progress?.percent
        let shape = RoundedRectangle(cornerRadius: 16)
        return Button(action: startDownload) {
            HStack(spacing: 10) {
                Image(systemName: busy && isPreparingResources ? "gearshape" : "arrow.down")
                    .accessibilityHidden(true)
                if busy {
                    Text(isPreparingResources ? "正在准备资源" : (fraction == nil ? "正在获取清单" : "正在下载"))
                    Spacer(minLength: 8)
                    if let percent {
                        Text("\(percent)%").monospacedDigit()
                    } else {
                        ProgressView().tint(.white)
                            .accessibilityHidden(true)
                    }
                } else {
                    #if LECM_DEVICE_PREPARE
                    Text("下载并准备资源")
                    #else
                    Text("下载游戏资源")
                    #endif
                }
            }
            .font(.headline)
            .foregroundStyle(busy ? Color.white : canvas)
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .frame(maxWidth: .infinity, minHeight: 58)
            .background {
                if busy {
                    GeometryReader { proxy in
                        Rectangle().fill(accent.opacity(0.12))
                            .overlay(alignment: .leading) {
                                Rectangle().fill(accent.opacity(0.50))
                                    .frame(width: proxy.size.width * CGFloat(fraction ?? 0))
                            }
                    }
                } else {
                    accent
                }
            }
            .clipShape(shape)
            .overlay { shape.strokeBorder(accent.opacity(0.28), lineWidth: 1) }
            .contentShape(shape)
            .accessibilityElement(children: .combine)
        }
        .buttonStyle(.plain)
        .disabled(!canStartDownload)
    }

    // The downloader reports verified files (including reused ones), not bytes.
    // The assembly step only starts after all downloads have been verified.
    private var downloadProgress: (fraction: Double, percent: Int)? {
        if isPreparingResources { return (1, 100) }
        guard let counts, counts.totalFiles > 0 else { return nil }
        let verified = Double(min(counts.totalFiles, max(0, counts.verifiedFiles)))
        let total = Double(counts.totalFiles)
        return (verified / total, Int(verified * 100 / total))
    }

    private var settings: some View {
        VStack(alignment: .leading, spacing: 16) {
            heading("设置", "管理离线档案、画面和触控。")

            VStack(alignment: .leading, spacing: 10) {
                Text("离线档案").font(.headline)
                Text("未登录 Microsoft 时，开始游戏会使用所选昵称。离线档案不替代 Microsoft 登录。")
                    .font(.footnote).foregroundStyle(.secondary)
                if let profiles, let active = profiles.selected {
                    Menu {
                        ForEach(profiles.profiles) { profile in
                            Button { selectProfile(profile.id) } label: {
                                if profile.id == active.id {
                                    Label(profile.name, systemImage: "checkmark")
                                } else {
                                    Text(profile.name)
                                }
                            }
                        }
                    } label: {
                        Label("当前：\(active.name)", systemImage: "person.crop.circle")
                    }
                }
                Button {
                    nickname = ""
                    profileError = nil
                    creatingProfile = true
                } label: {
                    Label("新建离线档案", systemImage: "person.badge.plus")
                }
                .buttonStyle(.bordered)
                .disabled(profiles == nil)
                if profiles == nil {
                    Text("离线档案读取失败，已保留原数据并暂停编辑。").font(.footnote)
                } else if let profileError { Text(profileError).font(.footnote).foregroundStyle(.secondary) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(18)
            .background(panel, in: RoundedRectangle(cornerRadius: 18))

            #if LECM_ENGINE_DIRECT_START
            LauncherGraphicsPanel(restoreNotification: .lecmLauncherRestored)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(18)
                .background(panel, in: RoundedRectangle(cornerRadius: 18))

            LauncherTouchSensitivityPanel(restoreNotification: .lecmLauncherRestored)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(18)
                .background(panel, in: RoundedRectangle(cornerRadius: 18))
            #endif

            VStack(alignment: .leading, spacing: 14) {
                LabeledContent("目标版本", value: ResourceProbe.targetVersion)
                Divider()
                LabeledContent("Metal", value: hasMetal ? "系统可用" : "未检测到")
                Divider()
                LabeledContent(
                    "Rust 接口",
                    value: lecm_runtime_accepts_abi(1) == 1 ? "ABI \(lecm_runtime_abi_version())" : "不兼容"
                )
                Divider()
                #if LECM_ENGINE_COLD_START || LECM_ENGINE_DIRECT_START
                LabeledContent("游戏入口", value: "Horizon 直启")
                #else
                LabeledContent("游戏入口", value: "尚未接入")
                #endif
            }
            .padding(18)
            .background(panel, in: RoundedRectangle(cornerRadius: 18))

            if let website = URL(string: "https://leclove.cn") {
                Link(destination: website) {
                    HStack(spacing: 12) {
                        Image(systemName: "globe")
                            .font(.title3)
                            .foregroundStyle(accent)
                            .accessibilityHidden(true)
                        VStack(alignment: .leading, spacing: 4) {
                            Text("访问 LECM 官网").font(.headline)
                            Text("leclove.cn").font(.footnote).foregroundStyle(.secondary)
                        }
                        Spacer(minLength: 8)
                        Image(systemName: "arrow.up.right")
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(accent)
                            .accessibilityHidden(true)
                    }
                    .foregroundStyle(.primary)
                    .padding(18)
                    .background(panel, in: RoundedRectangle(cornerRadius: 18))
                    .contentShape(RoundedRectangle(cornerRadius: 18))
                }
                .buttonStyle(.plain)
                .accessibilityHint("在浏览器中打开")
            }
        }
    }

    private var downloadIntent: String { "LECM.pendingResources." + ResourceProbe.targetVersion }

    private func resumeDownloadIfNeeded() {
        if UIApplication.shared.applicationState == .active,
           UserDefaults.standard.bool(forKey: downloadIntent) {
            startDownload()
        }
    }

    private func startDownload() {
        guard canStartDownload else { return }
        UserDefaults.standard.set(true, forKey: downloadIntent)
        counts = nil
        downloadText = "正在获取并验证 \(ResourceProbe.targetVersion) 版本清单。"
        download = Task { @MainActor in
            defer {
                UserDefaults.standard.removeObject(forKey: downloadIntent)
                download = nil
            }
            do {
                let base = try FileManager.default.url(
                    for: .applicationSupportDirectory, in: .userDomainMask,
                    appropriateFor: nil, create: true
                )
                var cache = base.appendingPathComponent("LECM", isDirectory: true)
                    .appendingPathComponent("Downloads", isDirectory: true)
                    .appendingPathComponent(ResourceProbe.targetVersion, isDirectory: true)
                try FileManager.default.createDirectory(at: cache, withIntermediateDirectories: true)
                var policy = URLResourceValues()
                policy.isExcludedFromBackup = true
                try cache.setResourceValues(policy)
                try await OfficialResourceDownloader().run(to: cache) { progress in
                    await MainActor.run {
                        counts = progress
                        downloadText = "正在下载或核验已有文件。系统可在后台继续已排队的下载。"
                    }
                }
                #if LECM_DEVICE_PREPARE
                try Task.checkCancellation()
                if UIApplication.shared.applicationState != .active {
                    downloadText = "已下载并校验。回到前台后将自动生成资源。"
                    for await _ in NotificationCenter.default.notifications(named: UIApplication.didBecomeActiveNotification) {
                        if UIApplication.shared.applicationState == .active { break }
                    }
                    try Task.checkCancellation()
                }
                assemblingResources = true
                counts = nil
                downloadText = "正在这台 iPhone 上生成资源，请保持 LECM 在前台。"
                defer { assemblingResources = false }
                do {
                    try await DeviceResourceAssembly.prepare(cache: cache, appSupport: base)
                    #if LECM_ENGINE_COLD_START || LECM_ENGINE_DIRECT_START
                    downloadText = "资源已准备好。回到主页即可开始游戏。"
                    #else
                    downloadText = "手机端资源已准备。此预览版还不能启动游戏。"
                    #endif
                } catch {
                    downloadText = "下载已保留；资源准备未完成：\(error.localizedDescription)"
                }
                #else
                downloadText = "原始文件已下载并校验。尚未生成 Horizon 可用的资源。"
                #endif
            } catch {
                downloadText = Task.isCancelled
                    ? "已停止。下次会核验并复用已下载的文件。"
                    : "下载未完成：\(error.localizedDescription)"
            }
        }
    }

    private func promptForInitialProfileIfNeeded() {
        guard !initialProfilePromptShown,
              profiles?.profiles.isEmpty == true else { return }
        initialProfilePromptShown = true
        nickname = ""
        profileError = nil
        creatingProfile = true
    }

    private func addProfile() {
        updateProfiles { try $0.add(nickname) }
        if profileError != nil {
            page = .settings
        }
    }

    private func selectProfile(_ id: UUID) {
        updateProfiles { $0.select(id) }
    }

    private func updateProfiles(_ edit: (inout LocalPlayerProfiles) throws -> Void) {
        guard var store = profiles else { return }
        do {
            try edit(&store)
            profileData = try JSONEncoder().encode(store)
            profileError = nil
        } catch {
            profileError = error.localizedDescription
        }
    }

    private func heading(_ title: String, _ detail: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .font(.largeTitle.weight(.bold))
                .accessibilityAddTraits(.isHeader)
            Text(detail)
                .font(.callout)
                .foregroundStyle(.secondary)
        }
    }
}

#if LECM_ENGINE_DIRECT_START
private extension Notification.Name {
    static let lecmLauncherRestored = Notification.Name("dev.lecm.launcher.host-restored")
}

@MainActor
private enum DirectLauncherPresentation {
    static var hosting: UIHostingController<Launcher>?
    static var wantsPortrait = true

    static func requestOrientation(portrait: Bool) {
        wantsPortrait = portrait
        // Let the winit controller publish its new supported mask and finish
        // attaching the window before requesting scene geometry.
        DispatchQueue.main.async {
            guard Self.wantsPortrait == portrait, let parent = Self.hosting?.parent else { return }
            if #available(iOS 16.0, *) {
                parent.setNeedsUpdateOfSupportedInterfaceOrientations()
                // The pinned legacy winit backend can have a window with no
                // UIWindowScene. Its controller mask still governs rotation;
                // do not select another scene or use UIDevice orientation KVC.
                guard let scene = parent.viewIfLoaded?.window?.windowScene else { return }
                scene.requestGeometryUpdate(
                    .iOS(interfaceOrientations: portrait ? .portrait : .landscape)
                ) { error in
                    NSLog("LECM orientation request was declined: %@", String(describing: error))
                }
            }
            // Older UIKit falls back to the vendored winit orientation setter's
            // attemptRotationToDeviceOrientation; app minimum is iOS 16.
        }
    }
}

/// The raw parent is borrowed from a retained winit Window. Only its child
/// hierarchy changes here; do not replace the root controller or Metal view.
@MainActor
@_cdecl("lecm_swift_mount_launcher")
func lecmSwiftMountLauncher(_ rawParent: UnsafeMutableRawPointer?) -> Int32 {
    guard let rawParent, DirectLauncherPresentation.hosting == nil else { return 0 }
    let parent = Unmanaged<UIViewController>.fromOpaque(rawParent).takeUnretainedValue()
    let hosting = UIHostingController(rootView: Launcher())
    hosting.overrideUserInterfaceStyle = .dark
    parent.addChild(hosting)
    guard let view = hosting.view else {
        hosting.removeFromParent()
        return 0
    }
    view.translatesAutoresizingMaskIntoConstraints = false
    parent.view.addSubview(view)
    NSLayoutConstraint.activate([
        view.leadingAnchor.constraint(equalTo: parent.view.leadingAnchor),
        view.trailingAnchor.constraint(equalTo: parent.view.trailingAnchor),
        view.topAnchor.constraint(equalTo: parent.view.topAnchor),
        view.bottomAnchor.constraint(equalTo: parent.view.bottomAnchor),
    ])
    hosting.didMove(toParent: parent)
    DirectLauncherPresentation.hosting = hosting
    DirectLauncherPresentation.requestOrientation(portrait: true)
    return 1
}

@MainActor
@_cdecl("lecm_swift_set_launcher_visible")
func lecmSwiftSetLauncherVisible(_ show: Int32, _ error: UnsafePointer<CChar>?) {
    guard let hosting = DirectLauncherPresentation.hosting else { return }
    hosting.view.isHidden = (show != 1)
    DirectLauncherPresentation.requestOrientation(portrait: show == 1)
    if show == 1 {
        let message = error.flatMap { String(validatingCString: $0) }
        NotificationCenter.default.post(name: .lecmLauncherRestored, object: message)
    }
}
#endif
