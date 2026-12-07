import Foundation
import HopCore

// SPEC: docs/spec.md — "Settings window", the search field.
// Test in SettingsSearchIndexTests.
/// One entry of the settings search: the page a match leads to, the title the
/// page carries, and the words that page answers to.
struct SettingsSearchEntry: Equatable {
    /// The page's own id, the same string the sidebar and `--settings-section`
    /// use.
    let section: String
    let title: String
    /// The words a query is matched against: the title, the page's subtitle
    /// and whatever else the page says about itself.
    let keywords: String

    init(section: String, title: String, keywords: String) {
        self.section = section
        self.title = title
        self.keywords = keywords
    }
}

/// The settings window's own search: the pages of the window, and the words
/// that lead to each of them. The window has thirty pages and no way to jump
/// to one, so a question like "where is the shortcut" means scrolling the
/// sidebar until the right entry happens to be on screen.
///
/// Matching itself lives in `SearchMatcher` (HopCore) — the same engine the
/// command palette and the clipboard picker use, so "shortcut panel" finds
/// the same page wherever it is typed.
enum SettingsSearchIndex {
    /// Whether a page answers to the query.
    static func matches(_ entry: SettingsSearchEntry, query: String) -> Bool {
        SearchMatcher.matches(
            .init(title: entry.title, text: entry.keywords), query: query)
    }

    /// How well a page answers the query, or nil when it does not answer at
    /// all — the same score the command palette ranks by.
    static func score(_ entry: SettingsSearchEntry, query: String) -> Int? {
        SearchMatcher.score(
            .init(title: entry.title, text: entry.keywords), query: query)
    }

    /// The pages that answer to the query, best answer first. Ties keep the
    /// order they were given — the caller's order is the sidebar's own, so
    /// equally good matches still read top to bottom the way the window does.
    static func rank(_ entries: [SettingsSearchEntry], query: String) -> [SettingsSearchEntry] {
        SearchMatcher.rank(entries, query: query,
                           title: { $0.title }, text: { $0.keywords })
    }

    /// The pages that answer to the query, best first.
    static func filter(_ entries: [SettingsSearchEntry], query: String) -> [SettingsSearchEntry] {
        rank(entries, query: query)
    }
}
