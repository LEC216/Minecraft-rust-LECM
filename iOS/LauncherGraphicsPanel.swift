#if LECM_ENGINE_DIRECT_START
import Foundation
import SwiftUI

struct LauncherGraphicsPanel: View {
    private typealias Store = HorizonGraphicsSettingsStore
    private typealias Setting = Store.Setting
    let restoreNotification: Notification.Name

    @State private var selected: Store.Settings?
    @State private var errorText: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label("游戏画质", systemImage: "display").font(.headline)
            Text("修改会自动保存，下次启动游戏生效。")
                .font(.footnote).foregroundStyle(.secondary)
            if selected != nil {
                numberPicker("渲染距离", .renderDistance, choices: [2, 4, 6, 8, 10, 12, 16, 20, 24, 32], suffix: " 区块")
                numberPicker("模拟距离", .simulationDistance, choices: [5, 6, 8, 10, 12, 16, 20, 24, 32], suffix: " 区块")
                Text("渲染距离决定能看多远，模拟距离决定多远的区块会继续运作。")
                    .font(.footnote).foregroundStyle(.secondary)
                numberPicker("渲染分辨率", .resolutionScale, choices: [50, 60, 75, 85, 100, 125, 150, 175, 200], suffix: "%")
                numberPicker("帧率上限", .maxFps, choices: [20, 30, 40, 50, 60, 90, 120, 260], suffix: " 帧")
                Toggle("Horizon 游戏省电模式", isOn: flag(.batteryMode))
                if let settings = selected, settings[.batteryMode] == "true" {
                    Text("当前世界帧率上限为 \(settings.worldFrameCap) 帧。要超过 60 帧，请关闭此开关。它与 iPhone 低电量模式相互独立。")
                        .font(.footnote).foregroundStyle(.secondary)
                }
                Toggle("垂直同步", isOn: flag(.enableVsync))
            } else {
                Button("重新读取画质设置", action: refresh).buttonStyle(.bordered)
            }
            if let errorText {
                Label(errorText, systemImage: "exclamationmark.circle")
                    .font(.footnote).foregroundStyle(.secondary)
            }
        }
        .pickerStyle(.menu)
        .onAppear(perform: refresh)
        .onReceive(NotificationCenter.default.publisher(for: restoreNotification)) { _ in refresh() }
    }

    private func numberPicker(_ label: LocalizedStringKey, _ setting: Setting, choices: [Int], suffix: String) -> some View {
        var numbers = Set(choices)
        if let value = selected?[setting], let number = Int(value) { numbers.insert(number) }
        let values = numbers.sorted()
        return HStack {
            Text(label).accessibilityHidden(true)
            Spacer(minLength: 12)
            Picker(label, selection: choice(setting)) {
                ForEach(values, id: \.self) { number in
                    Text(number >= 260 && setting == .maxFps ? "不限" : String(number) + suffix)
                        .tag(String(number))
                }
            }
            .labelsHidden()
            .accessibilityLabel(Text(label))
        }
    }

    private func choice(_ setting: Setting) -> Binding<String> {
        Binding(get: { selected?[setting] ?? "" }, set: { save(setting, value: $0) })
    }

    private func flag(_ setting: Setting) -> Binding<Bool> {
        Binding(get: { selected?[setting] == "true" }, set: { save(setting, value: String($0)) })
    }

    private func store() throws -> Store {
        let support = try FileManager.default.url(
            for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true
        )
        return Store(gameDirectory: LaunchDirectories.gameDataDirectory(in: support))
    }

    private func refresh() {
        do {
            selected = try store().load()
            errorText = nil
        } catch {
            selected = nil
            errorText = "无法读取游戏画质设置。未改动原文件。"
        }
    }

    private func save(_ setting: Setting, value: String) {
        do {
            try store().set(setting, to: value)
        } catch {
            errorText = "画质设置未能保存。请检查空间或重试。"
            return
        }
        refresh()
    }
}
#endif
