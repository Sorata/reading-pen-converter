import Foundation
import XCTest
@testable import PenCore

final class PortableXDRTests: XCTestCase {
    func testDABVersion3RetainsTwoAlternateClips() throws {
        let first = MP3TestFixture.tone
        let second = try XCTUnwrap(MP3Structure.join(first, first))
        var data = Data(repeating: 0, count: 0x410)
        data.replaceSubrange(0..<4, with: "deb3".utf8)
        data[0x154] = 3
        put(31_000, in: &data, at: 0x17b)
        for (index, audio) in [first, second].enumerated() {
            put(UInt32(data.count), in: &data, at: 0x400 + index * 8)
            put(UInt32(audio.count), in: &data, at: 0x404 + index * 8)
            appendAudio(audio, to: &data, marker: UInt8(index + 10), mask: 0x52)
        }
        appendFooter(&data, oids: [31_000])

        let book = try ReadingPackageConversion.read(data, suffix: "dab", title: "DAB", sourceTemplate: nil)
        XCTAssertEqual(book.points, [.init(oid: 31_000, tracks: [0, 1], playback: .cycle)])
        XCTAssertEqual(book.audio, [first, second])
    }

    func testDARKeepsCoverAudioWithoutInventingACode() throws {
        let audio = MP3TestFixture.tone
        let cover = try XCTUnwrap(MP3Structure.join(audio, audio))
        var data = Data(repeating: 0, count: 0x408)
        data.replaceSubrange(0xc8..<0xee, with: "{00000000-0000-0000-0000-000000000000}".utf8)
        put(1, in: &data, at: 0x14a, bytes: 2)
        data[0x154] = 2
        put(27_100, in: &data, at: 0x17b)
        put(UInt32(data.count), in: &data, at: 0x400)
        put(UInt32(audio.count), in: &data, at: 0x404)
        appendAudio(audio, to: &data, marker: 47, mask: 0x52)
        put(UInt32(data.count), in: &data, at: 0x17f)
        put(UInt32(cover.count), in: &data, at: 0x183)
        appendAudio(cover, to: &data, marker: 73, mask: 0x52)
        appendFooter(&data, oids: [25_001])

        let book = try ReadingPackageConversion.read(data, suffix: "dar", title: "DAR", sourceTemplate: nil)
        XCTAssertEqual(book.points, [.init(oid: 27_100, tracks: [0])])
        XCTAssertEqual(book.coverOIDs, [])
        XCTAssertEqual(book.audio, [audio, cover])
        XCTAssertEqual(book.limitations.count, 1)
        XCTAssertTrue(book.limitations[0].detail.contains("音轨索引 1"))
        try verifyNativeRestore(data, format: .dar)
    }

    func testDABGuideRowsUseBodyCodeBaseAndPreserveCover() throws {
        let audio = MP3TestFixture.tone
        let cover = try XCTUnwrap(MP3Structure.join(audio, audio))
        // Eight guide rows followed by three body rows, with the middle row absent.
        let audioStart = 0x400 + 11 * 8
        var data = Data(repeating: 0, count: audioStart)
        data.replaceSubrange(0..<4, with: "deb3".utf8)
        data[0x154] = 2
        put(30_105, in: &data, at: 0x14c)
        put(30_001, in: &data, at: 0x17b)
        data.replaceSubrange(0x400..<audioStart, with: repeatElement(UInt8.max, count: audioStart - 0x400))
        for row in [0, 8, 10] {
            put(UInt32(data.count), in: &data, at: 0x400 + row * 8)
            put(UInt32(audio.count), in: &data, at: 0x404 + row * 8)
            appendAudio(audio, to: &data, marker: UInt8(0x90 + row), mask: 0x52)
        }
        put(UInt32(data.count), in: &data, at: 0x17f)
        put(UInt32(cover.count), in: &data, at: 0x183)
        appendAudio(cover, to: &data, marker: 0xe3, mask: 0x52)
        appendFooter(&data, oids: [30_001, 30_003])

        let book = try ReadingPackageConversion.read(data, suffix: "das", title: "DAS", sourceTemplate: nil)
        XCTAssertEqual(book.points.map(\.oid), [30_001, 30_003, 30_105])
        XCTAssertEqual(book.coverOIDs, [30_105])
        XCTAssertEqual(book.audio, [audio, cover])
        XCTAssertEqual(book.limitations.count, 1)
        try verifyNativeRestore(data, format: .das)

        // An absent offset with a populated extent invalidates the row.
        var malformed = data
        put(.max, in: &malformed, at: 0x400 + 8 * 8)
        XCTAssertThrowsError(try PortableXDR.read(malformed, title: "", sourceFormat: .das))

        // Similar spacing alone cannot justify a different set of point codes.
        data.removeLast(0x2008)
        appendFooter(&data, oids: [30_101, 30_109, 30_111])
        XCTAssertThrowsError(try PortableXDR.read(data, title: "", sourceFormat: .das))
    }

