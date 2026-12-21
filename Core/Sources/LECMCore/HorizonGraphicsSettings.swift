import Foundation

/// Edits Horizon's own files, not a second preferences store. The pinned iOS
/// host re-reads these files from the writable game root on every Start.
public struct HorizonGraphicsSettingsStore {
    public enum Setting: String, CaseIterable {
        case renderDistance, simulationDistance, maxFps, enableVsync, renderClouds, particles
        case resolutionScale, batteryMode, weather, animatedTextures

        fileprivate var file: SettingsFile {
            switch self {
            case .renderDistance, .simulationDistance, .maxFps, .enableVsync, .renderClouds, .particles:
                return .options
            default:
                return .graphics
            }
        }

        fileprivate func readValue(_ text: String) -> String? {
            let value = text.trimmingCharacters(in: .whitespacesAndNewlines)
            switch self {
            case .renderDistance:
                guard let n = Int(value), (2...128).contains(n) else { return nil }
                return String(n)
            case .simulationDistance:
                guard let n = Int(value), (5...32).contains(n) else { return nil }
                return String(n)
            case .maxFps:
                guard let n = Int(value), (10...260).contains(n) else { return nil }
                return String(n / 10 * 10)
            case .resolutionScale:
                guard let n = UInt32(value) else { return nil }
                return String(min(200, max(50, n)))
            case .particles:
                guard let n = Int32(value) else { return nil }
                return String((n % 3 + 3) % 3)
            case .renderClouds:
                switch value {
                case "false", "\"false\"": return "false"
                case "fast", "\"fast\"": return "fast"
                case "true", "\"true\"": return "true"
                default: return nil
                }
            case .enableVsync, .batteryMode, .weather, .animatedTextures:
                return value == "true" || value == "false" ? value : nil
            }
        }

        fileprivate func writeValue(_ value: String) -> String? {
            guard readValue(value) == value else { return nil }
            return self == .renderClouds ? "\"\(value)\"" : value
        }
    }

    public struct Settings {
        /// Configured cap during active gameplay, before any device or idle throttling.
        var worldFrameCap: Int {
            let requested = Int(self[.maxFps]) ?? 60
            return self[.batteryMode] == "true" ? min(requested, 60) : requested
        }

        fileprivate var values: [Setting: String]
        public subscript(_ setting: Setting) -> String { values[setting]! }
    }

    public enum StorageError: Error {
        case invalidValue
    }

    fileprivate enum SettingsFile: String, CaseIterable {
        case options = "options.txt"
        case graphics = "horizon-graphics.txt"

        // Shared with the embedded Horizon first-run configuration at build time.
        var firstRun: String {
            switch self {
            case .options:
                return "version:5023\nrenderDistance:12\nsimulationDistance:8\nmaxFps:60\nrenderClouds:\"fast\"\nfov:0.25\nenableVsync:false\nguiScale:0\ngamma:0.5\nentityDistanceScaling:0.75\nao:true\nmipmapLevels:2\nbiomeBlendRadius:1\nparticles:0\nentityShadows:true\ncutoutLeaves:true\nimprovedTransparency:false\ngraphicsPreset:\"custom\"\ntextureFiltering:2\nmaxAnisotropyBit:3\ncloudRange:128\nweatherRadius:8\nbobView:true\nfullscreen:true\nchunkSectionFadeInTime:0.75\nvignette:true\nshowAutosaveIndicator:true\nattackIndicator:1\ninactivityFpsLimit:\"minimized\"\nprioritizeChunkUpdates:0\nmenuBackgroundBlurriness:5\n"
            case .graphics:
                return "preset:custom\nresolutionScale:100\nbatteryMode:false\nanimatedTextures:true\nditherCutoutMips:false\nfxaa:false\ntaa:false\nsky:true\nfog:true\nweather:true\nshadowCache:false\nlodDistance:0\nfarDetail:full\ncaveCulling:true\nentityCulling:false\nchunkUpdates:0\nuploadBudgetKiB:0\nscreenshotQuality:1\npresentMode:mailbox\nframePacing:precise\nworkers:0\noverlay:off\n"
            }
        }

        var parserDefaults: [Setting: String] {
            switch self {
            case .options:
                return [
                    .renderDistance: "12", .simulationDistance: "12", .maxFps: "120",
                    .enableVsync: "true", .renderClouds: "true", .particles: "0",
                ]
            case .graphics:
                return [
                    .resolutionScale: "100", .batteryMode: "false", .weather: "true", .animatedTextures: "true",
                ]
            }
        }

        func key(_ text: String) -> String {
            // OptionsFile uses exact keys, while Graphics::parse trims keys.
            self == .graphics ? text.trimmingCharacters(in: .whitespacesAndNewlines) : text
        }
    }

