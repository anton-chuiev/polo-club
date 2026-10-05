import Foundation
import Testing
@testable import PoloMember

@MainActor
struct DataExportFileTests {
    let file = DataExportFile(
        directory: FileManager.default.temporaryDirectory.appending(path: "DataExportTests-\(UUID().uuidString)", directoryHint: .isDirectory)
    )
    /// 4 Oct 2026, 23:30 UTC — already 5 Oct at the club (UTC+2).
    let lateEvening = ISO8601DateFormatter().date(from: "2026-10-04T23:30:00Z")!

    @Test("The export is written as-is, named after the club day")
    func writesNamedFile() throws {
        defer { file.removeAll() }
        let data = Data(#"{"member":{}}"#.utf8)

        let url = try file.write(data, exportedAt: lateEvening)

        #expect(url.lastPathComponent == "PoloClub-data-2026-10-05.json")
        #expect(try Data(contentsOf: url) == data)
    }

    @Test("A new export replaces the previous one")
    func replacesEarlierExport() throws {
        defer { file.removeAll() }
        let first = try file.write(Data("1".utf8), exportedAt: lateEvening.addingTimeInterval(-86_400))

        let second = try file.write(Data("2".utf8), exportedAt: lateEvening)

        #expect(!FileManager.default.fileExists(atPath: first.path()))
        #expect(try FileManager.default.contentsOfDirectory(atPath: file.directory.path()) == [second.lastPathComponent])
    }

    @Test("Removing leaves no copy behind")
    func removesEverything() throws {
        _ = try file.write(Data("{}".utf8), exportedAt: lateEvening)

        file.removeAll()

        #expect(!FileManager.default.fileExists(atPath: file.directory.path()))
    }
}
