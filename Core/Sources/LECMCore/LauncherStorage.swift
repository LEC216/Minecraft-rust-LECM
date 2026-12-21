import Foundation

enum LauncherStorage {
    static func read<T: Decodable>(_ data: Data, empty: @autoclosure () -> T) -> T? {
        // AppStorage uses zero bytes on first launch. A decoding failure
        // for nonempty data must block edits that would overwrite it.
        if data.isEmpty { return empty() }
        return try? JSONDecoder().decode(T.self, from: data)
    }
}
