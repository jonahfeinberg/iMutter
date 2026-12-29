using WeCantSpell.Hunspell;
namespace iMutter;

/// What macOS knows about words, for PCs: whether something is a word, a name, and what word it comes from.
public static class Lexicon {
    public static Stream Data(string name) => typeof(Lexicon).Assembly.GetManifestResourceStream(name)!;
    private static readonly Lazy<WordList> words = new(() => { using var d = Data("en.dic"); using var a = Data("en.aff"); return WordList.CreateFromStreams(d, a); });
    /// Reading the dictionary takes a moment, so it happens before anyone needs it.
    public static void WarmUp() => Task.Run(() => words.Value);

    /// Everyday words that are newer than the dictionary, or too casual for it.
    private static readonly HashSet<string> casual = [
        "gonna", "wanna", "gotta", "kinda", "sorta", "lemme", "gimme", "dunno", "outta", "lotta", "tryna", "y'all", "yall", "yeah", "yep", "yup", "nope", "nah", "hmm", "uh", "um", "ugh", "ok", "okay", "lol", "omg", "btw", "idk", "imo", "tbh", "lmao", "bc", "brb",
        "app", "apps", "wifi", "emoji", "emojis", "selfie", "selfies", "vlog", "vlogs", "podcast", "podcasts", "hashtag", "hashtags", "meme", "memes", "blog", "blogs", "blogger", "email", "emails", "online", "offline", "website", "websites", "webpage", "login", "logout", "signup", "homepage", "username", "usernames", "screenshot", "screenshots", "smartphone", "smartphones", "laptop", "laptops",
        "livestream", "livestreams", "touchscreen", "crowdfunding", "cringe", "sus", "vibe", "vibes", "vibing", "bro", "bruh", "dude", "dudes", "legit", "chill", "yay", "wow", "whoa", "haha", "hahaha", "aww", "oops", "yikes", "geez", "mom", "moms", "grandma", "grandpa", "mommy", "daddy", "doggo", "kiddo", "burrito", "burritos", "ramen", "sriracha", "hoodie", "hoodies", "backend", "frontend", "dropdown", "popup", "popups", "plugin", "plugins", "autocomplete", "autocorrect", "todo", "todos", "hackathon", "ebook", "ebooks", "chatbot", "chatbots", "cryptocurrency", "crypto", "esports", "gamepad", "playlist", "playlists", "voicemail", "carpool", "preorder", "checkmark", "checkmarks", "fullscreen",
        "adulting", "api", "apis", "args", "async", "auth", "bestie", "besties", "bff", "bibimbap", "bingeing", "binging", "bluetooth", "boba", "booleans", "botox", "checkboxes", "codebase", "codebases", "config", "configs", "const", "cosplayer", "covid", "cpu", "crocs", "css", "debug", "deploy", "dns", "dodgeball", "embeddings", "enum", "enums", "ethernet", "extracurriculars", "falafel", "fanfic", "favicon", "frisbee", "func", "gpa", "gpu", "grandkid", "grandkids", "guac", "gyoza", "hangry", "homeschooled", "hotspot", "hotspots", "housesit", "html", "https", "influencer", "influencers", "init", "javascript", "json", "kimchi", "kombucha", "localhost", "longboard", "mansplain", "masala", "matcha", "middleware", "mixups", "mockup", "mockups", "namespace", "namespaces", "offscreen", "onboarding", "paneer", "params", "param", "photobomb", "pho", "pickleball", "pilates", "pixelated", "playdate", "playdates", "quidditch", "readme", "regexes", "repo", "repos", "roadmap", "roadmaps", "rollerblade", "rollout", "sashimi", "screenshotted", "scrunchie", "shawarma", "spinoff", "sql", "standup", "staycation", "struct", "structs", "subtweet", "tahini", "telemedicine", "textbox", "tikka", "tokenizer", "tooltip", "tooltips", "touchpad", "touchpoint", "trackpad", "trackpads", "unfollow", "unfollowed", "unmute", "uptime", "url", "urls", "usb", "vax", "vaxxed", "wireframe", "wireframes", "www", "hoverboard", "joggers", "lightbox", "telehealth", "js", "admins", "regex", "webhook", "webhooks", "dataset", "datasets", "timestamp", "timestamps", "chatbot", "changelog", "refactor", "refactored", "refactoring", "debugger", "runtime", "pc", "pcs", "ai", "tv", "nvidia", "homeschool", "freelancer", "startup", "startups", "timestamp", "timestamps", "unboxing", "upvote", "downvote", "whiteboard",
    ];
    /// Names and brands the dictionary doesn't have.
    private static readonly Lazy<HashSet<string>> known = new(() => { using var r = new StreamReader(Data("names.txt")); return [.. r.ReadToEnd().Split('\n', StringSplitOptions.RemoveEmptyEntries)]; });
    public static bool IsWord(string word) {
        var w = word.Replace('’', '\'');
        if (casual.Contains(w)) return true;
        // Each part of "call in" or "well-known" on its own, like the Mac does.
        foreach (var part in w.SplitBy(c => !char.IsLetter(c) && c != '\'')) {
            var p = part.Trim('\'');
            if (p.Length > 1 && !casual.Contains(p) && !casual.Contains(p.LowFirst()) && !words.Value.Check(p) && !(char.IsUpper(p[0]) && known.Value.Contains(p.Low()))) return false;
        }
        return true;
    }

