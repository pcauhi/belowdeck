import Foundation
import Testing
@testable import BelowdeckCore

@Suite struct CustomBrandTests {
    /// A throwaway logo folder holding empty files with the given names.
    static func folder(_ files: [String]) throws -> URL {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("brands-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        for f in files { try Data().write(to: dir.appendingPathComponent(f)) }
        return dir
    }

    @Test func aFileMarksNamesContainingItsWord() throws {
        let custom = Brands.custom(in: try Self.folder(["Acme.svg"]))
        #expect(Brands.match(Brands.words("acme-mail:1.0"), custom: custom)?.id == "acme")
        #expect(Brands.match(Brands.words("acmeville"), custom: custom) == nil)
    }

    @Test func aLightAndDarkPairMakesOneAdaptiveMark() throws {
        let custom = Brands.custom(in: try Self.folder(["acme-light.svg", "acme-dark.svg"]))
        #expect(custom.keys.sorted() == ["acme"])
        #expect(custom["acme"]?.style == .color(adaptive: true))
    }

    @Test func yourOwnMarkWinsOverABuiltInOne() throws {
        let dir = try Self.folder(["redis.png"])
        let found = Brands.match(Brands.words("redis"), custom: Brands.custom(in: dir))
        #expect(found?.folder?.standardizedFileURL == dir.standardizedFileURL)
    }

    @Test func aPairWinsOverASingleFileOfTheSameName() throws {
        for _ in 0..<20 {
            let custom = Brands.custom(in: try Self.folder(["acme.svg", "acme-light.svg", "acme-dark.svg"]))
            #expect(custom["acme"]?.style == .color(adaptive: true))
        }
    }

    @Test func otherFilesAndAMissingFolderAreIgnored() throws {
        let dir = try Self.folder(["notes.txt", ".DS_Store", "half-dark.svg", "two words.svg"])
        #expect(Brands.custom(in: dir).isEmpty)
        #expect(Brands.custom(in: dir.appendingPathComponent("nope")).isEmpty)
    }
}
