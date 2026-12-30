import Foundation

enum LocalFFmpeg {
    static func executable() -> URL? {
        #if os(Windows)
        let name = "ffmpeg.exe"
        let path = ProcessInfo.processInfo.environment.first { $0.key.uppercased() == "PATH" }?.value ?? ""
        let paths = path.split(separator: ";")
            .map(String.init).filter { $0.range(of: #"^[A-Za-z]:[\\/]"#, options: .regularExpression) != nil }
        #else
        let name = "ffmpeg"
        let paths = ["/opt/homebrew/bin", "/usr/local/bin", "/usr/bin"]
        #endif
        return paths.lazy.map { URL(fileURLWithPath: $0, isDirectory: true).appendingPathComponent(name) }
            .first { FileManager.default.isExecutableFile(atPath: $0.path) }
    }
}
