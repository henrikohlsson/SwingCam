import CoreTransferable
import Foundation
import SwingCore
import UniformTypeIdentifiers

/// Session CSV for the share sheet. The file is written only when the user shares.
struct CSVExport: Transferable {
    let fileName: String
    let csv: String

    init(session: SessionRecord, speedUnit: SpeedUnit, distanceUnit: DistanceUnit) {
        fileName = Self.fileName(for: session)
        csv = ShotCSV.make(session.includedShots, speedUnit: speedUnit, distanceUnit: distanceUnit)
    }

    static func fileName(for session: SessionRecord) -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd-HHmm"
        return "SwingCam-\(formatter.string(from: session.startedAt)).csv"
    }

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(exportedContentType: .commaSeparatedText) { export in
            let url = FileManager.default.temporaryDirectory.appendingPathComponent(export.fileName)
            try export.csv.write(to: url, atomically: true, encoding: .utf8)
            return SentTransferredFile(url)
        }
    }
}
