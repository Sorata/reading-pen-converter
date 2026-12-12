import Foundation
import XCTest
@testable import PenCore

final class PIYOBookTests: XCTestCase {
    private let oid: UInt32 = 100_489_031

    // One route in the independently verified Ver03 BXL layout. Raw constants
    // are for key 0x78, with no audio from the original book.
    private func template() -> Data {
        let audio = MP3TestFixture.tone
        let sectors = (audio.count + 511) / 512
        let clipStart = 0x10400
        var data = Data(repeating: 0, count: clipStart + sectors * 512)
        data.replaceSubrange(0x1c0..<0x1e0, with: PIYOContainer.signature)
        data.replaceSubrange(0x1e0..<0x1ed, with: "20210926Ver03".utf8)
        data.replaceSubrange(0x1ed..<0x1f0, with: [255, 255, 255] as [UInt8])
        data[0x160] = 0xb8
        data[0x164] = 0x47
        NODOpenBook.put(&data, 0x1b8, 0x3619565e)
        NODOpenBook.put(&data, 0xb8, 0x5af4f08f)
        NODOpenBook.put(&data, 0, 0x5a49116f)
        func field(_ offset: Int, _ value: UInt32) {
            let swapped = ((~value & 0x00ff00ff) << 8) | ((~value & 0xff00ff00) >> 8)
            let bytes = (0..<4).reduce(UInt32(0)) { result, index in
                let b = UInt8(truncatingIfNeeded: swapped >> (index * 8))
                return result | (UInt32(((b >> 3) | (b << 5)) &+ 32) << (index * 8))
            }
            NODOpenBook.put(&data, offset, PIYOContainer.encode(bytes, parameter: 0x78))
        }
        field(0x04, 0x27a); field(0xa0, 0x27a); field(0x20, 8201)
        field(0x194, oid); field(0x198, oid)
        field(0x30, 1); field(0x150, .max); field(0x19c, .max)
        field(0x190, 0x266); field(0x1a0, 0x272)
        field(0x200, .max); field(0x204, 0x262)
        let events = [
            0x10, 0x14, 0x18, 0x24, 0x2c, 0x8c, 0x38, 0x174, 0x15c, 0x170,
            0x80, 0x84, 0x44, 0x88, 0x168, 0x16c, 0x94, 0x98, 0x3c, 0x154,
            0x158, 0x78, 0x28, 0xc0, 0xc4, 0xc8, 0xcc, 0xd0, 0xd4, 0xd8,
            0xdc, 0x48, 0x4c, 0x50, 0x54, 0x58, 0x5c, 0x60, 0x64, 0x68, 0x6c
        ]
        for (index, offset) in events.enumerated() { field(offset, UInt32(0x208 + index * 2)) }
        field(0x1b4, 0x25a)
        data[0x25a] = 1
        NODOpenBook.put(&data, 0x25e, 1)
        NODOpenBook.put(&data, 0x262, 0x20080001)
        field(0x266, .max); field(0x26a, 0x26e)
        field(0x272, .max); field(0x276, .max)
        for index in 0...8200 { field(0x27a + 8 * index, UInt32(clipStart)); field(0x27e + 8 * index, 0) }
        field(0x27e + 8 * 8200, 0x01000000 | UInt32(sectors))
        NODOpenBook.put(&data, 0x27a + 8 * 8201, UInt32(data.count))
        let keyTable = BNLContext.v103.table1
        let keys = keyTable[0xb8..<0xc8].map(BNLBook.key)
        let padded = audio + Data(repeating: 0, count: sectors * 512 - audio.count)
        data.replaceSubrange(clipStart..<data.count, with: BNLBook.encodeAudio(padded, offset: clipStart, keys: keys))
        return data
    }

    func testReadsDirectOIDAndRebuildsBothNativeModes() throws {
        let native = template()
        let read = try PIYOBook.read(native, title: "PIYO")
        XCTAssertEqual(read.sourceFormat, .bxl)
        XCTAssertEqual(read.points, [.init(oid: oid, tracks: [0])])
        XCTAssertEqual(read.audio, [MP3TestFixture.tone])

        // Two new high OIDs and two clips force directory and payload relocation.
        let clip = MP3TestFixture.tone
        let longer = try XCTUnwrap(MP3Structure.join(clip, clip))
        let authored = ReadingPackage(title: "PIYO", points: [
            .init(oid: oid + 42, tracks: [1]), .init(oid: oid + 43, tracks: [0])
        ], audio: [clip, longer])
        for format: ReadingPackage.Format in [.piyoBNL, .bxl] {
            let rebuilt = try PIYOBook.write(authored, template: native, as: format)
            let verified = try PIYOBook.read(rebuilt, title: "PIYO")
            XCTAssertEqual(verified.sourceFormat, format)
            try authored.verifyAudio(in: verified)
        }
    }

    func testPortablePIYOReimportKeepsMP3ContentWithoutSourcePadding() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: directory) }
        let input = directory.appendingPathComponent("padded.penpkg")
        let reference = directory.appendingPathComponent("template.bxl")
        try template().write(to: reference)
        let tagged = MP3TestFixture.tone + Data("TAG".utf8) + Data(repeating: 0, count: 125)
        let points: [ReadingPackage.Point] = [.init(oid: oid + 1, tracks: [0])]
        let book = ReadingPackage(title: "Padding", points: points,
                                  audio: [tagged + Data(repeating: 0, count: 640)])
        try ReadingPackageConversion.encode(book).write(to: input)
        var options = ReadingPackageConversion.Options()
        options.template = reference

        for format: ReadingPackage.Format in [.piyoBNL, .bxl] {
            let output = directory.appendingPathComponent("padded." + format.fileExtension)
            _ = try ReadingPackageConversion.convert(input, to: output, as: format, options: options)
            let decoded = try ReadingPackageConversion.read(output, as: format)
            XCTAssertEqual(decoded.points, points)
            XCTAssertEqual(decoded.audio, [tagged])
        }
    }

    func testRejectsUnsupportedSecondaryRoutesAndNoncontiguousOutput() throws {
        let native = template()
        var modified = native
        modified[0x26e] = 1
        XCTAssertThrowsError(try PIYOBook.read(modified, title: ""))
        let sparse = ReadingPackage(title: "PIYO", points: [
            .init(oid: oid, tracks: [0]), .init(oid: oid + 2, tracks: [0])
        ], audio: [MP3TestFixture.tone])
        XCTAssertThrowsError(try PIYOBook.write(sparse, template: native, as: .bxl))
        XCTAssertThrowsError(try PIYOBook.write(sparse, template: nil, as: .bxl))
    }
}
