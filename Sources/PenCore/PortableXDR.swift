import Foundation

/// Body layouts corroborated by the libnobV3 readers and Maiya builders.
/// Device registration fields are separate from the book-local audio routes.
enum PortableXDR {
    private static let defaultContentStart = 25001

    private struct Clip: Hashable {
        let offset: Int
        let length: Int

        var end: Int { offset + 1 + length }

        init?(offset: UInt32, length: UInt32) {
            guard offset != 0, offset != .max, length != 0, length != .max else { return nil }
            self.offset = Int(offset)
            self.length = Int(length)
        }
    }

    private struct Media {
        let data: Data
        let xor: UInt8
        let end: Int
        var index = ReadingAudioIndex()
        private var references: [Clip: Int] = [:]

        init(_ data: Data, xor: UInt8, end: Int) {
            self.data = data
            self.xor = xor
            self.end = end
        }

        mutating func insert(_ clip: Clip, oid: UInt32?) throws -> Int {
            if let known = references[clip] { return known }
            let key = data[clip.offset]
            let oddKey = key ^ xor
            var bytes = try data.readingSlice(clip.offset + 1, clip.length, before: end)
            bytes.withUnsafeMutableBytes { raw in
                let buffer = raw.bindMemory(to: UInt8.self)
                for i in buffer.indices { buffer[i] ^= i.isMultiple(of: 2) ? key : oddKey }
            }
            do { _ = try MP3Decoder.validate(bytes) }
            catch { throw PenError.invalid("小达人\(oid.map { "点读码 \($0)" } ?? "封面或引导")的音频不是完整 MP3：\(error.localizedDescription)") }
            let id = index.insert(bytes)
            references[clip] = id
            return id
        }
    }

    static func read(_ input: Data, title: String, sourceFormat: ReadingPackage.Format) throws -> ReadingPackage {
        let data = input.startIndex == 0 ? input : Data(input)
        let header = try XDRPackageInfo.read(data)
        let footer = bitmapFooter(data)
        let end = footer ?? data.count - 4
        let registeredOIDs = footer.map { bitmapOIDs(data, at: $0) } ?? []
        if header.container == "UNB" {
            let format = sourceFormat == .dab ? .unb : sourceFormat
            return try readUNB(data, title: title, format: format, registeredOIDs: registeredOIDs, end: end)
        }
        guard sourceFormat != .unb else { throw PenError.invalid("源文件缺少 UNB 文件头。") }
        return try readDAB(data, title: title, format: sourceFormat, header: header,
                           registeredOIDs: registeredOIDs, end: end)
    }

