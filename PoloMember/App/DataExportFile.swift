import Foundation
import PoloDomain

/// Where the member's data export is written before it's shared. The file is personal data: it lives in its own temp
/// folder with complete file protection and is removed when the privacy screen closes and on sign-out.
struct DataExportFile {
    let directory: URL

    static let standard = DataExportFile(
        directory: FileManager.default.temporaryDirectory.appending(path: "DataExport", directoryHint: .isDirectory)
    )

    /// Replaces any earlier export; the name carries the club day, e.g. `PoloClub-data-2026-10-05.json`.
    func write(_ data: Data, exportedAt date: Date) throws -> URL {
        removeAll()
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        var day = Date.ISO8601FormatStyle().year().month().day()
        day.timeZone = Calendar.club.timeZone
        let url = directory.appending(path: "PoloClub-data-\(date.formatted(day)).json")
        try data.write(to: url, options: [.atomic, .completeFileProtection])
        return url
    }

    func removeAll() {
        try? FileManager.default.removeItem(at: directory)
    }
}