    private let gameDirectory: URL

    public init(gameDirectory: URL) {
        self.gameDirectory = gameDirectory
    }

    public func load() throws -> Settings {
        var values: [Setting: String] = [:]
        for file in SettingsFile.allCases {
            let document = try read(file)
            let defaults = file.parserDefaults
            var current = defaults
            for line in document.lines {
                guard
                    let (key, text) = line.entry(file),
                    let setting = Setting(rawValue: key), setting.file == file
                else { continue }
                if let value = setting.readValue(text) {
                    current[setting] = value
                } else if file == .options {
                    // OptionsFile keeps the last raw line (even if malformed).
                    current[setting] = defaults[setting]
                }
            }
            values.merge(current, uniquingKeysWith: { _, last in last })
        }
        return Settings(values: values)
    }

    /// The launcher is visible only while the game is stopped. Each UI edit
    /// writes one file atomically, preserving all unedited bytes and keys.
    public func set(_ setting: Setting, to value: String) throws {
        guard let raw = setting.writeValue(value) else { throw StorageError.invalidValue }
        let file = setting.file
        var document = try read(file)
        document.set(setting.rawValue, value: raw, file: file)
        try HorizonSettingsFileIO.write(document.data, name: file.rawValue, in: gameDirectory)
    }

    private func read(_ file: SettingsFile) throws -> Document {
        let data = try HorizonSettingsFileIO.read(name: file.rawValue, in: gameDirectory)
        return Document(data ?? Data(file.firstRun.utf8))
    }

    private struct Document {
        struct Line {
            var bytes: [UInt8]
            var newline: [UInt8]

            func entry(_ file: SettingsFile) -> (String, String)? {
                guard let colon = bytes.firstIndex(of: 58) else { return nil }
                let name = String(decoding: bytes[..<colon], as: UTF8.self)
                let value = String(decoding: bytes[(colon + 1)...], as: UTF8.self)
                return (file.key(name), value)
            }
        }

        var lines: [Line] = []

        init(_ data: Data) {
            let bytes = Array(data)
            var start = 0
            var offset = 0
            while offset < bytes.count {
                if bytes[offset] == 10 || bytes[offset] == 13 {
                    let end = offset
                    offset += 1
                    if bytes[end] == 13, offset < bytes.count, bytes[offset] == 10 {
                        offset += 1
                    }
                    lines.append(Line(bytes: Array(bytes[start..<end]), newline: Array(bytes[end..<offset])))
                    start = offset
                } else {
                    offset += 1
                }
            }
            if start < bytes.count {
                lines.append(Line(bytes: Array(bytes[start...]), newline: []))
            }
        }

        mutating func set(_ key: String, value: String, file: SettingsFile) {
            if let index = lines.lastIndex(where: { $0.entry(file)?.0 == key }),
               let colon = lines[index].bytes.firstIndex(of: 58) {
                // Keep the original key's spelling, whitespace, and line ending.
                lines[index].bytes.replaceSubrange((colon + 1)..., with: value.utf8)
            } else {
                let newline = lines.first(where: { !$0.newline.isEmpty })?.newline ?? [10]
                if let last = lines.indices.last, lines[last].newline.isEmpty {
                    lines[last].newline = newline
                }
                lines.append(Line(bytes: Array("\(key):\(value)".utf8), newline: newline))
            }
        }

        var data: Data {
            var out = Data()
            for line in lines {
                out.append(contentsOf: line.bytes)
                out.append(contentsOf: line.newline)
            }
            return out
        }
    }
}
