import Foundation
import XCTest
@testable import PenCore

final class G3MergeTests: XCTestCase {
    private func folder() throws -> URL {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: false)
        addTeardownBlock { try FileManager.default.removeItem(at: dir) }
        return dir
    }

    private func source(_ dir: URL, _ title: String, _ codes: [UInt32],
                        playback: ReadingPackage.Playback = .ordered) throws -> URL {
        let file = dir.appendingPathComponent(title + ".penpkg")
        let book = ReadingPackage(title: title, points: codes.map {
            .init(oid: $0, tracks: [0], playback: playback)
        }, audio: [MP3TestFixture.tone])
        try ReadingPackageConversion.encode(book).write(to: file)
        return file
    }

    func testCombinesAndDeduplicates() throws {
        let dir = try folder()
        let inputs = try [source(dir, "A", [81338068, 81338069]), source(dir, "B", [81338069, 81342048])]
        var options = ReadingPackageConversion.Options()
        options.mergeTitle = "第一辑"
        options.bookID = 742
        let result = try ConversionSession.run(ConversionSession.identify(inputs), target: "babybus-g3",
                                               directory: dir, options: options) { _ in }
        XCTAssertEqual(result.succeeded, 2)
        XCTAssertEqual(result.outputs.count, 1)
        let path = try XCTUnwrap(result.outputs.first)
        XCTAssertTrue(path.hasSuffix("第一辑-G3_114_742.bnf"))
        let book = try ReadingPackageConversion.read(URL(fileURLWithPath: path))
        XCTAssertEqual(book.bookID, 742)
        XCTAssertEqual(book.points.map(\.oid), [81338068, 81338069, 81342048])
        XCTAssertEqual(book.audio, [MP3TestFixture.tone])
    }

    func testMergeUsesEachPreviewedFormatAndHonorsExplicitOverride() throws {
        let dir = try folder()
        let renamed = dir.appendingPathComponent("A.bnl")
        try FileManager.default.moveItem(at: source(dir, "A", [10001]), to: renamed)
        let inputs = ConversionSession.identify([renamed, try source(dir, "B", [10002])])
        XCTAssertEqual(inputs.map { $0.identification?.format }, [.penpkg, .penpkg])
        var options = ReadingPackageConversion.Options()
        options.mergeTitle = "合订"
        options.sourceFormat = .bnl
        let rejected = try ConversionSession.run(inputs, target: "babybus-g3", directory: dir, options: options) { _ in }
        XCTAssertEqual(rejected.failed, 2)
        XCTAssertTrue(rejected.outputs.isEmpty)

        options.sourceFormat = nil
        let result = try ConversionSession.run(inputs, target: "babybus-g3", directory: dir, options: options) { _ in }
        XCTAssertEqual(result.succeeded, 2, result.message)
        let output = URL(fileURLWithPath: try XCTUnwrap(result.outputs.first))
        XCTAssertEqual(try ReadingPackageConversion.read(output).points.map(\.oid), [10001, 10002])
    }

    func testRejectsConflictsAndUnsafeNames() throws {
        let dir = try folder()
        let inputs = try [source(dir, "A", [70001]), source(dir, "B", [70001], playback: .cycle)]
        var options = ReadingPackageConversion.Options()
        options.mergeTitle = "合订"
        let result = try ConversionSession.run(ConversionSession.identify(inputs), target: "babybus-g3",
                                               directory: dir, options: options) { _ in }
        XCTAssertEqual(result.failed, 2)
        XCTAssertTrue(result.message.contains("70001"))
        XCTAssertTrue(result.outputs.isEmpty)
        options.mergeTitle = "../unsafe"
        XCTAssertThrowsError(try ConversionSession.run(ConversionSession.identify(inputs), target: "babybus-g3",
                                                       directory: dir, options: options) { _ in })
    }
}
