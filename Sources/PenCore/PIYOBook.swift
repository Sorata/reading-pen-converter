import Foundation

/// PIYO's contiguous, ordinary audio directory. PIYO and Chomp BNL share the
/// media transform, but their pointer encoding and secondary tables differ.
enum PIYOBook {
    private static let eventFields = [
        0x10, 0x14, 0x18, 0x24, 0x2c, 0x8c, 0x38, 0x174, 0x15c, 0x170,
        0x80, 0x84, 0x44, 0x88, 0x168, 0x16c, 0x94, 0x98, 0x3c, 0x154,
        0x158, 0x78, 0x28, 0xc0, 0xc4, 0xc8, 0xcc, 0xd0, 0xd4, 0xd8,
        0xdc, 0x48, 0x4c, 0x50, 0x54, 0x58, 0x5c, 0x60, 0x64, 0x68, 0x6c
    ]
    private static let mediaBase = 8200
    private static let invalidBody = PenError.invalid("小猴正文不是已核验的连续码、单模式音频目录。")

    private struct Directory {
        let format: ReadingPackage.Format
        let version: String
        let parameter: UInt8
        let keys: [UInt8]
        let firstOID: UInt32
        let slots: [Int]
        let tracks: [BNLMedia]

        init(_ data: Data) throws {
            let header = try PIYOContainer.inspect(data)
            format = header.format
            version = header.version
            parameter = header.parameter
            let context = BNLContext.v103
            let seed = Int(data[0x160])
            keys = (0..<16).map { BNLBook.key(context.table1[(seed + $0) & 255]) }
            let firstKey = BNLBook.key(context.table1[2])
            let secondKey = BNLBook.key(context.table2[Int(data[0x164])])
            let tag = try data.u32(0x1b8)
            guard firstKey == 68, secondKey == parameter,
                  (0..<4).map({ BNLBook.decodeByte(UInt8(truncatingIfNeeded: tag >> ($0 * 8)), firstKey, secondKey) }) ==
                    [0x02, 0x42, 0x58, 0x47] else { throw invalidBody }
            let parameter = header.parameter
            func pointer(_ field: Int) throws -> Int {
                Int(decodePointer(try data.u32(field), parameter: parameter))
            }
            let routeTable = try pointer(0), mediaTable = try pointer(4), mediaCount = try pointer(0x20)
            let first = try pointer(0x194), last = try pointer(0x198)
            let secondary = try pointer(0x190), inactiveTable = try pointer(0x1a0)
            let reserved = Int(UInt32.max)
            guard routeTable == 512, first > 0, last >= first, last - first < 65_535,
                  try pointer(0x1c) == last - first, try pointer(0x30) == 1,
                  try pointer(0x34) == 0, try pointer(0x19c) == reserved,
                  try pointer(0x150) == reserved, try pointer(routeTable) == reserved,
                  try pointer(0xa0) == mediaTable, mediaCount > mediaBase, mediaCount <= 65_536,
                  secondary < inactiveTable, inactiveTable < mediaTable,
                  mediaTable <= data.count - mediaCount * 8 else { throw invalidBody }
            firstOID = UInt32(first)
            let count = last - first + 1, pointerBytes = (count + 1) * 4
            var cursor = routeTable + pointerBytes
            for field in eventFields {
                guard try pointer(field) == cursor, try data.u16(cursor) == 0 else { throw invalidBody }
                cursor += 2
            }
            guard cursor <= secondary - 4 - count * 4,
                  try pointer(0x1b4) == cursor, try data.u16(cursor) == count,
                  try data.u16(cursor + 2) == 0 else { throw invalidBody }
            cursor += 4
            for index in 1...count {
                guard try data.u32(cursor) == index else { throw invalidBody }
                cursor += 4
            }
            guard cursor + count * 4 == secondary, try pointer(secondary) == reserved,
                  inactiveTable == secondary + pointerBytes + count * 4,
                  mediaTable == inactiveTable + pointerBytes else { throw invalidBody }
            var routes: [Int] = []
            routes.reserveCapacity(count)
            for index in 1...count {
                let secondaryRecord = secondary + pointerBytes + (index - 1) * 4
                let media = Int(try data.u16(cursor + 2))
                guard try pointer(routeTable + index * 4) == cursor, try data.u16(cursor) == 1,
                      try pointer(secondary + index * 4) == secondaryRecord, try data.u32(secondaryRecord) == 0,
                      try pointer(inactiveTable + index * 4) == reserved,
                      (mediaBase..<mediaCount).contains(media) else { throw invalidBody }
                routes.append(media)
                cursor += 4
            }
            guard try pointer(inactiveTable) == reserved else { throw invalidBody }
            slots = routes

            let body = try pointer(mediaTable), directoryEnd = mediaTable + mediaCount * 8
            guard body >= directoryEnd + 4, body - directoryEnd - 4 < 512, body.isMultiple(of: 512),
                  body <= data.count, try data.u32(directoryEnd) == data.count,
                  data[(directoryEnd + 4)..<body].allSatisfy({ $0 == 0 }) else { throw invalidBody }
            for slot in 0..<mediaBase {
                let field = mediaTable + slot * 8
                guard try pointer(field) == body, try pointer(field + 4) == 0 else { throw invalidBody }
            }
            var audio: [BNLMedia] = []
            var offset = body
            for slot in mediaBase..<mediaCount {
                let field = mediaTable + slot * 8
                let metadata = try pointer(field + 4), length = (metadata & 0xffffff) * 512
                guard try pointer(field) == offset, metadata >> 24 == 1, length > 0,
                      length <= data.count - offset else { throw invalidBody }
                audio.append(.init(id: slot, offset: offset, allocatedLength: length, codec: 1))
                offset += length
            }
            guard offset == data.count else { throw invalidBody }
            tracks = audio
        }
    }