    /// Names that are also words. The ones that are mostly words, like "will" and "mark", aren't here.
    private static readonly HashSet<string> names = [
        "heather", "lily", "ruby", "amber", "jade", "ivy", "olive", "violet", "daisy", "crystal", "jack", "josh", "nick", "dean", "miles", "dawn", "dale", "glen", "clay", "cliff", "reed", "wade", "ray", "rod", "gene", "guy", "earl", "duke", "norm", "stew", "ginger", "holly", "hazel", "iris", "jasmine", "laurel", "pearl", "penny", "robin", "sandy", "sherry", "terry", "tiffany", "ginny", "molly", "polly", "sally", "kitty", "betty", "jenny", "jimmy", "billy", "bobby", "johnny", "tommy", "tony", "teddy", "freddy", "harry", "barry", "larry", "jerry", "gerry", "kelly", "kerry", "carol", "carrel", "melody", "harmony", "destiny", "trinity", "savannah", "sienna", "georgia", "charlotte", "madeleine", "ben", "sam", "max", "alec", "basil", "blake", "brad", "brock", "bruce", "carter", "cooper", "hunter", "mason", "parker", "tanner", "taylor", "tyler", "walker", "spencer", "porter", "piper", "harper", "hugh", "ira", "jay", "jess", "jim", "joe", "ken", "kim", "kit", "lance", "lee", "leo", "lane", "abbey", "abigail", "alma", "angelica", "april", "june", "august", "ava", "brandy", "candy", "chad", "christian", "colin", "cody", "dexter", "dolly", "drake", "eve", "fern", "flora", "flynn", "graham", "grant", "gus", "jean", "jock", "jordan", "judy", "julienne", "kirk", "louis", "maria", "marina", "marshal", "martin", "maxim", "merry", "mike", "myrtle", "nancy", "nelson", "noel", "opal", "otto", "peter", "phil", "rusty", "sage", "seth", "sierra", "skye", "stella", "tad", "ted", "tim", "timothy", "toby", "tod", "tom", "trey", "troy", "vance", "vera", "victoria", "wally", "warren", "willow", "maya", "maia", "ana", "anna", "emma", "ella", "zoe", "luna",
        "china", "turkey", "japan", "jersey", "guinea", "cologne", "panama", "java", "denver", "boston", "dallas", "austin", "houston", "phoenix", "mobile", "reading", "bath", "chile", "jordan", "oman", "mali", "cuba", "peru", "niger",
    ];
    public static bool IsNameToo(string word) => names.Contains(word.Low());

    private static readonly Dictionary<string, string> irregular = Irregular();
    private static Dictionary<string, string> Irregular() {
        const string all = "be am is are was were been being|have has had having|do does did done|go goes went gone|run ran|come came|see saw seen|eat ate eaten|take took taken|give gave given|get got gotten|make made|know knew known|think thought|say said|tell told|find found|leave left|feel felt|keep kept|hold held|write wrote written|sit sat|stand stood|hear heard|meet met|pay paid|send sent|spend spent|build built|fall fell fallen|buy bought|bring brought|catch caught|teach taught|fight fought|seek sought|speak spoke spoken|break broke broken|choose chose chosen|drive drove driven|ride rode ridden|rise rose risen|win won|sing sang sung|ring rang rung|swim swam swum|begin began begun|drink drank drunk|sink sank sunk|lose lost|sleep slept|sweep swept|weep wept|mean meant|lead led|read|feed fed|bleed bled|breed bred|speed sped|fly flew flown|grow grew grown|throw threw thrown|blow blew blown|draw drew drawn|show shown|wear wore worn|tear tore torn|bear bore born|swear swore sworn|forget forgot forgotten|hide hid hidden|bite bit bitten|light lit|shoot shot|sell sold|slide slid|stick stuck|strike struck|swing swung|hang hung|dig dug|spin spun|shine shone|freeze froze frozen|steal stole stolen|wake woke woken|lie lay lain|lay laid|bend bent|lend lent|deal dealt|dream dreamt|shake shook shaken|man men|woman women|child children|foot feet|tooth teeth|mouse mice|goose geese|person people|good better best|bad worse worst|this these|that those|can could|will would|shall should|may might";
        var o = new Dictionary<string, string>();
        foreach (var family in all.Split('|')) { var f = family.Split(' '); foreach (var w in f) o.TryAdd(w, f[0]); }
        return o;
    }
    /// "Ran" and "running" both come from "run".
    public static string Root(string word) {
        var w = word.Low();
        if (irregular.TryGetValue(w, out var known)) return known;
        foreach (var (end, put) in new[] { ("ies", "y"), ("ied", "y"), ("ing", ""), ("ing", "e"), ("ed", ""), ("ed", "e"), ("es", ""), ("s", "") }) {
            if (w.Length <= end.Length + 1 || !w.EndsWith(end, StringComparison.Ordinal) || w.EndsWith("ss", StringComparison.Ordinal)) continue;
            var stem = w[..^end.Length] + put;
            if (put == "" && stem.Length > 3 && stem[^1] == stem[^2] && end is "ing" or "ed" && stem[^1] is not ('l' or 's') && IsWord(stem[..^1])) return stem[..^1];
            if (stem.Length > 1 && IsWord(stem)) return irregular.GetValueOrDefault(stem, stem);
        }
        return w;
    }
}
