import Foundation

/// Updates only Horizon's three touch-look sensitivity values. Other JSON
/// values, including control geometry and custom bindings, stay byte-for-byte.
public struct HorizonTouchSensitivityStore {
    public enum Axis: String, CaseIterable {
        case overall = "sensitivity"
        case horizontal = "sensitivity_horizontal"
        case vertical = "sensitivity_vertical"
    }

    public enum StorageError: Error {
        case invalidFile, invalidValue
    }

    public struct Sensitivity {
        fileprivate let values: [Axis: Double]
        public subscript(_ axis: Axis) -> Double { values[axis] ?? 1 }
    }

    public static let range = 0.1...3.0
    private static let filename = "horizon-touch.json"
    private let gameDirectory: URL

    public init(gameDirectory: URL) {
        self.gameDirectory = gameDirectory
    }

    public func load() throws -> Sensitivity {
        try sensitivity(from: read())
    }

    private func sensitivity(from document: Document) throws -> Sensitivity {
        var values: [Axis: Double] = [:]
        for (axis, range) in document.fields {
            let text = String(decoding: document.bytes[range], as: UTF8.self)
            guard let value = Double(text), value.isFinite else { throw StorageError.invalidFile }
            values[axis] = min(Self.range.upperBound, max(Self.range.lowerBound, value))
        }
        return Sensitivity(values: values)
    }

    public func set(_ axis: Axis, to value: Double) throws {
        // Slider can produce 0.1 + 58 * 0.05 == 3.0.nextUp at its final step.
        let value = value == Self.range.upperBound.nextUp ? Self.range.upperBound : value
        guard value.isFinite, Self.range.contains(value) else { throw StorageError.invalidValue }
        var document = try read()
        _ = try sensitivity(from: document)
        let encoded = String(value)
        if let range = document.fields[axis] {
            document.bytes.replaceSubrange(range, with: encoded.utf8)
        } else {
            let property = "\"\(axis.rawValue)\": \(encoded)"
            if let first = document.firstKey {
                document.bytes.insert(contentsOf: (property + ", ").utf8, at: first)
            } else {
                document.bytes.insert(contentsOf: property.utf8, at: document.objectEnd)
            }
        }
        try HorizonSettingsFileIO.write(Data(document.bytes), name: Self.filename, in: gameDirectory)
    }

    private func read() throws -> Document {
        let data = try HorizonSettingsFileIO.read(name: Self.filename, in: gameDirectory)
        return try Document(data ?? Data("{}".utf8))
    }

    private struct Document {
        var bytes: [UInt8]
        var fields: [Axis: Range<Int>] = [:]
        var firstKey: Int?
        var objectEnd = 0
        private var cursor = 0

        init(_ data: Data) throws {
            guard let root = try? JSONSerialization.jsonObject(with: data), root is [String: Any] else {
                throw StorageError.invalidFile
            }
            bytes = Array(data)
            // Preserve a UTF-8 BOM if encountered. Never normalize unrelated bytes.
            if bytes.starts(with: [0xef, 0xbb, 0xbf]) { cursor = 3 }
            skipSpace()
            try consume(123) // {
            skipSpace()
            while next != 125 { // }
                if firstKey == nil { firstKey = cursor }
                let keyStart = cursor
                try skipString()
                let key = try JSONSerialization.jsonObject(
                    with: Data(bytes[keyStart..<cursor]), options: .fragmentsAllowed
                ) as? String
                skipSpace()
                try consume(58) // :
                skipSpace()
                let valueStart = cursor
                try skipValue()
                if let key, let axis = Axis(rawValue: key) {
                    // serde rejects repeated fields; fail instead of editing
                    // one occurrence and silently leaving the document unusable.
                    guard fields[axis] == nil else { throw StorageError.invalidFile }
                    fields[axis] = valueStart..<cursor
                }
                skipSpace()
                if next != 125 {
                    try consume(44) // ,
                    skipSpace()
                }
            }
            objectEnd = cursor
        }

        private var next: UInt8? { cursor < bytes.count ? bytes[cursor] : nil }

        private static func space(_ byte: UInt8) -> Bool {
            byte == 32 || byte == 9 || byte == 10 || byte == 13
        }

        private mutating func skipSpace() {
            while let byte = next, Self.space(byte) { cursor += 1 }
        }

        private mutating func consume(_ byte: UInt8) throws {
            guard next == byte else { throw StorageError.invalidFile }
            cursor += 1
        }

        private mutating func skipString() throws {
            try consume(34) // "
            while let byte = next {
                cursor += 1
                if byte == 34 { return }
                if byte == 92, next != nil { cursor += 1 } // escaped byte
            }
            throw StorageError.invalidFile
        }

        private mutating func skipValue() throws {
            switch next {
            case 34:
                try skipString()
            case 91, 123: // [ or {
                var depth = 0
                repeat {
                    guard let byte = next else { throw StorageError.invalidFile }
                    if byte == 34 {
                        try skipString()
                    } else {
                        if byte == 91 || byte == 123 { depth += 1 }
                        if byte == 93 || byte == 125 { depth -= 1 }
                        cursor += 1
                    }
                } while depth > 0
            default:
                let start = cursor
                while let byte = next, !Self.space(byte), byte != 44, byte != 125 {
                    cursor += 1
                }
                guard cursor > start else { throw StorageError.invalidFile }
            }
        }
    }
}