    static func read(_ data: Data, title: String) throws -> ReadingPackage {
        let data = Data(data)
        let directory = try Directory(data)
        var audio = ReadingAudioIndex()
        var bySlot: [Int: Int] = [:]
        for track in directory.tracks {
            let allocated = BNLBook.decodeAudio(data, offset: track.offset, length: track.allocatedLength, keys: directory.keys)
            guard let bounds = MP3Structure.bounds(allocated), bounds.padding < 512 else {
                throw PenError.invalid("小猴媒体槽 \(track.id) 的 MP3 或扇区填充不完整。")
            }
            let bytes = allocated.subdata(in: 0..<bounds.contentEnd)
            _ = try MP3Decoder.validate(bytes)
            bySlot[track.id] = audio.insert(bytes)
        }
        let points = try directory.slots.enumerated().map { index, slot in
            guard let id = bySlot[slot] else { throw invalidBody }
            return ReadingPackage.Point(oid: directory.firstOID + UInt32(index), tracks: [id])
        }
        return ReadingPackage(title: title, sourceFormat: directory.format, points: points, audio: audio.audio,
            importNotes: ["小猴 \(directory.version) 正文含 \(directory.slots.count) 个点读码和 \(directory.tracks.count) 个 MP3 槽。", "原包的封面或选书动作未单独识别。"])
    }

