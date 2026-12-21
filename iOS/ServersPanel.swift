#if LECM_ENGINE_DIRECT_START
import Foundation
import SwiftUI

private struct SavedServer: Codable, Identifiable, Hashable, Sendable {
    var id = UUID()
    let name: String
    let address: String

    nonisolated static func validAddress(_ address: String) -> Bool {
        let bytes = address.utf8
        guard (1...255).contains(bytes.count), let first = bytes.first,
              first == 91 || asciiLetterOrDigit(first),
              bytes.allSatisfy({ asciiLetterOrDigit($0) || [45, 46, 58, 91, 93, 95].contains($0) })
        else { return false }
        if address.first == "[" {
            guard let end = address.firstIndex(of: "]"), end > address.startIndex,
                  address[address.index(after: address.startIndex)..<end].contains(":")
            else { return false }
            let rest = address[address.index(after: end)...]
            return rest.isEmpty || (rest.first == ":" && validPort(rest.dropFirst()))
        }
        guard !address.contains("["), !address.contains("]") else { return false }
        let parts = address.split(separator: ":", omittingEmptySubsequences: false)
        return parts.count == 1 || (parts.count == 2 && validPort(parts[1]))
    }

    nonisolated private static func asciiLetterOrDigit(_ byte: UInt8) -> Bool {
        (48...57).contains(byte) || (65...90).contains(byte) || (97...122).contains(byte)
    }

    nonisolated private static func validPort(_ text: Substring) -> Bool {
        guard let port = UInt16(text) else { return false }
        return port > 0
    }
}

private struct ServerStatus: Decodable, Sendable {
    let message: String
    let version: String
    let online: UInt32?
    let maximum: UInt32?
    let latency: UInt32

    nonisolated static func read(_ address: String) -> ServerStatus? {
        var output = [UInt8](repeating: 0, count: 4096)
        let length = output.withUnsafeMutableBufferPointer { data in
            address.withCString { lecm_horizon_server_status($0, address.utf8.count, data.baseAddress, data.count) }
        }
        guard length > 0, length <= output.count else { return nil }
        return try? JSONDecoder().decode(Self.self, from: Data(output.prefix(length)))
    }
}

@MainActor
struct ServersPanel: View {
    let launchStatus: String
    let canJoin: Bool
    let join: (String) -> Void
    let panelColor: Color

    @AppStorage("lecm.savedServers.v1") private var data = Data()
    @State private var creating = false
    @State private var name = ""
    @State private var address = ""
    @State private var error: String?
    @State private var pending: SavedServer?
    @State private var confirming = false
    @State private var statuses: [UUID: ServerStatus] = [:]
    @State private var unreachable: Set<UUID> = []
    @State private var refreshID = UUID()

    private var savedServers: [SavedServer]? {
        LauncherStorage.read(data, empty: [SavedServer]())
    }

    var body: some View {
        let stored = savedServers
        let servers = stored ?? []
        VStack(alignment: .leading, spacing: 16) {
            Text("服务器").font(.largeTitle.weight(.bold)).accessibilityAddTraits(.isHeader)
            Text("添加 Minecraft Java 服务器。状态查询不会加入游戏；要求正版验证的服务器需登录 Microsoft。")
                .font(.callout).foregroundStyle(.secondary)
            HStack {
                Button { name = ""; address = ""; error = nil; creating = true } label: {
                    Label("添加服务器", systemImage: "plus")
                }
                .buttonStyle(.borderedProminent)
                .disabled(stored == nil || servers.count >= 20)
                Button { refreshID = UUID() } label: {
                    Label("刷新状态", systemImage: "arrow.clockwise")
                }
                .buttonStyle(.bordered)
                .disabled(servers.isEmpty)
            }
            if stored == nil {
                Text("服务器列表读取失败，已保留原数据并暂停编辑。").foregroundStyle(.secondary)
            } else if servers.isEmpty {
                Text("还没有服务器。").foregroundStyle(.secondary)
            }
            if let error {
                Text(error).font(.footnote).foregroundStyle(.secondary)
            }
            ForEach(servers) { entry in row(entry) }
            Text(launchStatus).font(.footnote).foregroundStyle(.secondary)
        }
        .task(id: QueryID(servers: servers, refresh: refreshID)) { await queryVisibleServers(servers) }
        .alert("添加服务器", isPresented: $creating) {
            TextField("名称（可选）", text: $name)
            TextField("地址，例如 play.example.com:25565", text: $address)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .keyboardType(.URL)
            Button("取消", role: .cancel) {}
            Button("保存", action: addServer)
        }
        .alert("确认加入服务器？", isPresented: $confirming, presenting: pending) { entry in
            Button("取消", role: .cancel) { pending = nil }
            Button("加入") {
                pending = nil
                guard canJoin else { return }
                join(entry.address)
            }
        } message: { entry in
            Text("「\(entry.name)」\n\(entry.address)\n确认后将打开游戏并尝试连接。")
        }
    }

