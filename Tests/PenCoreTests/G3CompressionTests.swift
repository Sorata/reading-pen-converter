import Foundation
import XCTest
@testable import PenCore

final class G3CompressionTests: XCTestCase {
    private func folder() throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: false)
        addTeardownBlock { try FileManager.default.removeItem(at: url) }
        return url
    }

    func testRejectsInvalidOptionsBeforeReading() throws {
        var options = ReadingPackageConversion.Options()
        XCTAssertNil(options.mp3Bitrate)
        let dir = try folder()
        for (format, rate) in [(ReadingPackage.Format.penpkg, 64), (.babyBusG3, 100)] {
            options.mp3Bitrate = rate
            let output = dir.appendingPathComponent("out." + format.fileExtension)
            XCTAssertThrowsError(try ReadingPackageConversion.convert(dir.appendingPathComponent("missing"),
                to: output, as: format, options: options)) { error in
                XCTAssertTrue(error.localizedDescription.contains("音频压缩"))
            }
            XCTAssertFalse(FileManager.default.fileExists(atPath: output.path))
        }
    }

    func testLowBitrateNeedsNoEncoder() throws {
        // MPEG-1, 48 kbps, 44.1 kHz mono.
        let frame = Data([0xff, 0xfb, 0x30, 0xc0]) + Data(count: 152)
        let clip = Data(Array(repeating: frame, count: 20).joined())
        var book = ReadingPackage(title: "Test", points: [.init(oid: 104001, tracks: [0])], audio: [clip])
        for rate in G3Compression.rates {
            let summary = try G3Compression.apply(to: &book, rate: rate, progress: nil)
            XCTAssertTrue(summary.contains("0/1"))
            XCTAssertEqual(book.audio, [clip])
        }
    }

    func testCompressedMergeAndRenumber() throws {
        guard ProcessInfo.processInfo.environment["PEN_TEST_FFMPEG"] == "1" else {
            throw XCTSkip("Set PEN_TEST_FFMPEG=1 to test libmp3lame")
        }
        let source = try folder(), destination = try folder()
        let clip = Data(Array(repeating: MP3TestFixture.tone, count: 8).joined())
        for oid: UInt32 in [104001, 104007] {
            let book = ReadingPackage(title: "Test", points: [
                .init(oid: oid, tracks: [0, 0], playback: .cycle)
            ], audio: [clip])
            try ReadingPackageConversion.encode(book).write(to: source.appendingPathComponent("\(oid).penpkg"))
        }
        var options = ReadingPackageConversion.Options()
        options.mergeTitle = "Test"
        options.mp3Bitrate = 96
        let result = try ConversionSession.run(ConversionSession.identify([source]), target: "babybus-g3",
            directory: destination, options: options) { _ in }
        let input = URL(fileURLWithPath: try XCTUnwrap(result.outputs.first))
        let first = try ReadingPackageConversion.read(input)
        XCTAssertEqual(first.audio.count, 1)
        XCTAssertLessThan(first.audio[0].count, clip.count)
        XCTAssertEqual(first.points.map(\.oid), [104001, 104007])
        XCTAssertTrue(first.points.allSatisfy { $0.playback == .cycle && $0.tracks == [0, 0] })
        options.mergeTitle = nil
        options.bookID = 749
        options.mp3Bitrate = 64
        let output = try folder().appendingPathComponent("book_114_749.bnf")
        let report = try ReadingPackageConversion.convert(input, to: output, as: .babyBusG3, options: options)
        let second = try ReadingPackageConversion.read(output)
        XCTAssertEqual(second.points, first.points)
        XCTAssertEqual(second.bookID, 749)
        XCTAssertLessThan(second.audio[0].count, first.audio[0].count)
        XCTAssertTrue(report.changes.contains { $0.contains("节省") })
        var third = second
        _ = try G3Compression.apply(to: &third, rate: 48, progress: nil)
        XCTAssertLessThan(third.audio[0].count, second.audio[0].count)
    }
}
