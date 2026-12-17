import Foundation


enum StockSageJournalCSV {
    enum ExportError: LocalizedError {
        case modeledPaperRecord
        var errorDescription: String? { "CSV cannot preserve modeled paper costs. Use a lossless JSON backup; do not import paper fills into the owner journal." }
    }
    nonisolated static let header =
        "symbol,side,entry,stop,target,shares,openedAt,exitPrice,closedAt,realizedR,note"

    nonisolated static func csv(_ trades: [TradeRecord]) throws -> String {
        guard trades.allSatisfy({ $0.modeledPaperCostPerShare == nil }) else { throw ExportError.modeledPaperRecord }
        let iso = ISO8601DateFormatter()
        var rows = [header]
        for t in trades {
            var f: [String] = []
            f.append(t.symbol)
            f.append(t.side.rawValue)
            f.append(String(t.entry))
            f.append(String(t.stop))
            f.append(t.target.map { String($0) } ?? "")
            f.append(String(t.shares))
            f.append(iso.string(from: t.openedAt))
            f.append(t.exitPrice.map { String($0) } ?? "")
            f.append(t.closedAt.map { iso.string(from: $0) } ?? "")
            f.append(t.realizedR.map { String($0) } ?? "")
            f.append(t.note ?? "")
            rows.append(f.map(escape).joined(separator: ","))
        }
        return rows.joined(separator: "\n")
    }

    nonisolated static func escape(_ field: String) -> String {
        // Scalar matching sees CR and LF even when Swift groups CRLF into one Character.
        guard field.unicodeScalars.contains(where: { $0 == "," || $0 == "\"" || $0 == "\n" || $0 == "\r" })
        else { return field }
        return "\"" + field.replacingOccurrences(of: "\"", with: "\"\"") + "\""
    }
}
