import Foundation
import XCTest
@testable import PenCore

final class XESImportTests: XCTestCase {
    func testDiscoveryAndMerge() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: dir) }
        for oid: UInt32 in [78000100, 78000200] {
            var data = try BNFWriter.write(template: nil, points: [.init(code: oid, mediaIDs: [0])],
                audio: [MP3TestFixture.tone], playbackModes: [oid: 1], babyBusBookID: 745)
            let url = dir.appendingPathComponent(String(oid) + ".XES")
            try data.write(to: url)
            XCTAssertEqual(try PackageIdentification.inspect(url).format, .babyBusG3)
            XCTAssertEqual(try ReadingPackageConversion.read(url).sourceFormat, .babyBusG3)
            XCTAssertEqual(try Inspector.inspect(url).format, BabyBusG3.title)
            // Keep the v11 audio directory but remove the G3 identity.
            data.replaceSubrange(0xee..<0xf2, with: [0, 0, 0, 0])
            try data.write(to: url)
            XCTAssertEqual(try ReadingPackageConversion.read(url).sourceFormat, .xes)
            XCTAssertTrue(try Inspector.inspect(url).format.contains("XES"))
        }
        let inputs = ConversionSession.identify([dir])
        XCTAssertEqual(inputs.map { $0.identification?.format }, [.xes, .xes])
        XCTAssertFalse(ReadingPackage.Format.outputFormats.contains(.xes))
        var options = ReadingPackageConversion.Options()
        options.mergeTitle = "合订"
        let result = try ConversionSession.run(inputs, target: "babybus-g3", directory: dir, options: options) { _ in }
        let file = URL(fileURLWithPath: try XCTUnwrap(result.outputs.first))
        XCTAssertEqual(try ReadingPackageConversion.read(file).points.map { $0.oid }, [78000100, 78000200])
    }

    func testID3PaddingIsBoundedAndOptIn() throws {
        let tag = Data([73, 68, 51, 3, 0, 0, 0, 0, 0, 0])
        let clip = MP3TestFixture.tone
        let padded = tag + Data(count: 261) + clip
        XCTAssertNil(try BNFBook.strictAudioBounds(padded))
        XCTAssertEqual(try BNFBook.strictAudioBounds(padded, xes: true)?.start, 271)
        XCTAssertNil(try BNFBook.strictAudioBounds(tag + Data(count: 512) + clip, xes: true))
        XCTAssertNil(try BNFBook.strictAudioBounds(tag + Data([0, 1]) + clip, xes: true))
    }
}
