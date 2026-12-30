import Foundation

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
        return try LocalFFmpeg.encode(data[bounds.audioStart..<bounds.frameEnd], conversion: .mp3(kbps: rate),
                                      sampleRate: Int(original.sampleRate), channels: Int(original.channels),
                                      frames: original.sampleFrames, requireSignal: !original.isSilent)
    }
}
