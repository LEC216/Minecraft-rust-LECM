#if LECM_ENGINE_DIRECT_START
import Darwin
import Foundation
import SwiftUI

@MainActor
struct ResourceAddOnCards: View {
    let cardColor: Color
    let modImportStatus: String?
    let shaderImportStatus: String?
    @Environment(\.scenePhase) private var scenePhase
    @State private var mods = Inbox.loading
    @State private var shaders = Inbox.loading

    private enum Inbox {
        case loading
        case files([String])
        case unavailable

        init(_ names: [String]?) {
            self = names.map(Self.files) ?? .unavailable
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            card("模组", icon: "shippingbox") {
                Text("已内置 AppleSkin、一键传送和 OP 管理，首次启动会自动准备；已有模组和启停设置不会被覆盖。").font(.footnote).foregroundStyle(.secondary)
                Text("将信任的 .hmod 放到「文件 → 我的 iPhone → LECM → Mods」。下次开始游戏时自动检查，新的兼容模组会启用。")
                    .font(.footnote).foregroundStyle(.secondary)
                if let modImportStatus {
                    Text(modImportStatus).font(.footnote).foregroundStyle(.secondary)
                }
                inboxList("Mods 中的模组", inbox: mods, icon: "shippingbox")
            }

            card("光影", icon: "sparkles") {
                Text("将 .hshader 或 .zip 放到「文件 → 我的 iPhone → LECM → Shaderpacks」。下次启动时同步，在游戏的「选项 → 视频设置 → 光影包」选择。")
                    .font(.footnote).foregroundStyle(.secondary)
                Text("能否启用取决于光影与当前引擎、Metal 的兼容性。")
                    .font(.footnote).foregroundStyle(.secondary)
                if let shaderImportStatus {
                    Text(shaderImportStatus).font(.footnote).foregroundStyle(.secondary)
                }
                inboxList("Shaderpacks 中的光影", inbox: shaders, icon: "sparkles")
            }
        }
        .task { await refreshInboxes() }
        .onChange(of: scenePhase) { phase in
            if phase == .active { Task { await refreshInboxes() } }
        }
    }

    private func card<Content: View>(
        _ title: String, icon: String, @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Label(title, systemImage: icon)
                .font(.headline)
                .accessibilityAddTraits(.isHeader)
            content()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(18)
        .background(cardColor, in: RoundedRectangle(cornerRadius: 18))
    }

    private func inboxList(_ title: String, inbox: Inbox, icon: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.subheadline.weight(.semibold))
            switch inbox {
            case .loading:
                Text("正在读取…").font(.footnote).foregroundStyle(.secondary)
            case .files(let names) where names.isEmpty:
                Text("暂无文件").font(.footnote).foregroundStyle(.secondary)
            case .files(let names):
                ForEach(names, id: \.self) { name in
                    Label(name, systemImage: icon).font(.footnote).lineLimit(2)
                }
            case .unavailable:
                Text("无法读取此文件夹，请检查「文件」App 中的 LECM 目录。")
                    .font(.footnote).foregroundStyle(.secondary)
            }
        }
    }

    private func refreshInboxes() async {
        let entries = await Task.detached(priority: .utility) {
            let mods = try? WasmSandboxTest.files(ext: "hmod")
            let shaders = try? WasmSandboxTest.shaderFiles()
            return (mods, shaders)
        }.value
        guard !Task.isCancelled else { return }
        mods = Inbox(entries.0)
        shaders = Inbox(entries.1)
    }
}

enum WasmSandboxTest {
    private static let maxHmodBytes = 32 * 1024 * 1024
    private enum FileFailure: Error { case unavailable, tooLarge }

    private static let preinstallLock = NSLock()
    private static let preinstallReceiptKey = "LECM.bundledModSeed.v1"

    static func prepareInboxes() {
        _ = try? directory()
        _ = try? directory(named: "Shaderpacks")
        _ = seedBundledMods()
    }

    private static func seedBundledMods() -> [String] {
        preinstallLock.lock()
        defer { preinstallLock.unlock() }
        guard let root = Bundle.main.resourceURL?.appendingPathComponent("BundledMods", isDirectory: true),
              FileManager.default.fileExists(atPath: root.path),
              let inbox = try? directory() else { return [] }
        let defaults = UserDefaults.standard
        let recorded = Set(defaults.stringArray(forKey: preinstallReceiptKey) ?? [])
        let result = BundledModSeed.seed(bundle: root, inbox: inbox, recorded: recorded)
        defaults.set(result.recorded.sorted(), forKey: preinstallReceiptKey)
        return result.issues
    }