    private struct QueryID: Equatable {
        let servers: [SavedServer]
        let refresh: UUID
    }

    private func row(_ entry: SavedServer) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                Text(entry.name).font(.headline)
                Spacer()
                if let status = statuses[entry.id] {
                    Text("\(status.latency) ms").monospacedDigit()
                } else {
                    Text(unreachable.contains(entry.id) ? "无响应" : "查询中…")
                }
            }
            Text(entry.address).font(.footnote).foregroundStyle(.secondary).textSelection(.enabled)
            if let status = statuses[entry.id] {
                if !status.message.isEmpty { Text(status.message).font(.subheadline).lineLimit(3) }
                HStack {
                    if !status.version.isEmpty { Text(status.version) }
                    if let online = status.online, let maximum = status.maximum {
                        Text("\(online) / \(maximum) 人")
                    }
                }
                .font(.footnote).foregroundStyle(.secondary)
            }
            HStack {
                Button("加入") { pending = entry; confirming = true }
                    .buttonStyle(.borderedProminent)
                    .disabled(!canJoin)
                Spacer()
                Menu {
                    Button("移除", role: .destructive) {
                        guard let servers = savedServers else { return }
                        save(servers.filter { $0.id != entry.id })
                    }
                } label: {
                    Image(systemName: "ellipsis.circle").accessibilityLabel("服务器选项")
                }
            }
        }
        .padding(16)
        .background(panelColor, in: RoundedRectangle(cornerRadius: 18))
    }

    private func addServer() {
        guard let servers = savedServers else { return }
        let target = address.trimmingCharacters(in: .whitespacesAndNewlines)
        guard SavedServer.validAddress(target) else {
            error = "请输入有效的 Java 服务器地址，例如 play.example.com 或 [IPv6]:25565。"
            return
        }
        guard !servers.contains(where: { $0.address.caseInsensitiveCompare(target) == .orderedSame }) else {
            error = "这台服务器已在列表里。"
            return
        }
        guard servers.count < 20 else { error = "最多保存 20 台服务器。"; return }
        let label = name.trimmingCharacters(in: .whitespacesAndNewlines)
        save(servers + [SavedServer(name: label.isEmpty ? target : String(label.prefix(80)), address: target)])
    }

    private func save(_ entries: [SavedServer]) {
        guard let encoded = try? JSONEncoder().encode(entries) else {
            error = "服务器列表保存失败。"
            return
        }
        data = encoded
        error = nil
    }

    private func queryVisibleServers(_ entries: [SavedServer]) async {
        statuses = [:]
        unreachable = []
        // At most four queries in flight, never on the UIKit thread.
        for start in stride(from: 0, to: entries.count, by: 4) {
            guard !Task.isCancelled else { return }
            await withTaskGroup(of: (UUID, ServerStatus?).self) { group in
                for entry in entries[start..<min(start + 4, entries.count)] {
                    group.addTask {
                        guard !Task.isCancelled else { return (entry.id, nil) }
                        return (entry.id, ServerStatus.read(entry.address))
                    }
                }
                for await (id, status) in group {
                    guard !Task.isCancelled else { group.cancelAll(); break }
                    if let status { statuses[id] = status }
                    else { unreachable.insert(id) }
                }
            }
        }
    }
}
#endif
