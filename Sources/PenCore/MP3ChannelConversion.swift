import Foundation

/// Optional fallback for single-slot PIYO points. Never change a shared source clip.
enum MP3ChannelConversion {
    static func join(_ clips: [Data], oid: UInt32, enabled: Bool) throws -> (audio: Data, count: Int) {
        let formats = try clips.map(MP3Decoder.validate)
        guard Set(formats.map(\.sampleRate)).count == 1 else {
            throw PenError.invalid("点读码 \(oid) 的 MP3 采样率不同，请先统一采样率。")
        }
        let unsafeJoin = PenError.invalid("点读码 \(oid) 的音频无法安全拼接，未写出。")
        guard Set(formats.map(\.channels)) == [1, 2] else { throw unsafeJoin }
        #if os(macOS)
        guard enabled else {
            throw PenError.invalid("点读码 \(oid) 混用了单声道和双声道 MP3。请先统一声道，或在转换选项中启用「用本机 FFmpeg 统一声道」。")
        }
        var result = clips
        var count = 0
        for index in formats.indices where formats[index].channels == 1 {
            let data = clips[index], original = formats[index]
            guard let bounds = MP3Structure.bounds(data) else { throw unsafeJoin }
            do {
                result[index] = try LocalFFmpeg.encode(data[bounds.audioStart..<bounds.frameEnd],
                    conversion: .monoToStereo, sampleRate: Int(original.sampleRate), channels: 2,
                    frames: original.sampleFrames, requireSignal: !original.isSilent)
            } catch {
                throw PenError.invalid("点读码 \(oid) 的声道转换失败：\(error.localizedDescription)")
            }
            count += 1
        }
        guard let audio = MP3Structure.join(result) else { throw unsafeJoin }
        return (audio, count)
        #else
        throw PenError.invalid("点读码 \(oid) 混用了单声道和双声道 MP3，请先统一声道再拼接。")
        #endif
    }
}