    private static func readDAB(_ data: Data, title: String, format: ReadingPackage.Format,
                                header: XDRPackageInfo, registeredOIDs: [Int], end: Int) throws -> ReadingPackage {
        let smart = data.starts(with: "deb3".utf8)
        let version = data[0x154]
        guard [2, 3].contains(version), !data.starts(with: "deb".utf8) || smart else {
            throw PenError.invalid("未识别的小达人 DAB 正文版本。")
        }
        let start = 0x400
        let stride = version == 3 ? 16 : 8
        let audioStart = Int(try data.u32(start))
        guard audioStart > start, audioStart < end, (audioStart - start).isMultiple(of: stride) else {
            throw PenError.invalid("小达人 DAB 正文索引边界无效。")
        }
        let count = (audioStart - start) / stride
        guard count <= UInt16.max else { throw PenError.invalid("小达人 DAB 正文索引超出 16 位点读码范围。") }

        var rows: [[Clip?]] = []
        for i in 0..<count {
            let row = start + i * stride
            rows.append(try (0..<(stride / 8)).map { try pair(data, at: row + $0 * 8) })
        }

        let declaredStart = Int(try data.u32(0x17b))
        let declared = (1...Int(UInt16.max)).contains(declaredStart)
        let builder = data[0x187..<(0x187 + 18)].elementsEqual("Create by Builder ".utf8)
        let base = declared && (smart || builder || format == .dar) ? declaredStart : defaultContentStart
        let guideCount = try dabGuideCount(rows: rows, base: base, bitmap: registeredOIDs,
                                           allowGuides: smart && version == 2, builder: builder)
        guard base + rows.count - guideCount - 1 <= UInt16.max else {
            throw PenError.invalid("小达人 DAB 正文点读码超出 16 位范围。")
        }

        var cover = try pair(data, at: 0x17f)
        let bodyClips = rows.joined().compactMap { $0 }
        if cover == nil, guideCount > 0, end < data.count - 4, let last = rows.last?[0], last.end < end - 1,
           !bodyClips.contains(where: { $0.end > last.end }) {
            cover = Clip(offset: UInt32(last.end), length: UInt32(end - last.end - 1))
        }
        try checkClips(bodyClips + [cover].compactMap { $0 }, lower: audioStart, upper: end)
        var media = Media(data, xor: 0x52, end: end)
        var points: [ReadingPackage.Point] = []
        var coverOIDs: [UInt32] = []
        var limitations: [ReadingPackage.Limitation] = []
        let notes = ["小达人 DAB 正文起始码 \(base)，索引中有 \(count - guideCount) 个正文槽位。"]
        var guideTracks: [Int] = []
        for (index, row) in rows.enumerated() {
            let clips = row.compactMap { $0 }
            guard !clips.isEmpty else { continue }
            if index < guideCount {
                guideTracks.append(contentsOf: try clips.map { try media.insert($0, oid: nil) })
                continue
            }
            let oid = UInt32(base + index - guideCount)
            let tracks = try clips.map { try media.insert($0, oid: oid) }
            if version == 3, row[1] == nil {
                limitations.append(.init("DAB v3 缺少第二音频槽，保留第一槽音频（音轨索引 \(tracks[0])）。", oid: oid))
                continue
            }
            points.append(.init(oid: oid, tracks: tracks, playback: tracks.count > 1 ? .cycle : .ordered))
        }
        if !guideTracks.isEmpty {
            let ids = Set(guideTracks).sorted().map(String.init).joined(separator: "、")
            limitations.append(.init("DAB 引导音频保存在中间包（音轨索引 \(ids)），引导入口没有可移植的点读码。"))
        }
        if let cover {
            let oid = smart ? header.coverOID : nil
            let track = try media.insert(cover, oid: oid)
            if let oid, !points.contains(where: { $0.oid == oid }) {
                points.append(.init(oid: oid, tracks: [track]))
                coverOIDs.append(oid)
            } else if let oid, let point = points.first(where: { $0.oid == oid }), point.tracks == [track] {
                coverOIDs.append(oid)
            } else {
                limitations.append(unmappedCover(track, oid: oid))
            }
        }
        return .init(title: title, sourceFormat: version == 3 && format == .dab ? .dab3 : format, coverOIDs: coverOIDs,
                     points: points.sorted { $0.oid < $1.oid }, audio: media.index.audio,
                     limitations: limitations, importNotes: notes)
    }

    private static func dabGuideCount(rows: [[Clip?]], base: Int, bitmap: [Int], allowGuides: Bool,
                                      builder: Bool) throws -> Int {
        guard allowGuides, rows.count > 8 else { return 0 }
        // SmartBuilder v2 declares its first body row at the start of the table.
        // Other deb3 v2 files may put eight guide rows before the body.
        if bitmap.isEmpty, builder { return 0 }
        let positions = rows.indices.filter { rows[$0].contains { $0 != nil } }
        let direct = positions.map { $0 + base }
        let afterGuides = positions.filter { $0 >= 8 }.map { $0 + base - 8 }
        if direct == bitmap { return 0 }
        if !builder, !bitmap.isEmpty, afterGuides == bitmap { return 8 }
        throw PenError.invalid("DAB 的 BOID 正文码表与音频索引不一致，无法确认是否含引导槽。")
    }

