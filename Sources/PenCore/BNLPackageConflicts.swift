import Foundation

/// Checks the full registered bounds used by v103's active-book cache, including
/// unmapped slots. It does not model physical OID recognition or refresh caches.
public enum BNLPackageConflicts {
    public static func validateCandidate(data: Data, context: BNLContext, directory: URL,
                                         skipUnverifiableSiblings: Bool = false) throws {
        let candidate = try registration(data: data, context: context)
        let files = try FileManager.default.contentsOfDirectory(at: directory,
            includingPropertiesForKeys: [.isRegularFileKey], options: [])
            .filter { $0.pathExtension.lowercased() == "bnl" }
            .sorted { $0.lastPathComponent < $1.lastPathComponent }
        let incoming = candidate.audioCodes
        var distinct = incoming
        var conflicts: [String] = []
        var skipped = 0
        for file in files {
            let existing: Registration
            do {
                guard try file.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile == true else {
                    throw PenError.invalid("不是普通文件。")
                }
                let bytes = try Data(contentsOf: file, options: .mappedIfSafe)
                if PIYOContainer.recognizes(bytes) { continue }
                existing = try registration(data: bytes, context: context)
            } catch {
                if skipUnverifiableSiblings { skipped += 1; continue }
                throw PenError.invalid("无法检查同目录 BNL「\(file.lastPathComponent)」：\(error.localizedDescription)")
            }
            let low = max(candidate.range.lowerBound, existing.range.lowerBound)
            let high = min(candidate.range.upperBound, existing.range.upperBound)
            if low <= high {
                let installed = existing.audioCodes
                let shared = incoming.intersection(installed)
                distinct.subtract(shared)
                let reason = shared.isEmpty
                    ? "仅注册范围重叠，没有双方都有音频的点读码。"
                    : "双方都有音频的点读码 \(shared.count) 个（\(examples(shared))）。"
                conflicts.append("与同目录 BNL「\(file.lastPathComponent)」的注册范围 \(existing.range.lowerBound)…\(existing.range.upperBound) 冲突：重叠点读码 \(low)…\(high)。\(reason)")
            }
        }
        guard !conflicts.isEmpty else { return }
        var summary = conflicts.joined(separator: "\n")
        if skipped > 0 { summary += "另有 \(skipped) 个文件无法核验，未计入比较。" }
        if !distinct.isEmpty {
            summary += "新包有 \(distinct.count) 个音频点在上述 \(conflicts.count) 个已核验的冲突包中均无对应音频（\(examples(distinct))），请勿直接删除新包。"
        } else if !incoming.isEmpty {
            summary += "新包的音频点在上述包中均有同码音频，录音内容可能不同。"
        }
        throw PenError.registrationConflict(summary + "空槽也可能影响选书，请分开安装。")
    }

    private struct Registration {
        let range: ClosedRange<UInt32>
        let routes: [BNLRoute]
        var audioCodes: Set<UInt32> {
            Set(routes.lazy.filter { !$0.mediaIDs.isEmpty }.map(\.code))
        }
    }

    private static func examples(_ codes: Set<UInt32>) -> String {
        let sample = codes.sorted().prefix(5).map(String.init).joined(separator: "、")
        return codes.count > 5 ? sample + "…" : sample
    }

    private static func registration(data: Data, context: BNLContext) throws -> Registration {
        let book = try BNLBook(data: data, context: context)
        // BNLBook preserves every slot between header194 and198, even index=nil.
        guard let first = book.routes.first, let last = book.routes.last else {
            throw PenError.invalid("BNL 没有可验证的注册范围。")
        }
        // This variant has an optional additional range sector. The current
        // parser covers only the primary pair; never silently ignore extension ranges.
        guard try data.u32(0x1a0) == UInt32.max else {
            throw PenError.invalid("BNL 含尚未支持的扩展注册范围，无法排除冲突。")
        }
        return Registration(range: first.code...last.code, routes: book.routes)
    }
}
