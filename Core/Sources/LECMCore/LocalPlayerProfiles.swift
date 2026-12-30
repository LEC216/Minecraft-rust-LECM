import Foundation

/// Persistent launcher-local nicknames, not Microsoft sessions or ownership.
public struct LocalPlayerProfiles: Codable {
    public struct Profile: Codable, Equatable, Identifiable {
        public let id: UUID
        public let name: String
    }

    public enum Failure: LocalizedError {
        case invalidNickname, duplicateNickname, tooManyProfiles

        public var errorDescription: String? {
            switch self {
            case .invalidNickname: return "昵称需为 3–16 位英文字母、数字或下划线。"
            case .duplicateNickname: return "这个昵称已经存在。"
            case .tooManyProfiles: return "本机最多保存 20 个离线档案。"
            }
        }
    }

    public private(set) var profiles: [Profile] = []
    public private(set) var selectedID: UUID?
    public var selected: Profile? { profiles.first { $0.id == selectedID } }

    public init() {}

    @discardableResult
    public mutating func add(_ nickname: String) throws -> Profile {
        let name = nickname.trimmingCharacters(in: .whitespacesAndNewlines)
        guard (3...16).contains(name.utf8.count), name.utf8.allSatisfy({
            (48...57).contains($0) || (65...90).contains($0) || (97...122).contains($0) || $0 == 95
        }) else { throw Failure.invalidNickname }
        guard !profiles.contains(where: { $0.name.lowercased() == name.lowercased() }) else {
            throw Failure.duplicateNickname
        }
        guard profiles.count < 20 else { throw Failure.tooManyProfiles }
        let profile = Profile(id: UUID(), name: name)
        profiles.append(profile)
        selectedID = profile.id
        return profile
    }

    public mutating func select(_ id: UUID) {
        guard profiles.contains(where: { $0.id == id }) else { return }
        selectedID = id
    }
}
