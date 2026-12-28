import Foundation

/// Stops live words from flickering. The speech model re-reads the same sound several times and changes its mind
/// about punctuation and the newest word. A change only shows once two readings in a row agree on it.
struct Steady {
    private(set) var shown: [String] = []
    private var last: [String] = []

    mutating func take(_ heard: Heard) -> String {
        var new = Phrase.words(heard.text).map(String.init)
        // The stretch is over and read as a whole, which is as sure as it gets.
        if heard.current.isEmpty, heard.quiet >= 0.8, !new.isEmpty { shown = new; last = new; return heard.text }
        // The newest word is often half-heard, so it waits for the next reading unless the speaker paused.
        if heard.quiet < 0.2, !heard.current.isEmpty, !new.isEmpty { new.removeLast() }
        if heard.quiet < 0.5, !heard.current.isEmpty, let end = new.last, let mark = end.last, ".,!?".contains(mark) { new[new.count - 1] = String(end.dropLast()) }
        defer { last = new }
        var same = 0
        while same < min(shown.count, new.count), Phrase.bare(shown[same]) == Phrase.bare(new[same]) { same += 1 }
        if same == shown.count {
            // Only new words, plus punctuation that has now settled on the word before them.
            if same > 0, new.count > same, last.count >= same, last[same - 1] == new[same - 1] { shown[same - 1] = new[same - 1] }
            shown += new[same...]
        } else if new.count >= same, last.count > same, new.count > same, Phrase.bare(last[same]) == Phrase.bare(new[same]) {
            shown = Array(shown[..<same]) + new[same...]
        }
        return shown.joined(separator: " ")
    }
}
