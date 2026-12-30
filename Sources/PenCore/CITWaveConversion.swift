import Foundation

/// Only the fixed 44-byte, 16-bit PCM WAVE layout observed in CIT is accepted.
/// Feed raw samples to FFmpeg so that no source metadata or paths are interpreted.
enum CITWaveConversion {
    static func mp3(_ data: Data, oid: UInt32) throws -> Data {
        let invalid = PenError.invalid("小叶子 CIT 点读码 \(oid) 的 WAV 不是受支持的 16 位 PCM 录音。")
        guard data.count > 44, data.starts(with: "RIFF".utf8), try data.u32(4) == data.count - 8,
              data[8..<16].elementsEqual("WAVEfmt ".utf8), try data.u32(16) == 16,
              try data.u16(20) == 1, try data.u16(34) == 16, data[36..<40].elementsEqual("data".utf8),
              try data.u32(40) == data.count - 44 else { throw invalid }
        let channels = Int(try data.u16(22)), rate = Int(try data.u32(24))
        guard [1, 2].contains(channels), [8000, 11025, 12000, 16000, 22050, 24000, 32000, 44100, 48000].contains(rate),
              try data.u16(32) == 2 * channels, try data.u32(28) == 2 * channels * rate,
              (data.count - 44).isMultiple(of: channels * 2) else { throw invalid }
        let frames = (data.count - 44) / (channels * 2)
        do {
            return try LocalFFmpeg.encode(data.dropFirst(44), conversion: .pcm16, sampleRate: rate,
                                          channels: channels, frames: UInt64(frames))
        } catch {
            throw PenError.invalid("小叶子 CIT 点读码 \(oid) 的 WAV 转换失败：\(error.localizedDescription)")
        }
    }
}
