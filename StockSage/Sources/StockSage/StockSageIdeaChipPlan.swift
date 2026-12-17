import Foundation

enum IdeaChipPlan {
    /// One conditional chip's identity — render-site and a11y-label call sites
    /// switch on this so wording stays local to each (the STRINGS differ:
    /// visible chips are short labels, the a11y label is a full sentence), but
    /// the SET and ORDER of what's visible always comes from `visibleChips`.
    enum Chip: Sendable, Equatable {
        case stale
        case earnings
        case floor
        case heldOrTraded
        case delta
        case extreme
        case confluence
    }

    /// Cap on conditional chips actually shown. Action badge + EV chip are
    /// separate, always-shown fixtures — never counted against this.
    static let cap = 5

    /// Every conditional chip that WANTS to render, priority-ordered (see the
    /// type doc). Presence flags mirror the booleans already computed at the
    /// ideaCard call site — this function makes no engine calls of its own.
    static func visibleChips(stale: Bool, earnings: Bool, floor: Bool, heldOrTraded: Bool,
                              delta: Bool, extreme: Bool, confluence: Bool) -> [Chip] {
        var candidates: [Chip] = []
        if stale        { candidates.append(.stale) }
        if earnings     { candidates.append(.earnings) }
        if floor        { candidates.append(.floor) }
        if heldOrTraded { candidates.append(.heldOrTraded) }
        if delta        { candidates.append(.delta) }
        if extreme      { candidates.append(.extreme) }
        if confluence   { candidates.append(.confluence) }
        // Candidates are already in priority order (append order above matches
        // the doc's numbered list) — the cap simply truncates the tail, which
        // drops the LOWEST-priority chips first.
        return Array(candidates.prefix(cap))
    }
}
