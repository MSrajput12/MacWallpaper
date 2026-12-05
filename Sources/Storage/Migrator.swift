import Foundation

/// Upgrades persisted data in place. Never deletes user data.
/// Decoding is already tolerant (missing keys get defaults); the migrator handles the
/// semantic changes between schema versions.
enum Migrator {
    /// Result tells callers which background back-fills are still needed.
    struct Outcome {
        var libraryChanged = false
        var needsHashBackfill = false
        var needsPaletteBackfill = false
    }

    static func migrate(library: inout LibraryData, state: inout StateData) -> Outcome {
        var outcome = Outcome()
        if library.schemaVersion < 2 {
            // v1 → v2: items had no hashes / palettes. Mark for lazy back-fill (done by BackfillService).
            outcome.needsHashBackfill = true
            outcome.needsPaletteBackfill = true
            // Items imported by v1 never had usage stats; normalise.
            for i in library.items.indices where library.items[i].useCount < 0 { library.items[i].useCount = 0 }
            library.schemaVersion = 2
            outcome.libraryChanged = true
        }
        if state.schemaVersion < 2 { state.schemaVersion = 2 }
        if library.items.contains(where: { $0.contentHash == nil }) { outcome.needsHashBackfill = true }
        if library.items.contains(where: { $0.kind == .image && $0.palette == nil }) { outcome.needsPaletteBackfill = true }
        return outcome
    }

    /// Data written by a *newer* app than this one must not be overwritten silently.
    static func isFromFuture(_ version: Int) -> Bool { version > Schema.current }
}
