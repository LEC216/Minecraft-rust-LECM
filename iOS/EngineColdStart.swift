#if LECM_ENGINE_COLD_START || LECM_ENGINE_DIRECT_START
import Darwin
import Foundation

enum EngineColdStart {
    static func openLaunchDirectory() -> Int32 {
        guard let directory = try? supportDirectory().appendingPathComponent("LECM", isDirectory: true) else {
            return -1
        }
        return directory.withUnsafeFileSystemRepresentation { path in
            guard let path else { return -1 }
            return Darwin.open(path, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
        }
    }

    static func checkResources() throws {
        _ = try DevicePreparedResources.launchDirectories(in: supportDirectory())
    }

    static func request() throws {
        try checkResources()
        let dir = openLaunchDirectory()
        guard dir >= 0 else { throw RequestError.markerUnavailable }
        defer { _ = Darwin.close(dir) }
        guard lecm_request_engine(dir) == 0 else { throw RequestError.markerUnavailable }
    }

    enum RequestError: Error {
        case markerUnavailable
    }

    private static func supportDirectory() throws -> URL {
        try FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask,
                                    appropriateFor: nil, create: false)
    }
}

#if !LECM_ENGINE_DIRECT_START
@_cdecl("lecm_swift_open_launch_directory")
func lecmSwiftOpenLaunchDirectory() -> Int32 {
    EngineColdStart.openLaunchDirectory()
}

@_cdecl("lecm_swift_engine_ready")
func lecmSwiftEngineReady() -> Int32 {
    do {
        try EngineColdStart.checkResources()
        return 1
    } catch {
        return 0
    }
}

@MainActor
@_cdecl("lecm_swift_enter_launcher")
func lecmSwiftEnterLauncher() {
    LECMApp.main()
}
#endif
#endif