    func testUNBDescriptorCountIsIndependentOfSparseOIDRows() throws {
        let first = MP3TestFixture.tone
        let second = try XCTUnwrap(MP3Structure.join(first, first))
        let cover = try XCTUnwrap(MP3Structure.join(second, first))
        let key1: UInt32 = 0x7112
        let key2: UInt32 = 0x1780
        let start = 0xc9 + cover.count
        let descriptorStart = start + 3 * 12
        let audioStart = descriptorStart + 4 * 8
        var data = Data(repeating: 0, count: 0xc8)
        data.replaceSubrange(0..<3, with: "UNB".utf8)
        data.replaceSubrange(0x3f..<0x5f, with: repeatElement(UInt8(ascii: "a"), count: 32))
        data[0x5f] = 1
        data[0x61] = 2
        put(31_007 ^ key1, in: &data, at: 0x8d, bytes: 2)
        put(31_009 ^ key1, in: &data, at: 0x8f, bytes: 2)
        put(4, in: &data, at: 0x93, bytes: 2)
        put(key1, in: &data, at: 0xa1, bytes: 2)
        put(key2, in: &data, at: 0xa3, bytes: 2)
        put(UInt32(start - 0xc9) ^ key1, in: &data, at: 0xc4)
        appendAudio(cover, to: &data, marker: 0xb2, mask: 0x4e)
        data.append(contentsOf: repeatElement(0, count: audioStart - data.count))
        for (slot, audio) in [first, second, second, first].enumerated() {
            let row = slot < 3 ? 0 : 2
            let descriptor = descriptorStart + slot * 8
            let cell = start + row * 12 + (row == 0 ? slot * 3 : 0)
            put(UInt32(descriptor) ^ key1, in: &data, at: cell, bytes: 3)
            put(UInt32(data.count) ^ key2, in: &data, at: descriptor)
            put(UInt32(audio.count) ^ key1, in: &data, at: descriptor + 4)
            appendAudio(audio, to: &data, marker: UInt8(slot + 10), mask: 0x4e)
        }
        appendFooter(&data, oids: [31_007, 31_009])

        let book = try ReadingPackageConversion.read(data, suffix: "unb", title: "UNB", sourceTemplate: nil)
        XCTAssertEqual(book.points.map(\.oid), [31_007, 31_009])
        XCTAssertEqual(book.points[0].playback, .cycle)
        XCTAssertEqual(book.points[0].tracks.map { book.audio[$0] }, [first, second])
        XCTAssertEqual(book.audio, [cover, first, second])
        XCTAssertEqual(book.limitations.map(\.oid), [nil, 31_007])
        XCTAssertTrue(book.limitations[0].detail.contains("音轨索引 0"))
        try verifyNativeRestore(data, format: .unb)

        var installed = data
        put(0, in: &installed, at: 0x5f, bytes: 2)
        put(45_500 ^ key1, in: &installed, at: 0x8d, bytes: 2)
        let rebased = try ReadingPackageConversion.read(installed, suffix: "dar", title: "DAR", sourceTemplate: nil)
        XCTAssertEqual(rebased.points.map(\.oid), [45_500, 45_502])
        XCTAssertEqual(rebased.audio, book.audio)

        put(3, in: &data, at: 0x93, bytes: 2)
        XCTAssertThrowsError(try PortableXDR.read(data, title: "", sourceFormat: .unb))
    }

    private func put(_ value: UInt32, in data: inout Data, at offset: Int, bytes: Int = 4) {
        for i in 0..<bytes { data[offset + i] = UInt8(truncatingIfNeeded: value >> (8 * i)) }
    }

    private func verifyNativeRestore(_ data: Data, format: ReadingPackage.Format) throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: folder) }
        let input = folder.appendingPathComponent("source.\(format.fileExtension)")
        let middle = folder.appendingPathComponent("source.penpkg")
        let target = folder.appendingPathComponent("restored.\(format.fileExtension)")
        try data.write(to: input)
        _ = try ReadingPackageConversion.convert(input, to: middle, as: .penpkg)
        _ = try ReadingPackageConversion.convert(middle, to: target, as: format)
        XCTAssertEqual(try Data(contentsOf: target), data)
        var changed = try ReadingPackageConversion.read(middle)
        changed.revision = 2
        let edited = folder.appendingPathComponent("edited.penpkg")
        try ReadingPackageConversion.encode(changed).write(to: edited)
        let destination = folder.appendingPathComponent("edited.\(format.fileExtension)")
        XCTAssertThrowsError(try ReadingPackageConversion.convert(edited, to: destination, as: format))
        XCTAssertFalse(FileManager.default.fileExists(atPath: destination.path))
    }

    private func appendAudio(_ audio: Data, to data: inout Data, marker: UInt8, mask: UInt8) {
        data.append(marker)
        for (position, byte) in audio.enumerated() {
            data.append(byte ^ marker ^ (position.isMultiple(of: 2) ? 0 : mask))
        }
    }

    private func appendFooter(_ data: inout Data, oids: [Int]) {
        data.append(contentsOf: "BOID".utf8)
        var bitmap = Data(repeating: 0, count: 8192)
        for oid in oids { bitmap[oid / 8] |= 0x80 >> (oid % 8) }
        data.append(bitmap)
        data.append(contentsOf: "EOID".utf8)
    }
}
