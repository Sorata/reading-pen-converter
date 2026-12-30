import Foundation
import Dispatch

enum G3Compression {
    static let rates = [48, 64, 96]

    static func apply(to book: inout ReadingPackage, rate: Int,
                      progress: (@Sendable (String) -> Void)?) throws -> String {
        guard rates.contains(rate) else { throw PenError.invalid("不支持的 MP3 码率。") }
        let ids = Set(book.points.flatMap(\.tracks)).sorted()
        var before = 0, after = 0, changed = 0
        // Process each referenced slot once, after merge deduplication.
        for (index, id) in ids.enumerated() {
            if index.isMultiple(of: 50) {
                progress?("正在检查并压缩音频 \(index + 1)/\(ids.count) · \(rate) kbps")
            }
            let source = book.audio[id]
            before += source.count
            do {
                let result = try compress(source, rate: rate)
                if result.count < source.count {
                    book.audio[id] = result
                    changed += 1
                }
            } catch {
                throw PenError.invalid("音频槽 \(id) 压缩失败：\(error.localizedDescription)")
            }
            after += book.audio[id].count
        }
        let percent = String(format: "%.1f", 100 * Double(before - after) / Double(max(before, 1)))
        return "MP3 \(rate) kbps · 实际压缩 \(changed)/\(ids.count) 段，音频 \(before) → \(after) 字节，节省 \(percent)%。"
    }

    private static func compress(_ data: Data, rate: Int) throws -> Data {
        let original = try MP3Decoder.validate(data)
        guard let bounds = MP3Structure.bounds(data) else { throw PenError.invalid("MP3 帧不完整。") }
        let duration = Double(original.sampleFrames) / original.sampleRate
        let bytes = bounds.frameEnd - bounds.audioStart
        // Exclude metadata and allow one byte of rounding per MPEG frame.
        guard Double(bytes - bounds.frames) * 8 > Double(rate * 1000) * duration else { return data }
        guard let executable = LocalFFmpeg.executable() else {
            throw PenError.invalid("请安装带 libmp3lame 的 FFmpeg，或选择保持原音质。")
        }
        let fm = FileManager.default
        let dir = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try fm.createDirectory(at: dir, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        defer { try? fm.removeItem(at: dir) }
        let input = dir.appendingPathComponent("input.mp3"), output = dir.appendingPathComponent("output.mp3")
        try data[bounds.audioStart..<bounds.frameEnd].write(to: input)
        let process = Process()
        process.executableURL = executable
        process.arguments = ["-nostdin", "-v", "error", "-xerror", "-protocol_whitelist", "file",
                             "-f", "mp3", "-i", input.path, "-map", "0:a:0", "-map_metadata", "-1",
                             "-ar", String(Int(original.sampleRate)), "-ac", String(original.channels),
                             "-c:a", "libmp3lame", "-b:a", "\(rate)k", "-write_xing", "0",
                             "-id3v2_version", "0", "-f", "mp3", output.path]
        process.standardError = FileHandle.nullDevice
        let done = DispatchSemaphore(value: 0)
        process.terminationHandler = { _ in done.signal() }
        try process.run()
        guard done.wait(timeout: .now() + max(60, duration)) == .success else {
            if process.isRunning { process.terminate() }
            throw PenError.invalid("FFmpeg 转换超时。")
        }
        guard process.terminationStatus == 0, let result = try? Data(contentsOf: output),
              let decoded = try? MP3Decoder.validate(result), decoded.channels == original.channels,
              decoded.sampleRate == original.sampleRate,
              abs(Double(decoded.sampleFrames) - Double(original.sampleFrames)) <= 2304,
              original.isSilent || !decoded.isSilent else {
            throw PenError.invalid("FFmpeg 转码或回读校验失败，请检查 libmp3lame 支持。")
        }
        return result
    }
}
