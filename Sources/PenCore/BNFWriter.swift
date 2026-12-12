import Foundation

/// Rebuilds verified single-group layouts using native templates.
public enum BNFWriter {
    public static let templateProfile = BNFTemplateProfile.identifier
    public static let limitations = [
        "模板配置：" + BNFTemplateProfile.identifier,
        BNFTemplateProfile.selectorBehavior,
        "新音频记录固定使用播放模式 1，保留列表顺序；原轮换或随机播放行为不保留。",
        "实验性小时候的🐸 v11 新布局写出，仅接受通过单组单 bank 字段验证的模板；尚未实机验证。",
        "数值点读码和播放顺序保留，不保证另一品牌能识别原书纸面点阵。",
        "保留模板的未知书籍身份及设备字段，尚未证明与原模板同时装笔时不会发生识别冲突。",
        "当前 v11 模板的点读码 1 / 2 是选择组 0 的无音频控制；保留这两行，输入码段未映射点写成无音频记录。"
    ]

    public static func write(template: Data, points: [BNLWritePoint], audio: [Data]) throws -> Data {
        try write(template: template, points: points, audio: audio, playbackModes: [:])
    }

    static func write(template: Data, points: [BNLWritePoint], audio sourceAudio: [Data],
                      playbackModes: [UInt32: UInt16], legacyV10: Bool = false) throws -> Data {
        let template = Data(template)
        if !legacyV10 { try BNFTemplateProfile.validate(template) }
        let book = try BNFBook(data: template), codec = try BNFCodec(fileHeader: template)
        if legacyV10 { try BNFTemplateProfile.validateV10(template, book: book, codec: codec) }
        let ordered = points.sorted { $0.code < $1.code }
        guard let first = ordered.first, let last = ordered.last,
              Set(ordered.map(\.code)).count == ordered.count,
              UInt64(last.code) - UInt64(first.code) < 1_000_000,
              !sourceAudio.isEmpty, sourceAudio.count <= 65535,
              ordered.allSatisfy({ $0.mediaIDs.count <= 30 && $0.mediaIDs.allSatisfy { sourceAudio.indices.contains($0) } }),
              let prototype = book.commands.first(where: { $0.type == 2 }),
              book.commands.last?.type == 10 else { throw PenError.invalid("BNF 输入码段、播放表或模板系统记录不受支持。") }
        let writeRange: ClosedRange<UInt32>
        if legacyV10 {
            writeRange = BNFTemplateProfile.legacyContentCodes
            guard writeRange.contains(first.code), writeRange.contains(last.code),
                  playbackModes.values.allSatisfy({ $0 == 1 }) else {
                throw PenError.invalid("BNF v10 目标支持 1–99997 的正文码和顺序播放，请核对目标笔的实测码表。")
            }
        } else {
            guard first.code >= 100000 else { throw PenError.invalid("BNF v11 正文码须至少为 100000。") }
            writeRange = first.code...last.code
        }
        let audio = try sourceAudio.map { bytes in
            guard let bounds = MP3Structure.bounds(bytes), bounds.contentEnd <= Int(UInt32.max) else {
                throw PenError.invalid("BNF 音频必须为完整 MP3。")
            }
            let content = bounds.padding == 0 ? bytes : Data(bytes.prefix(bounds.contentEnd))
            _ = try MP3Decoder.validate(content)
            return content
        }
        func aligned(_ n: Int) -> Int { (n + 511) / 512 * 512 }
        func read(_ q: Int, _ n: Int) throws -> Data {
            var bytes = Data()
            for page in stride(from: q / 512 * 512, to: aligned(q + n), by: 512) {
                bytes.append(try codec.decodePage(template.subdata(in: page..<(page + 512)), absoluteOffset: page))
            }
            return bytes.subdata(in: (q % 512)..<(q % 512 + n))
        }
        func put32(_ data: inout Data, _ at: Int, _ value: UInt32) {
            for i in 0..<4 { data[at+i] = UInt8(truncatingIfNeeded: value >> (i * 8)) }
        }
        func put16(_ data: inout Data, _ at: Int, _ value: UInt16) {
            data[at] = UInt8(truncatingIfNeeded: value); data[at+1] = UInt8(truncatingIfNeeded: value >> 8)
        }
        func append32(_ data: inout Data, _ value: UInt32) {
            for i in 0..<4 { data.append(UInt8(truncatingIfNeeded: value >> (i * 8))) }
        }
        let start = book.layout.bodyStart, range = start + 512
        let count = writeRange.count
        let byCode = Dictionary(uniqueKeysWithValues: ordered.map { ($0.code, $0.mediaIDs) })
        let prototypeData = try read(prototype.offset, 12)
        let legacyEmpty = try (legacyV10 ? book.commands.first(where: \.isHighFlagged) : nil).map { try read($0.offset, 12) }
        var playlist = Data()
        var rows = legacyV10 ? Data() : try read(book.layout.commandOrigin, 24)
        rows.reserveCapacity((count + 3) * 12)
        for code in writeRange {
            let ids = byCode[code] ?? []
            if ids.isEmpty, let legacyEmpty {
                rows.append(legacyEmpty)
                continue
            }
            let reference: UInt32
            if ids.isEmpty { reference = .max }
            else if ids.count == 1 { reference = UInt32(ids[0]) }
            else {
                reference = 0x80000000 | UInt32(playlist.count / 4)
                for id in ids { append32(&playlist, UInt32(id)) }
                append32(&playlist, .max)
            }
            var row = prototypeData
            put32(&row, 2, reference)
            // e09f764: mode 0 cycles one item per tap; 2 shuffles; 3 randomizes.
            // The legacy entry point still writes ordered lists.
            put16(&row, 10, playbackModes[code] ?? 1)
            rows.append(row)
        }
        let tailLength = legacyV10 ? 36 : 12
        rows.append(try read(book.commands.last!.offset + 12 - tailLength, tailLength))
        let firstSection = start + 1024
        let afterRows = aligned(firstSection + rows.count)
        let table = legacyV10 ? firstSection : aligned(afterRows + max(1, playlist.count))
        let audioBase = aligned(table + (audio.count + 2) * 4)
        var offsets: [Int] = [], cursor = audioBase
        for bytes in audio {
            offsets.append(cursor); cursor += aligned(bytes.count)
            guard cursor <= Int(UInt32.max) else { throw PenError.invalid("BNF 文件超过 32 位偏移范围。") }
        }
        let playlistBase = legacyV10 ? cursor : afterRows
        let command = legacyV10 ? aligned(cursor + playlist.count) : firstSection
        let end = legacyV10 ? aligned(command + rows.count) : cursor
        guard end <= Int(UInt32.max) else { throw PenError.invalid("BNF 文件超过 32 位偏移范围。") }
        var plain = Data(repeating: 255, count: end - start)
        func store(_ q: Int, _ data: Data) { plain.replaceSubrange((q-start)..<(q-start+data.count), with: data) }
        var bodyHeader = try read(start, 512); put16(&bodyHeader, 0, 512); store(start, bodyHeader)
        let oldRange = start + Int(try read(start, 2).u16(0))
        var rangeHeader = try read(oldRange, 512)
        if !legacyV10 {
            put16(&rangeHeader, 14, 2); put32(&rangeHeader, 16, 1); put32(&rangeHeader, 20, 2)
            put32(&rangeHeader, 24, first.code); put32(&rangeHeader, 28, last.code)
        }
        store(range, rangeHeader)
        store(command, rows); store(playlistBase, playlist)
        var tableData = Data(); append32(&tableData, UInt32(audio.count) ^ 0x66666666)
        for offset in offsets { append32(&tableData, UInt32(offset) ^ 0x66666666) }
        append32(&tableData, UInt32(aligned(audio.last!.count)) ^ 0x66666666); store(table, tableData)
        for (i, bytes) in audio.enumerated() { store(offsets[i], bytes) }
        var result = template.subdata(in: 0..<start)
        let firstSectors = Set(offsets)
        for q in stride(from: start, to: end, by: 512) {
            result.append(try codec.encodePage(plain.subdata(in: (q-start)..<(q-start+512)), absoluteOffset: q, isMediaFirstSector: firstSectors.contains(q)))
        }
        let pointer = try codec.headerBlock(template.subdata(in: 16..<32), decrypt: true)
        let firstBase = Int(try pointer.u16(0))
        let firstHeader = try codec.headerBlock(template.subdata(in: firstBase..<(firstBase+512)), decrypt: true)
        let secondBase = firstBase + Int(try firstHeader.u16(0))
        var header = try codec.headerBlock(template.subdata(in: secondBase..<(secondBase+512)), decrypt: true)
        let keyTable = Data(header[0x36..<(0x36+60)].enumerated().map { $0.offset < 40 ? $0.element ^ 0xac : $0.element })
        let selector = Int(try keyTable.u32(4)); guard selector < 15 else { throw PenError.invalid("BNF 模板密钥选择越界。") }
        let key = try keyTable.u32(selector * 4)
        for (at, value) in [(8, UInt32(command)), (0x10, UInt32(table)), (0x1c, playlist.isEmpty ? .max : UInt32(playlistBase)), (0x70, UInt32(count + 2))] {
            put32(&header, at, value &+ key)
        }
        result.replaceSubrange(secondBase..<(secondBase+512), with: try codec.headerBlock(header, decrypt: false))
        if !legacyV10 { put32(&result, 0xd6, first.code); put32(&result, 0xda, last.code) }
        let verified = try BNFBook(data: result)
        if legacyV10 {
            try BNFTemplateProfile.validateV10(result, book: verified, codec: codec)
            let actual = verified.commands.compactMap { row -> BNFBook.AudioRoute? in
                guard let oid = row.oid, let ids = row.mediaIndices, !ids.isEmpty else { return nil }
                return .init(oid: oid, mediaIndices: ids)
            }
            guard actual.map(\.oid) == ordered.filter({ !$0.mediaIDs.isEmpty }).map(\.code),
                  actual.allSatisfy({ $0.mediaIndices == byCode[$0.oid] }) else {
                throw PenError.invalid("BNF v10 写出后点读码和媒体顺序回读不一致。")
            }
        } else {
            let actual = try verified.audioRoutes(allowSystemControls: true)
            guard actual.count == count, actual.allSatisfy({ $0.mediaIndices == (byCode[$0.oid] ?? []) }) else {
                throw PenError.invalid("BNF v11 写出后点读码和媒体顺序回读不一致。")
            }
        }
        guard verified.commands.allSatisfy({ row in
                  guard let oid = row.oid, row.type == 2 else { return true }
                  return row.trailingWord == (playbackModes[oid] ?? 1)
              }),
              verified.media.count == audio.count else { throw PenError.invalid("BNF 写出后的码段或播放顺序回读不一致。") }
        for i in audio.indices {
            let bytes = try verified.decodedMediaAllocation(at: i)
            guard bytes.prefix(audio[i].count) == audio[i],
                  bytes.dropFirst(audio[i].count).allSatisfy({ $0 == 255 }),
                  try BNFBook.strictAudioBounds(bytes) != nil else {
                throw PenError.invalid("BNF 写出后的媒体回读不一致。")
            }
        }
        return result
    }
}
