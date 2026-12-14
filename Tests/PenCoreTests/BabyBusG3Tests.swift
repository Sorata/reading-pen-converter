import Foundation
import XCTest
@testable import PenCore

final class BabyBusG3Tests: XCTestCase {
    private let tone = MP3TestFixture.tone
    private let target = ReadingPackage.Format.babyBusG3

    private func folder() throws -> URL {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: false)
        addTeardownBlock { try FileManager.default.removeItem(at: dir) }
        return dir
    }

    private func make(_ codes: [UInt32], id: UInt32 = 9601) throws -> Data {
        try BNFWriter.write(template: nil, points: codes.map { .init(code: $0, mediaIDs: [0]) },
                            audio: [tone], playbackModes: [:], babyBusBookID: id)
    }

    func testG3SplitRangeMatchesSampleShapeWithoutSystemSelectorsOrOldMedia() throws {
        XCTAssertEqual(BabyBusG3.header.count, 0x6200)
        XCTAssertEqual(BabyBusG3.header.sha256, "7a4a10ea9a3d4671d6f03c175da10b8342e3b60c08dd0e5d6d11f1bafb876b6a")
        let codes = Array(UInt32(71211)...71286).filter { $0 != 71233 }
        let result = try make(codes)
        let book = try BNFBook(data: result)
        XCTAssertEqual(try BabyBusG3.validate(result, book: book), 9601)
        XCTAssertThrowsError(try BNFTemplateProfile.validate(result))
        XCTAssertEqual(try result.u16(0xd4), 1)
        XCTAssertEqual(try result.u32(0xd6), 71211)
        XCTAssertEqual(try result.u32(0xda), 71286)
        XCTAssertEqual(try result.u32(0xee), 9601)
        XCTAssertEqual(book.ranges.map { [$0.start, $0.end] }, [[71211, 71232], [71234, 71286]])
        XCTAssertEqual(book.layout.commandOrigin, 0x6400)
        XCTAssertEqual(book.layout.commandCount, 75)
        XCTAssertEqual(book.layout.mediaTableOrigin, 0x6800)
        XCTAssertNil(book.layout.playlistOrigin)
        XCTAssertEqual(book.media.count, 1)
        XCTAssertEqual(book.media[0].offset, 0x6a00)
        XCTAssertEqual(result.count, 0x6a00 + (tone.count + 511) / 512 * 512)
        XCTAssertEqual(try book.audioRoutes().map(\.oid), codes)
        XCTAssertTrue(book.commands.dropLast().allSatisfy {
            $0.type == 2 && $0.randomWord == 0xe626c010 && $0.trailingWord == 1 && $0.reference == 0
        })
        let bytes = try book.decodedMediaAllocation(at: 0)
        XCTAssertEqual(bytes.prefix(tone.count), tone)
        XCTAssertTrue(bytes.dropFirst(tone.count).allSatisfy { $0 == 0 })
    }

    func testSparseBookKeepsHolesPlaybackAndMetadata() throws {
        let tagged = tone + Data("TAG".utf8) + Data(repeating: 0, count: 125)
        let codes: [UInt32] = [91881472, 91881474, 91881941]
        let result = try BNFWriter.write(template: nil, points: [
            .init(code: codes[2], mediaIDs: [1]), .init(code: codes[0], mediaIDs: [0]),
            .init(code: codes[1], mediaIDs: [1, 0, 1])
        ], audio: [tone, tagged], playbackModes: [codes[1]: 0], babyBusBookID: 1472)
        let book = try BNFBook(data: result)
        XCTAssertEqual(book.ranges.count, 2)
        XCTAssertEqual(book.layout.commandCount, 4)
        XCTAssertEqual(try book.audioRoutes().map(\.mediaIndices), [[0], [], [1, 0, 1], [1]])
        let decoded = try ReadingPackage.readBNF(result, title: "G3")
        XCTAssertEqual(decoded.sourceFormat, target)
        XCTAssertEqual(decoded.bookID, 1472)
        XCTAssertEqual(decoded.points.map(\.oid), codes)
        XCTAssertEqual(decoded.audio, [tone, tagged])
        XCTAssertEqual(decoded.points[1].playback, .cycle)
        XCTAssertEqual(decoded.points[1].tracks, [1, 0, 1])
        XCTAssertTrue(decoded.limitations.isEmpty)
    }

    func testG3RegistrationCoversHolesAndDetectsBookNumberReuse() throws {
        let a = try PackageConflicts.Package(name: "A", data: make([71211, 71213]))
        let b = try PackageConflicts.Package(name: "B", data: make([71212], id: 9602))
        let c = try PackageConflicts.Package(name: "C", data: make([80704350], id: 9601))
        XCTAssertEqual(PackageConflicts.firstMatch(code: 71212, packages: [a,b]), 0)
        XCTAssertNil(PackageConflicts.firstMatch(code: 9601, packages: [a]))
        let conflicts = PackageConflicts.detect([a,b,c])
        XCTAssertEqual(conflicts.map(\.kind), [.highCodeRangeOverlap, .babyBusBookIDDuplicate])
        XCTAssertEqual(conflicts.map(\.affectedCodes.start), [71212, 9601])
    }

    func testBatchNeedsNoTemplateAndAvoidsBookIDCollisions() throws {
        XCTAssertEqual(target.targetTemplatePolicy, .none)
        XCTAssertEqual(target.fileExtension, "bnf")
        XCTAssertTrue(target.supportsBookID)
        let dir = try folder()
        let sources = try [UInt32(71211), 80211].map { oid in
            let url = dir.appendingPathComponent("\(oid).penpkg")
            let source = ReadingPackage(title: "测试", sourceFormat: .bnl, bookID: 378,
                                        points: [.init(oid: oid, tracks: [0])], audio: [tone])
            try ReadingPackageConversion.encode(source).write(to: url)
            return url
        }
        let summary = try ConversionSession.run(ConversionSession.identify(sources), target: "babybus-g3",
                                                directory: dir, options: .init()) { _ in }
        XCTAssertEqual(summary.failed, 0)
        XCTAssertEqual(summary.succeeded, 2)
        XCTAssertFalse(summary.isolated)
        var ids = Set<UInt32>()
        for path in summary.outputs {
            let url = URL(fileURLWithPath: path)
            let info = try PackageIdentification.inspect(url)
            XCTAssertEqual(info.format, target)
            XCTAssertEqual(info.device, "宝宝巴士 G3")
            let book = try ReadingPackageConversion.read(url, as: .bnf)
            let id = try XCTUnwrap(book.bookID)
            XCTAssertTrue(ids.insert(id).inserted)
            XCTAssertTrue(path.hasSuffix("_114_\(id).bnf"))
            XCTAssertTrue((1000...9999).contains(id))
            XCTAssertTrue(FileManager.default.fileExists(atPath: path + ".conversion.json"))
            XCTAssertEqual(book.audio, [tone])
        }
    }

    func testExplicitG3TemplateOnV11PathAndWrongTargetHint() throws {
        let dir = try folder(), template = dir.appendingPathComponent("template.bnf")
        try make([71211, 71213]).write(to: template)
        let url = dir.appendingPathComponent("input.penpkg")
        let source = ReadingPackage(title: "书", points: [.init(oid: 71353, tracks: [0])], audio: [tone])
        try ReadingPackageConversion.encode(source).write(to: url)
        var settings = ReadingPackageConversion.Options()
        settings.template = template
        settings.bookID = 724
        let output = dir.appendingPathComponent("book_114_724.bnf")
        let report = try ReadingPackageConversion.convert(url, to: output, as: .bnf, options: settings)
        XCTAssertEqual(report.targetFormat, target)
        let data = try Data(contentsOf: output)
        XCTAssertEqual(data, try make([71353], id: 724))
        XCTAssertEqual(try ReadingPackageConversion.read(output, as: target).bookID, 724)
        for format: ReadingPackage.Format in [.gmv, .bnf10] {
            let wrong = dir.appendingPathComponent("wrong.\(format.fileExtension)")
            XCTAssertThrowsError(try ReadingPackageConversion.convert(url, to: wrong, as: format, options: settings)) {
                XCTAssertTrue($0.localizedDescription.contains(BabyBusG3.title))
            }
            XCTAssertFalse(FileManager.default.fileExists(atPath: wrong.path))
        }
    }

    func testInvalidTemplateOrBookIDCannotPassThroughG3Profile() throws {
        let original = try make([71211, 71213])
        let points = [BNLWritePoint(code: 71214, mediaIDs: [0])]
        for offset in [0xd6, 0xda, 0xe6, 0x1100, 0x6000 + 42] {
            var changed = original
            changed[offset] ^= 1
            XCTAssertThrowsError(try BNFWriter.write(template: changed, points: points, audio: [tone]), "offset \(offset)")
            XCTAssertThrowsError(try PackageConflicts.Package(name: "bad", data: changed))
        }
        XCTAssertThrowsError(try make([1]))
        XCTAssertThrowsError(try make([71211], id: 0))
        XCTAssertThrowsError(try make([71211], id: .max))
        XCTAssertThrowsError(try make([71211, 71211]))
    }
}
