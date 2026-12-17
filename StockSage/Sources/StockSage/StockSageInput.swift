import Foundation


enum StockSageInput {
    nonisolated static func journalTargetIsValid(_ text: String, entry: Double, isLong: Bool) -> Bool {
        if text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return true }
        guard let target = positiveAmount(text) else { return false }
        return isLong ? target > entry : target < entry
    }

    private nonisolated static func matches(_ str: String, _ pat: String) -> Bool {
        str.range(of: pat, options: .regularExpression) != nil
    }

    /// Plain-decimal shape gate: optional sign, digits, at most one ".", optional decimal digits.
    /// `Double`/`Int` also parse C-style hex ("0x64"→100), binary/octal exponent forms ("0x1p4"→16),
    /// and other non-decimal notations Foundation accepts — this affirmatively requires the
    /// ordinary decimal shape BEFORE handing the string to Double()/Int(), so a hex string is
    /// rejected (nil) rather than silently returning a fabricated number.
    private nonisolated static func isPlainDecimal(_ s: String) -> Bool {
        matches(s, #"^[+-]?\d*\.?\d+$"#)
    }

    private nonisolated static func clean(_ s: String) -> String? {
        let t = s.trimmingCharacters(in: .whitespacesAndNewlines)
        guard t.contains(",") else {
            return isPlainDecimal(t) ? t : nil
        }
        let parts = t.split(separator: ".", omittingEmptySubsequences: false).map(String.init)
        guard parts.count <= 2 else { return nil }               // >1 period → malformed
        let intPart = parts[0]
        let fracPart = parts.count == 2 ? parts[1] : nil
        if let f = fracPart, f.contains(",") { return nil }      // comma in the decimals (EU-full) → reject
        if matches(intPart, #"^\d{1,3}(,\d{3})+$"#) {            // valid thousands grouping
            let stripped = intPart.replacingOccurrences(of: ",", with: "")
            let result = fracPart != nil ? stripped + "." + fracPart! : stripped
            return isPlainDecimal(result) ? result : nil
        }
        if fracPart == nil, matches(intPart, #"^\d+,\d{1,2}$"#) { // Saudi decimal-comma (no period, 1–2 digits)
            let result = intPart.replacingOccurrences(of: ",", with: ".")
            return isPlainDecimal(result) ? result : nil
        }
        return nil                                               // ambiguous comma usage → reject
    }

    /// A finite amount > 0 (money / budget / price). nil otherwise.
    nonisolated static func positiveAmount(_ s: String) -> Double? {
        guard let c = clean(s), let v = Double(c), v.isFinite, v > 0 else { return nil }
        return v
    }

    /// A finite amount >= 0 (cost basis — 0 is legal for gifted/granted shares, but it must be
    /// TYPED, never defaulted-in by a failed parse). nil on blank/unparseable/negative/non-finite.
    nonisolated static func nonNegativeAmount(_ s: String) -> Double? {
        guard let c = clean(s), let v = Double(c), v.isFinite, v >= 0 else { return nil }
        return v
    }

    /// A percent in (0, max]. nil otherwise (default cap 100). For Kelly / risk %.
    nonisolated static func percent(_ s: String, max: Double = 100) -> Double? {
        guard let c = clean(s), let v = Double(c), v.isFinite, v > 0, v <= max else { return nil }
        return v
    }

    /// A whole count > 0 (GE budget gp, share count). Rejects decimals + non-numbers.
    nonisolated static func positiveInt(_ s: String) -> Int? {
        guard let c = clean(s), let v = Int(c), v > 0 else { return nil }
        return v
    }
}
