import Foundation

/// Websites and apps people name without saying ".com", and how to search in them.
enum Sites {
    private static let search: [String: String] = [
        "google": "https://www.google.com/search?q=", "youtube": "https://www.youtube.com/results?search_query=", "amazon": "https://www.amazon.com/s?k=", "wikipedia": "https://en.wikipedia.org/w/index.php?search=",
        "reddit": "https://www.reddit.com/search/?q=", "github": "https://github.com/search?q=", "google images": "https://www.google.com/search?udm=2&q=", "google maps": "https://www.google.com/maps/search/", "maps": "maps://?q=",
        "spotify": "spotify:search:", "apple music": "music://music.apple.com/search?term=", "app store": "macappstore://search.itunes.apple.com/WebObjects/MZSearch.woa/wa/search?q=", "netflix": "https://www.netflix.com/search?q=", "ebay": "https://www.ebay.com/sch/i.html?_nkw=",
        "etsy": "https://www.etsy.com/search?q=", "pinterest": "https://www.pinterest.com/search/pins/?q=", "tiktok": "https://www.tiktok.com/search?q=", "twitter": "https://x.com/search?q=", "duckduckgo": "https://duckduckgo.com/?q=", "bing": "https://www.bing.com/search?q=",
        "gmail": "https://mail.google.com/mail/u/0/#search/", "google drive": "https://drive.google.com/drive/search?q=", "imdb": "https://www.imdb.com/find/?q=", "stack overflow": "https://stackoverflow.com/search?q=", "target": "https://www.target.com/s?searchTerm=", "walmart": "https://www.walmart.com/search?q=",
    ]
    private static let home: [String: String] = [
        "youtube": "youtube.com", "gmail": "mail.google.com", "google": "google.com", "amazon": "amazon.com", "wikipedia": "wikipedia.org", "reddit": "reddit.com", "github": "github.com", "netflix": "netflix.com", "google docs": "docs.google.com", "google drive": "drive.google.com",
        "google slides": "slides.google.com", "google sheets": "sheets.google.com", "google maps": "maps.google.com", "google calendar": "calendar.google.com", "google classroom": "classroom.google.com", "instagram": "instagram.com", "tiktok": "tiktok.com", "twitter": "x.com", "facebook": "facebook.com", "pinterest": "pinterest.com",
        "ebay": "ebay.com", "etsy": "etsy.com", "chatgpt": "chatgpt.com", "chat gpt": "chatgpt.com", "claude": "claude.ai", "hulu": "hulu.com", "twitch": "twitch.tv", "imdb": "imdb.com", "duckduckgo": "duckduckgo.com", "khan academy": "khanacademy.org", "vimeo": "vimeo.com", "spotify": "open.spotify.com", "scratch": "scratch.mit.edu", "disney plus": "disneyplus.com",
    ]
    private static let heard = ["you tube": "youtube", "git hub": "github", "the app store": "app store", "tik tok": "tiktok", "x": "twitter", "duck duck go": "duckduckgo", "google image": "google images", "images": "google images", "google image search": "google images", "google photos": "google images", "g mail": "gmail", "drive": "google drive", "music": "apple music", "stackoverflow": "stack overflow", "the web": "google", "the internet": "google", "web": "google", "internet": "google", "safari": "google", "chrome": "google"]
    /// Every name that can come after "search" or "on".
    static let names = "(?:" + (Array(search.keys) + heard.keys.filter { $0 != "x" && $0 != "images" && $0 != "music" && $0 != "drive" }).sorted { $0.count > $1.count }.map { NSRegularExpression.escapedPattern(for: $0) }.joined(separator: "|") + ")"

    /// The usual name for what was said, if it can be searched.
    static func searchable(_ said: String) -> String? { let s = said.lowercased().trimmingCharacters(in: .whitespaces), name = heard[s] ?? s; return search[name] == nil ? nil : name }
    static func address(_ said: String) -> String? { let s = said.lowercased().trimmingCharacters(in: .whitespaces); return home[heard[s] ?? s] }
    /// "youtube" for youtube.com.
    static func name(of address: String) -> String? { home.first { $0.value == address || address == "www." + $0.value }.flatMap { searchable($0.key) } }

    static func url(_ name: String, _ words: String) -> URL? {
        var fine = CharacterSet.alphanumerics
        fine.insert(charactersIn: "-_.~")
        guard let start = search[name], let safe = words.addingPercentEncoding(withAllowedCharacters: fine) else { return nil }
        return URL(string: start + safe)
    }
    /// The name, the way it's written.
    static func title(_ name: String) -> String { ["youtube": "YouTube", "github": "GitHub", "tiktok": "TikTok", "ebay": "eBay", "imdb": "IMDb", "twitter": "X", "duckduckgo": "DuckDuckGo", "stack overflow": "Stack Overflow"][name] ?? name.capitalized }
}
