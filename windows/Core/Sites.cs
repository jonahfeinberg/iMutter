using System.Text.RegularExpressions;
namespace iMutter;

/// Websites and apps people name without saying ".com", and how to search in them.
public static class Sites {
    private static readonly Dictionary<string, string> search = new() {
        ["google"] = "https://www.google.com/search?q=", ["youtube"] = "https://www.youtube.com/results?search_query=", ["amazon"] = "https://www.amazon.com/s?k=", ["wikipedia"] = "https://en.wikipedia.org/w/index.php?search=",
        ["reddit"] = "https://www.reddit.com/search/?q=", ["github"] = "https://github.com/search?q=", ["google images"] = "https://www.google.com/search?udm=2&q=", ["google maps"] = "https://www.google.com/maps/search/", ["maps"] = "https://www.google.com/maps/search/",
        ["spotify"] = "spotify:search:", ["apple music"] = "https://music.apple.com/search?term=", ["app store"] = "ms-windows-store://search/?query=", ["netflix"] = "https://www.netflix.com/search?q=", ["ebay"] = "https://www.ebay.com/sch/i.html?_nkw=",
        ["etsy"] = "https://www.etsy.com/search?q=", ["pinterest"] = "https://www.pinterest.com/search/pins/?q=", ["tiktok"] = "https://www.tiktok.com/search?q=", ["twitter"] = "https://x.com/search?q=", ["duckduckgo"] = "https://duckduckgo.com/?q=", ["bing"] = "https://www.bing.com/search?q=",
        ["gmail"] = "https://mail.google.com/mail/u/0/#search/", ["google drive"] = "https://drive.google.com/drive/search?q=", ["imdb"] = "https://www.imdb.com/find/?q=", ["stack overflow"] = "https://stackoverflow.com/search?q=", ["target"] = "https://www.target.com/s?searchTerm=", ["walmart"] = "https://www.walmart.com/search?q=",
    };
    private static readonly Dictionary<string, string> home = new() {
        ["youtube"] = "youtube.com", ["gmail"] = "mail.google.com", ["google"] = "google.com", ["amazon"] = "amazon.com", ["wikipedia"] = "wikipedia.org", ["reddit"] = "reddit.com", ["github"] = "github.com", ["netflix"] = "netflix.com", ["google docs"] = "docs.google.com", ["google drive"] = "drive.google.com",
        ["google slides"] = "slides.google.com", ["google sheets"] = "sheets.google.com", ["google maps"] = "maps.google.com", ["google calendar"] = "calendar.google.com", ["google classroom"] = "classroom.google.com", ["instagram"] = "instagram.com", ["tiktok"] = "tiktok.com", ["twitter"] = "x.com", ["facebook"] = "facebook.com", ["pinterest"] = "pinterest.com",
        ["ebay"] = "ebay.com", ["etsy"] = "etsy.com", ["chatgpt"] = "chatgpt.com", ["chat gpt"] = "chatgpt.com", ["claude"] = "claude.ai", ["hulu"] = "hulu.com", ["twitch"] = "twitch.tv", ["imdb"] = "imdb.com", ["duckduckgo"] = "duckduckgo.com", ["khan academy"] = "khanacademy.org", ["vimeo"] = "vimeo.com", ["spotify"] = "open.spotify.com", ["scratch"] = "scratch.mit.edu", ["disney plus"] = "disneyplus.com",
    };
    private static readonly Dictionary<string, string> heard = new() {
        ["you tube"] = "youtube", ["git hub"] = "github", ["the app store"] = "app store", ["microsoft store"] = "app store", ["the microsoft store"] = "app store", ["windows store"] = "app store", ["tik tok"] = "tiktok", ["x"] = "twitter", ["duck duck go"] = "duckduckgo", ["google image"] = "google images", ["images"] = "google images", ["google image search"] = "google images", ["google photos"] = "google images", ["g mail"] = "gmail", ["drive"] = "google drive", ["music"] = "apple music", ["stackoverflow"] = "stack overflow", ["the web"] = "google", ["the internet"] = "google", ["web"] = "google", ["internet"] = "google", ["safari"] = "google", ["chrome"] = "google", ["edge"] = "google"
    };
    /// Every name that can come after "search" or "on".
    public static readonly string Names = "(?:" + search.Keys.Concat(heard.Keys.Where(k => k is not ("x" or "images" or "music" or "drive" or "edge"))).OrderByDescending(k => k.Length).Select(Regex.Escape).Joined("|").Replace(@"\ ", " ") + ")";

    private static string Known(string said) { var s = said.Low().Trim(); return heard.GetValueOrDefault(s, s); }
    /// The usual name for what was said, if it can be searched.
    public static string? Searchable(string said) { var n = Known(said); return search.ContainsKey(n) ? n : null; }
    public static string? Address(string said) => home.GetValueOrDefault(Known(said));
    /// "youtube" for youtube.com.
    public static string? Name(string address) => home.FirstOrDefault(h => h.Value == address || address == "www." + h.Value).Key is string k ? Searchable(k) : null;
    public static string? Url(string name, string words) => search.TryGetValue(name, out var start) ? start + Uri.EscapeDataString(words) : null;
    /// The name, the way it's written.
    public static string Title(string name) => name switch { "youtube" => "YouTube", "github" => "GitHub", "tiktok" => "TikTok", "ebay" => "eBay", "imdb" => "IMDb", "twitter" => "X", "duckduckgo" => "DuckDuckGo", "app store" => "Microsoft Store", _ => name.Titled() };
}
