import Foundation

enum G3Merge {
    /// Return the combined model and a manifest of the input hashes for the conversion report.
    static func read(_ sources: [ConversionSession.Input], title: String, options: ReadingPackageConversion.Options,
                     changes: inout [String]) throws
        -> (ReadingPackage, Data) {
        var media = ReadingAudioIndex()
        var points: [UInt32: ReadingPackage.Point] = [:]
        var owners: [UInt32: String] = [:]
        var covers = Set<UInt32>()
        var limitations: [ReadingPackage.Limitation] = []
        var notes = ["合订报告的源摘要为各分册 SHA256 按输入顺序拼接后的 ASCII 文本摘要。"]
        var manifest = Data()
        var duplicates = 0
        for input in sources {
            guard let info = input.identification, input.error == nil else {
                throw PenError.invalid(input.error ?? "合订源文件无法识别。")
            }
            let url = URL(fileURLWithPath: input.path)
            let values = try url.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey])
            guard values.isRegularFile == true, values.isSymbolicLink != true else {
                throw PenError.invalid("合订源文件已变化，请重新添加。")
            }
            let name = url.lastPathComponent
            options.progress?("正在读取分册 \(name)")
            let bytes = try Data(contentsOf: url, options: .mappedIfSafe)
            var book = try ReadingPackageConversion.read(bytes, suffix: url.pathExtension.lowercased(),
                title: url.deletingPathExtension().lastPathComponent, sourceTemplate: options.sourceTemplate,
                as: options.sourceFormat ?? info.format, allowEmptyReferences: options.allowLossy)
            var skipped: [String] = []
            try BabyBusG3.removeCITPlaceholders(from: &book, options: options, changes: &skipped)
            changes += skipped.map { "\(name) · \($0)" }
            guard !book.points.isEmpty else { throw PenError.invalid("\(name) 没有可合订的音频点。") }
            if book.bnlGameContainer != nil, !options.allowLossy {
                throw PenError.invalid("合订仅保留普通点读。含游戏的毛毛虫分册需要允许降级。")
            }
            let hash = bytes.sha256
            manifest.append(contentsOf: hash.utf8)
            notes.append("\(name) · \(book.points.count) 个点位 · SHA256 \(hash)")
            notes += (book.importNotes ?? []).map { "\(name) · \($0)" }
            if book.bnlGameContainer != nil {
                limitations.append(.init("\(name) 的游戏目录不会写入合订包。"))
            }
            limitations += book.limitations
            covers.formUnion(book.coverOIDs)
            var remap: [Int: Int] = [:]
            for point in book.points {
                let tracks = point.tracks.map { id -> Int in
                    if let mapped = remap[id] { return mapped }
                    let mapped = media.insert(book.audio[id])
                    remap[id] = mapped
                    return mapped
                }
                let merged = ReadingPackage.Point(oid: point.oid, tracks: tracks, playback: point.playback)
                if let other = points[point.oid] {
                    guard other == merged else {
                        throw PenError.invalid("点读码 \(point.oid) 在 \(owners[point.oid] ?? "") 和 \(name) 的音频或播放方式不同，无法合订。")
                    }
                    duplicates += 1
                } else {
                    points[point.oid] = merged
                    owners[point.oid] = name
                }
            }
        }
        notes.append("合订 \(sources.count) 册，合并 \(duplicates) 个音频及播放方式相同的重复点位。")
        let merged = ReadingPackage(title: title, coverOIDs: covers.sorted(),
            points: points.values.sorted { $0.oid < $1.oid }, audio: media.audio,
            limitations: limitations, importNotes: notes)
        try merged.validate()
        return (merged, manifest)
    }
}
