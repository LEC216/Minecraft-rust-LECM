#if LECM_ENGINE_DIRECT_START
import Foundation
import SwiftUI

struct LauncherTouchSensitivityPanel: View {
    private typealias Store = HorizonTouchSensitivityStore
    private typealias Axis = Store.Axis

    let restoreNotification: Notification.Name
    @State private var selected: Store.Sensitivity?
    @State private var errors: String?
    @State private var active: Set<Axis> = []
    @State private var draft: [Axis: Double] = [:]

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label("触控灵敏度", systemImage: "hand.tap").font(.headline)
            Text("下次启动游戏生效。总灵敏度和两个方向的倍率相乘，不调整按键布局。")
                .font(.footnote).foregroundStyle(.secondary)
            if selected != nil {
                slider("总灵敏度", .overall)
                slider("水平灵敏度", .horizontal)
                slider("垂直灵敏度", .vertical)
            } else {
                Button("重新读取触控设置", action: refresh).buttonStyle(.bordered)
            }
            if let errors {
                Label(errors, systemImage: "exclamationmark.circle")
                    .font(.footnote).foregroundStyle(.secondary)
            }
        }
        .onAppear(perform: refresh)
        .onDisappear {
            let pending = draft
            active.removeAll()
            for (axis, value) in pending { save(axis, value: value) }
        }
        .onReceive(NotificationCenter.default.publisher(for: restoreNotification)) { _ in refresh() }
    }

    private func slider(_ title: LocalizedStringKey, _ axis: Axis) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(title)
                Spacer()
                Text(value(axis).formatted(.percent.precision(.fractionLength(0))))
                    .monospacedDigit().foregroundStyle(.secondary)
            }
            Slider(value: Binding(
                get: { value(axis) },
                set: { newValue in
                    if active.contains(axis) {
                        draft[axis] = newValue
                    } else {
                        // Assistive controls may adjust without a touch gesture.
                        save(axis, value: newValue)
                    }
                }
            ), in: Store.range, step: 0.05) { editing in
                if editing {
                    active.insert(axis)
                } else {
                    active.remove(axis)
                    if let newValue = draft.removeValue(forKey: axis) { save(axis, value: newValue) }
                }
            }
            .accessibilityLabel(Text(title))
        }
    }

    private func value(_ axis: Axis) -> Double { draft[axis] ?? selected?[axis] ?? 1 }

    private func store() throws -> Store {
        let support = try FileManager.default.url(
            for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true
        )
        return Store(gameDirectory: LaunchDirectories.gameDataDirectory(in: support))
    }

    private func refresh() {
        do {
            selected = try store().load()
            errors = nil
        } catch {
            selected = nil
            errors = "无法读取触控灵敏度。未改动已有布局。"
        }
    }

    private func save(_ axis: Axis, value: Double) {
        draft.removeValue(forKey: axis)
        do {
            try store().set(axis, to: value)
        } catch {
            errors = "灵敏度未能保存。请检查空间或重试。"
            return
        }
        refresh()
    }
}
#endif
