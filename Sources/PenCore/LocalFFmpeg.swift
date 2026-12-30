import Foundation
import Dispatch

enum LocalFFmpeg {
    private static func executable() -> URL? {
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

    enum Conversion {
        case pcm16
        case mp3(kbps: Int)
        case monoToStereo
    }

    /// Accept only raw PCM samples or validated MPEG frames, never a user-supplied path.
    static func encode(_ data: Data, conversion: Conversion, sampleRate: Int, channels: Int,
                       frames: UInt64, requireSignal: Bool = false) throws -> Data {
        guard let executable = executable() else {
            throw PenError.invalid("需要带 libmp3lame 的 FFmpeg。Windows 请将其加入 PATH，Mac 可用 Homebrew 安装。")
        }
        let fm = FileManager.default
        let folder = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try fm.createDirectory(at: folder, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        defer { try? fm.removeItem(at: folder) }
        let source = folder.appendingPathComponent("source")
        let output = folder.appendingPathComponent("audio.mp3")
        try data.write(to: source)
        let layout = ["-ar", String(sampleRate), "-ac", String(channels)]
        let decoder: [String], encoder: [String]
        switch conversion {
        case .pcm16:
            decoder = ["-f", "s16le"] + layout
            encoder = ["-q:a", "0"]
        case .monoToStereo:
            decoder = ["-f", "mp3"]
            encoder = ["-af", "pan=stereo|c0=c0|c1=c0", "-b:a", "128k"]
        case .mp3(let kbps):
            decoder = ["-f", "mp3"]
            encoder = layout + ["-b:a", "\(kbps)k"]
        }
        let process = Process()
        process.executableURL = executable
        var args = ["-nostdin", "-v", "error", "-xerror", "-protocol_whitelist", "file"]
        args += decoder
        args += ["-i", source.path, "-map", "0:a:0", "-map_metadata", "-1", "-c:a", "libmp3lame"]
        args += encoder
        args += ["-write_xing", "0", "-id3v2_version", "0", "-f", "mp3", output.path]
        process.arguments = args
        process.standardError = FileHandle.nullDevice
        let finished = DispatchSemaphore(value: 0)
        process.terminationHandler = { _ in finished.signal() }
        try process.run()
        let duration = Double(frames) / Double(sampleRate)
        guard finished.wait(timeout: .now() + max(60, duration)) == .success else {
            if process.isRunning { process.terminate() }
            throw PenError.invalid("FFmpeg 转换超时。")
        }
        // Allow encoder delay and padding of at most two MPEG-1 frames.
        guard process.terminationStatus == 0, let audio = try? Data(contentsOf: output),
              let decoded = try? MP3Decoder.validate(audio), decoded.channels == channels,
              decoded.sampleRate == Double(sampleRate), abs(Double(decoded.sampleFrames) - Double(frames)) <= 2304,
              !requireSignal || !decoded.isSilent else {
            throw PenError.invalid("FFmpeg 转码或回读校验失败，请检查 libmp3lame 支持。")
        }
        return audio
    }
}