    private static func readUNB(_ data: Data, title: String, format: ReadingPackage.Format,
                                registeredOIDs: [Int], end: Int) throws -> ReadingPackage {
        let key1 = UInt32(try data.u16(0xa1))
        let key2 = data[0x61] > 1 ? UInt32(try data.u16(0xa3)) : key1
        let storedStart = Int(UInt32(try data.u16(0x8d)) ^ key1)
        let storedEnd = Int(UInt32(try data.u16(0x8f)) ^ key1)
        let base = data[0x5f] == 0 && format != .dar ? defaultContentStart : storedStart
        // The ordinary installer updates the base, leaving the original bitmap
        // and upper bound in place. The occupied rows must corroborate that span.
        let rebased = format == .dar && registeredOIDs.last == storedEnd && registeredOIDs.first != storedStart
        let firstRowOID = rebased ? (registeredOIDs.first ?? storedStart) : storedStart
        let count = storedEnd - firstRowOID + 1
        let coverMarker = 0xc8
        let coverLength = try data.u32(0xc4) ^ key1
        let start = coverMarker + 1 + Int(coverLength)
        let descriptorCount = Int(try data.u16(0x93))
        guard base > 0, count > 0, base + count - 1 <= UInt16.max, start <= end, count <= (end - start) / 12 else {
            throw PenError.invalid("小达人 UNB 正文索引边界或点读码范围无效。")
        }
        let descriptorStart = start + count * 12
        let descriptorEnd = descriptorStart + descriptorCount * 8
        guard descriptorCount > 0, descriptorEnd <= end else {
            throw PenError.invalid("小达人 UNB 音频描述表超出正文边界。")
        }
        var rows: [[(slot: Int, descriptor: Int, clip: Clip)]] = []
        for i in 0..<count {
            let row = start + i * 12
            var clips: [(Int, Int, Clip)] = []
            for slot in 0..<4 {
                let field = row + slot * 3
                let raw = UInt32(data[field]) | UInt32(data[field + 1]) << 8 | UInt32(data[field + 2]) << 16
                let descriptor = Int(raw ^ key1)
                if raw == 0 || descriptor == 0 { continue }
                guard descriptor >= descriptorStart, descriptor <= descriptorEnd - 8,
                      (descriptor - descriptorStart).isMultiple(of: 8),
                      let clip = try Clip(offset: data.u32(descriptor) ^ key2, length: data.u32(descriptor + 4) ^ key1) else {
                    throw PenError.invalid("小达人 UNB 点读码 \(base + i) 的音频描述项无效。")
                }
                clips.append((slot, descriptor, clip))
            }
            rows.append(clips)
        }
        if rebased, rows.indices.filter({ !rows[$0].isEmpty }).map({ firstRowOID + $0 }) != registeredOIDs {
            throw PenError.invalid("UNB 普通安装包的原始正文码表与音频索引不一致。")
        }
        try checkClips(rows.flatMap { $0.map(\.clip) }, lower: descriptorEnd, upper: end)
        var media = Media(data, xor: 0x4e, end: end)
        var points: [ReadingPackage.Point] = []
        var limitations: [ReadingPackage.Limitation] = []
        let notes = ["小达人 UNB 正文起始码 \(base)，索引中有 \(count) 个正文槽位。"]
        if let cover = Clip(offset: UInt32(coverMarker), length: coverLength) {
            limitations.append(unmappedCover(try media.insert(cover, oid: nil)))
        }
        for (i, row) in rows.enumerated() where !row.isEmpty {
            let oid = UInt32(base + i)
            let tracks = try row.map { try media.insert($0.clip, oid: oid) }
            let count: Int
            if row[0].slot != 0 { count = 0 }
            else if row.count >= 2, row[1].slot == 1, row[1].descriptor == row[0].descriptor + 8 { count = 2 }
            else { count = 1 }
            if count > 0 {
                points.append(.init(oid: oid, tracks: Array(tracks.prefix(count)), playback: count > 1 ? .cycle : .ordered))
            }
            if count < tracks.count {
                let ids = tracks.dropFirst(count).map(String.init).joined(separator: "、")
                limitations.append(.init("UNB 的其他音频槽已保存在中间包（音轨索引 \(ids)），其触发规则尚未核实。", oid: oid))
            }
        }
        return .init(title: title, sourceFormat: format, points: points, audio: media.index.audio,
                     limitations: limitations, importNotes: notes)
    }

    private static func pair(_ data: Data, at offset: Int) throws -> Clip? {
        let address = try data.u32(offset)
        let length = try data.u32(offset + 4)
        let emptyAddress = address == 0 || address == .max
        let emptyLength = length == 0 || length == .max
        guard emptyAddress == emptyLength else {
            throw PenError.invalid("小达人 DAB 音频偏移或长度缺失（索引位置 \(offset)）。")
        }
        return Clip(offset: address, length: length)
    }

    private static func unmappedCover(_ track: Int, oid: UInt32? = nil) -> ReadingPackage.Limitation {
        .init("封面音频保存在中间包（音轨索引 \(track)），封面入口无法映射为独立点读码。", oid: oid)
    }

    private static func bitmapFooter(_ data: Data) -> Int? {
        let offset = data.count - 0x2008
        guard offset >= 0, data[offset..<(offset + 4)].elementsEqual("BOID".utf8) else { return nil }
        return offset
    }

    private static func bitmapOIDs(_ data: Data, at footer: Int) -> [Int] {
        (0...Int(UInt16.max)).filter { oid in
            data[footer + 4 + oid / 8] & (0x80 >> (oid % 8)) != 0
        }
    }

    private static func checkClips(_ clips: [Clip], lower: Int, upper: Int) throws {
        var end = lower
        for clip in Set(clips).sorted(by: { $0.offset < $1.offset }) {
            guard clip.offset >= end, clip.end <= upper else {
                throw PenError.invalid("小达人音频索引指向重叠或超出正文的区间。")
            }
            end = clip.end
        }
    }
}