    private static func directory(named name: String = "Mods") throws -> URL {
        let documents = try FileManager.default.url(
            for: .documentDirectory, in: .userDomainMask, appropriateFor: nil, create: true
        )
        let mods = documents.appendingPathComponent(name, isDirectory: true)
        try FileManager.default.createDirectory(at: mods, withIntermediateDirectories: true)
        let values = try mods.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey])
        guard values.isDirectory == true, values.isSymbolicLink != true else { throw FileFailure.unavailable }
        return mods
    }

    static func files(ext: String) throws -> [String] {
        let inbox = try directory()
        var names = try files(in: inbox, extensions: [ext])
        if ext.lowercased() == "hmod" {
            // The fixed five prepared entries remain visible even when the
            // user's shared inbox reaches its bounded enumeration limit.
            for name in BundledModSeed.packageNames where !names.contains(name) {
                let url = inbox.appendingPathComponent(name, isDirectory: false)
                if let values = try? url.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey]),
                   values.isRegularFile == true, values.isSymbolicLink != true {
                    names.append(name)
                }
            }
        }
        return names.sorted()
    }

    static func shaderFiles() throws -> [String] {
        try files(in: directory(named: "Shaderpacks"), extensions: ["hshader", "zip"])
    }

    private static func files(in folder: URL, extensions: Set<String>) throws -> [String] {
        let keys: Set<URLResourceKey> = [.isRegularFileKey, .isSymbolicLinkKey]
        guard let enumerator = FileManager.default.enumerator(
            at: folder, includingPropertiesForKeys: Array(keys),
            options: [.skipsSubdirectoryDescendants, .skipsHiddenFiles, .skipsPackageDescendants]
        ) else { throw FileFailure.unavailable }
        var matches: [String] = []
        // Don't enumerate an unbounded shared directory on the UI thread.
        for _ in 0..<256 {
            guard let url = enumerator.nextObject() as? URL else { break }
            guard extensions.contains(url.pathExtension.lowercased()),
                  let values = try? url.resourceValues(forKeys: keys),
                  values.isRegularFile == true, values.isSymbolicLink != true else { continue }
            matches.append(url.lastPathComponent)
            if matches.count == 32 { break }
        }
        return matches.sorted()
    }

    private static func validName(_ name: String, ext: String) -> Bool {
        !name.isEmpty && !name.hasPrefix(".") && name.utf8.count <= 180
            && !name.contains("/") && !name.contains("\\") && !name.contains(":")
            && !name.unicodeScalars.contains(where: { CharacterSet.controlCharacters.contains($0) })
            && (name as NSString).pathExtension.lowercased() == ext
    }

    private static func read(_ url: URL, limit: Int) throws -> Data {
        guard url.isFileURL else { throw FileFailure.unavailable }
        let fd = url.withUnsafeFileSystemRepresentation { path in
            guard let path else { return Int32(-1) }
            return Darwin.open(path, O_RDONLY | O_CLOEXEC | O_NOFOLLOW | O_NONBLOCK)
        }
        guard fd >= 0 else { throw FileFailure.unavailable }
        let handle = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
        defer { try? handle.close() }
        var info = stat()
        guard fstat(fd, &info) == 0, (Int32(info.st_mode) & Int32(S_IFMT)) == Int32(S_IFREG) else {
            throw FileFailure.unavailable
        }
        guard info.st_size >= 0, info.st_size <= Int64(limit) else { throw FileFailure.tooLarge }
        var bytes = Data()
        while bytes.count <= limit {
            let maxRead = min(64 * 1024, limit + 1 - bytes.count)
            guard let chunk = try handle.read(upToCount: maxRead), !chunk.isEmpty else { return bytes }
            bytes.append(chunk)
        }
        throw FileFailure.tooLarge
    }

    private enum ImportFailure: String, Error {
        case invalid = "模组格式无效或不兼容"
        case foundDifferent = "已有同 ID 的不同版本，未覆盖"
        case notDiscovered = "游戏无法识别模组"
        case missingPath = "无法取得游戏的模组目录"
    }

    private static func installedDirectory() throws -> URL {
        var path = [CChar](repeating: 0, count: Int(PATH_MAX))
        let directoryPath = path.withUnsafeMutableBufferPointer { buffer -> String? in
            guard let pointer = buffer.baseAddress,
                  lecm_hmod_directory(pointer, buffer.count) == 1 else { return nil }
            return String(validatingUTF8: pointer)
        }
        guard let directoryPath else { throw ImportFailure.missingPath }
        let installed = URL(fileURLWithPath: directoryPath, isDirectory: true)
        try FileManager.default.createDirectory(at: installed, withIntermediateDirectories: true)
        let info = try installed.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey])
        guard info.isDirectory == true, info.isSymbolicLink != true else { throw FileFailure.unavailable }
        return installed
    }

    private static func validateAndInstall(_ name: String, from inbox: URL, to installed: URL) throws -> String {
        guard validName(name, ext: "hmod") else { throw ImportFailure.invalid }
        let data = try read(inbox.appendingPathComponent(name, isDirectory: false), limit: maxHmodBytes)
        let stage = installed.appendingPathComponent(".mod-import-\(UUID().uuidString)", isDirectory: false)
        try data.write(to: stage, options: .withoutOverwriting)
        defer { try? FileManager.default.removeItem(at: stage) }
        var id = [CChar](repeating: 0, count: 65)
        let status = stage.path.withCString { path in
            name.withCString { displayName in
                id.withUnsafeMutableBufferPointer { buffer in
                    lecm_hmod_check(path, displayName, buffer.baseAddress, buffer.count)
                }
            }
        }
        guard status == 0 || status == 1 else { throw ImportFailure.invalid }
        let key = id.withUnsafeBufferPointer { buffer in
            buffer.baseAddress.flatMap { String(validatingUTF8: $0) } ?? ""
        }
        guard (1...64).contains(key.utf8.count), key.utf8.allSatisfy({
            (97...122).contains($0) || (48...57).contains($0) || $0 == 95
        }) else { throw ImportFailure.invalid }

        let destination = installed.appendingPathComponent(key + ".hmod", isDirectory: false)
        // Preserve any existing package, including a prior manually imported copy.
        let exists = FileManager.default.fileExists(atPath: destination.path)
        if exists {
            guard try read(destination, limit: maxHmodBytes) == data else { throw ImportFailure.foundDifferent }
        } else {
            try FileManager.default.moveItem(at: stage, to: destination)
        }
        guard key.withCString({ lecm_hmod_discoverable($0) }) == 1 else {
            if !exists { try? FileManager.default.removeItem(at: destination) }
            throw ImportFailure.notDiscovered
        }
        return key
    }

    static func syncMods() -> String? {
        do {
            let seedIssues = seedBundledMods()
            let names = BundledModSeed.orderForImport(try files(ext: "hmod"))
            guard !names.isEmpty else {
                return seedIssues.isEmpty ? nil : "部分内置模组准备失败，下次启动会重试。"
            }
            let inbox = try directory()
            let installed = try installedDirectory()
            let settings = installed.deletingLastPathComponent().appendingPathComponent("horizon-mods.txt")
            let defaults = UserDefaults.standard
            let receiptKey = "LECM.autoEnabledHmodIDs.v1"
            var seen = Set(defaults.stringArray(forKey: receiptKey) ?? [])
            var validated = Set<String>()
            var issues: [String] = seedIssues.map { "\($0)：内置包准备失败" }
            for name in names {
                do { validated.insert(try validateAndInstall(name, from: inbox, to: installed)) }
                catch let failure as ImportFailure { issues.append("\(name)：\(failure.rawValue)") }
                catch FileFailure.tooLarge { issues.append("\(name)：超过 32 MiB") }
                catch { issues.append("\(name)：无法读取或保存") }
            }

            let fresh = validated.subtracting(seen)
            var added = 0
            if !fresh.isEmpty {
                let existing: String
                if FileManager.default.fileExists(atPath: settings.path) {
                    let data = try read(settings, limit: 1024 * 1024)
                    guard let text = String(data: data, encoding: .utf8) else { throw FileFailure.unavailable }
                    existing = text
                } else {
                    existing = ""
                }
                // Horizon uses the same file at resource initialization and in-world runtime.
                // Honor any existing On/Off choice and preserve key binds and unknown settings.
                let explicit = Set(existing.split(whereSeparator: { $0.isNewline }).compactMap { line -> String? in
                    let parts = line.split(separator: ":", maxSplits: 1)
                    guard parts.count == 2 else { return nil }
                    let key = parts[0].trimmingCharacters(in: .whitespaces)
                    let setting = parts[1].trimmingCharacters(in: .whitespaces)
                    guard key.hasPrefix("mod."), setting == "true" || setting == "false" else { return nil }
                    return String(key.dropFirst(4))
                })
                let add = fresh.subtracting(explicit).sorted()
                if !add.isEmpty {
                    let lineBreak = existing.isEmpty || existing.last?.isNewline == true ? "" : "\n"
                    let toggles = add.map { "mod.\($0):true\n" }.joined()
                    try (existing + lineBreak + toggles).write(to: settings, atomically: true, encoding: .utf8)
                    added = add.count
                }
                seen.formUnion(fresh)
                // A mod that the player disables later is not re-enabled on the next scan.
                defaults.set(seen.sorted(), forKey: receiptKey)
            }
            var summary = "已识别 \(validated.count) 个模组，本次自动启用 \(added) 个。"
            if !issues.isEmpty {
                summary += "未处理 \(issues.count) 个：" + issues.prefix(2).joined(separator: "；")
            }
            return summary
        } catch {
            return "未能完成模组自动导入。原文件仍在 Mods 文件夹，可在下次启动重试。"
        }
    }

    static func syncShaders() -> String? {
        do {
            let names = try shaderFiles()
            guard !names.isEmpty else { return nil }
            let inbox = try directory(named: "Shaderpacks")
            let support = try FileManager.default.url(
                for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true
            )
            let game = LaunchDirectories.gameDataDirectory(in: support)
            let target = game.appendingPathComponent("shaderpacks", isDirectory: true)
            let manager = FileManager.default
            try manager.createDirectory(at: target, withIntermediateDirectories: true)
            let info = try target.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey])
            guard info.isDirectory == true, info.isSymbolicLink != true else { throw FileFailure.unavailable }
            var copied = 0
            var existing = 0
            var issues = 0
            for name in names {
                do {
                    let extensionName = (name as NSString).pathExtension.lowercased()
                    guard ["hshader", "zip"].contains(extensionName),
                          validName(name, ext: extensionName) else {
                        throw FileFailure.unavailable
                    }
                    // Horizon's shader catalog discovers folders and `.hshader` archives.
                    // The launcher inbox also accepts .hshader, so normalize that
                    // Preserve the Horizon extension so the in-game catalog can find it.
                    let normalized = (name as NSString).deletingPathExtension + "." + extensionName
                    let destination = target.appendingPathComponent(normalized, isDirectory: false)
                    // Keep archives intact; game validation and activation remain separate.
                    let limit = extensionName == "hshader" ? 16 * 1024 * 1024 : 64 * 1024 * 1024
                    let data = try read(inbox.appendingPathComponent(name, isDirectory: false), limit: limit)
                    guard !data.isEmpty else { throw FileFailure.unavailable }
                    if manager.fileExists(atPath: destination.path),
                       let old = try? Data(contentsOf: destination), old == data {
                        existing += 1
                        continue
                    }
                    let stage = target.appendingPathComponent(".shader-import-\(UUID().uuidString)", isDirectory: false)
                    try data.write(to: stage, options: .withoutOverwriting)
                    defer { try? manager.removeItem(at: stage) }
                    if manager.fileExists(atPath: destination.path) {
                        try manager.removeItem(at: destination)
                    }
                    try manager.moveItem(at: stage, to: destination)
                    copied += 1
                } catch {
                    issues += 1
                }
            }
            var status = "已同步 \(copied) 个光影包；同名且未变化 \(existing) 个。"
            if issues > 0 { status += "跳过 \(issues) 个不可读、空或超出大小限制的文件。" }
            return status
        } catch {
            return "无法同步光影。原文件仍在 Shaderpacks，可在下次启动重试。"
        }
    }

}
#endif