    static func write(_ book: ReadingPackage, template: Data?, as target: ReadingPackage.Format) throws -> Data {
        guard let template else { throw PenError.invalid("重建小猴正文需要原厂 BNL/BXL 模板。") }
        let templateData = Data(template), directory = try Directory(templateData)
        guard directory.version == "20210926Ver03" else {
            throw PenError.invalid("小猴正文写出只支持已核验的 Ver03 原厂模板。")
        }
        try book.validate()
        let points = book.points.sorted { $0.oid < $1.oid }
        guard let first = points.first, let last = points.last, points.count <= 65_535,
              UInt64(last.oid) - UInt64(first.oid) + 1 == UInt64(points.count),
              points.allSatisfy({ $0.tracks.count == 1 }), book.coverOIDs.isEmpty else {
            throw PenError.invalid("小猴模板写出需要连续的点读码、每点一段 MP3，封面应作为普通点位。")
        }
        let trackIDs = Set(points.flatMap(\.tracks)).sorted()
        let mediaCount = mediaBase + trackIDs.count
        guard mediaCount <= 65_536 else { throw PenError.invalid("小猴模板媒体槽数量超限。") }
        let byID = Dictionary(uniqueKeysWithValues: trackIDs.enumerated().map { ($0.element, $0.offset + mediaBase) })
        let parameter = directory.parameter
        let parameterSentinel = encodePointer(UInt32.max, parameter: parameter)
        var output = Data(templateData.prefix(512))
        func setPointer(_ field: Int, _ value: Int) throws {
            guard let word = UInt32(exactly: value) else { throw PenError.invalid("小猴包超过 32 位偏移范围。") }
            let raw = encodePointer(word, parameter: parameter)
            guard decodePointer(raw, parameter: parameter) == word else {
                throw PenError.invalid("小猴文件偏移不能无损逆编码。")
            }
            NODOpenBook.put(&output, field, raw)
        }
        func append16(_ word: Int) {
            output.append(UInt8(truncatingIfNeeded: word))
            output.append(UInt8(truncatingIfNeeded: word >> 8))
        }
        let pointerBytes = (points.count + 1) * 4
        output.append(Data(repeating: 0, count: pointerBytes))
        NODOpenBook.put(&output, 512, parameterSentinel)
        try setPointer(0x1c, points.count - 1)
        try setPointer(0x194, Int(first.oid))
        try setPointer(0x198, Int(last.oid))
        for field in eventFields {
            try setPointer(field, output.count)
            append16(0)
        }
        try setPointer(0x1b4, output.count)
        append16(points.count)
        append16(0)
        for index in 1...points.count { output.appendWord(UInt32(index)) }
        for (index, point) in points.enumerated() {
            guard let slot = byID[point.tracks[0]] else { throw invalidBody }
            try setPointer(512 + (index + 1) * 4, output.count)
            append16(1)
            append16(slot)
        }
        let secondary = output.count
        try setPointer(0x190, secondary)
        output.append(Data(repeating: 0, count: pointerBytes + points.count * 4))
        NODOpenBook.put(&output, secondary, parameterSentinel)
        for index in 1...points.count {
            try setPointer(secondary + index * 4, secondary + pointerBytes + (index - 1) * 4)
        }
        try setPointer(0x1a0, output.count)
        for _ in 0...points.count { output.appendWord(parameterSentinel) }
        let mediaTable = output.count
        try setPointer(4, mediaTable)
        try setPointer(0xa0, mediaTable)
        try setPointer(0x20, mediaCount)
        let sizeField = mediaTable + mediaCount * 8
        output.append(Data(repeating: 0, count: mediaCount * 8 + 4))
        output.append(Data(repeating: 0, count: (512 - output.count % 512) % 512))
        let body = output.count
        for index in 0..<mediaBase {
            try setPointer(mediaTable + index * 8, body)
            try setPointer(mediaTable + index * 8 + 4, 0)
        }
        for (index, id) in trackIDs.enumerated() {
            let bytes = book.audio[id], offset = output.count
            guard let bounds = MP3Structure.bounds(bytes) else { throw invalidBody }
            let sectors = (bounds.contentEnd + 511) / 512
            guard sectors <= 0xffffff, offset <= Int(UInt32.max) - sectors * 512 else {
                throw PenError.invalid("小猴媒体长度超出原生格式范围。")
            }
            let entry = mediaTable + (mediaBase + index) * 8
            try setPointer(entry, offset)
            try setPointer(entry + 4, 0x01000000 | sectors)
            var padded = bytes.subdata(in: 0..<bounds.contentEnd)
            padded.append(Data(repeating: 0, count: sectors * 512 - padded.count))
            output.append(BNLBook.encodeAudio(padded, offset: offset, keys: directory.keys))
        }
        NODOpenBook.put(&output, sizeField, UInt32(output.count))
        return try PIYOContainer.write(output, as: target)
    }

    private static func decodePointer(_ raw: UInt32, parameter: UInt8) -> UInt32 {
        if raw == 0 || raw == UInt32.max { return raw }
        let word = raw &- 0x3523eb8a
        let rotated = (0..<4).reduce(UInt32(0)) { result, index in
            let byte = UInt8(truncatingIfNeeded: word >> (index * 8))
            return result | UInt32(BNLBook.decodeByte(byte, 68, parameter)) << (index * 8)
        }
        return ~BNLBook.swapBytes(rotated)
    }

    private static func encodePointer(_ value: UInt32, parameter: UInt8) -> UInt32 {
        let word = BNLBook.swapBytes(~value)
        return (0..<4).reduce(UInt32(0)) { result, index in
            let byte = UInt8(truncatingIfNeeded: word >> (index * 8))
            return result | UInt32(BNLBook.encodeByte(byte, 68, parameter)) << (index * 8)
        } &+ 0x3523eb8a
    }
}
