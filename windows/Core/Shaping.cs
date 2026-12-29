using System.Text.Json.Serialization;
namespace iMutter;

/// Changes to the finished text that need the language model: paragraphs, and a more formal way of putting things.
/// They're asked after the same instructions as cleaning, which the model already has in its head, so they're quick.
public static partial class Cleaner {
    private static string Numbered(IEnumerable<string> sentences) => "[Which sentences start a new paragraph?]\n" + sentences.Select((s, i) => $"{i + 1}. {s}").Joined("\n");
    private static readonly (string, string)[] paragraphShots = [
        (Numbered(["The trip was great.", "We saw two lakes and a bear.", "Everyone slept well.", "On another note, the car needs new tires.", "The front ones are almost flat.", "Can you call the shop?"]), "4"),
        (Numbered(["I made soup.", "It has carrots and beans in it.", "I added some salt.", "Then I let it cook for an hour.", "It tastes really good."]), "none"),
        (Numbered(["The meeting moved to three.", "Please bring the drawings.", "We still have to pick a color.", "I like the green.", "Sam likes the blue.", "Lunch is on me today.", "Tell me what you want by eleven."]), "3, 6"),
    ];

    public static List<string>? Splits(string text) {
        if (text.Contains('\n') || Phrase.Words(text).Count < 55) return null;
        var parts = Composer.Sentences(text);
        return parts.Count is >= 4 and <= 60 ? parts : null;
    }

    /// The sentences that start a new paragraph, counted from 0.
    public static async Task<List<int>> Starts(List<string> parts, CleanRules r) {
        string answer;
        try { answer = await Thinker.Shared.Ask([.. Prompt(r, paragraphShots), new("user", Numbered(parts))], 60); } catch { return []; }
        if (!Phrase.Matches(@"^[\d,\s]+\.?$", answer)) return [];
        var starts = answer.SplitBy(c => !char.IsDigit(c)).Select(s => int.TryParse(s, out var n) ? n : 0).Where(n => n > 1 && n <= parts.Count).Distinct().Order().ToList();
        // A new paragraph for nearly every sentence isn't one.
        if (starts.Count * 2 > parts.Count) return [];
        List<int> kept = []; int last = 0;
        foreach (var s in starts.Select(n => n - 1)) if (s - last > 1 || Phrase.Words(parts.GetRange(last, s - last).Joined(" ")).Count > 12) { kept.Add(s); last = s; }
        return kept;
    }

    /// Breaks a long dictation where the subject changes. The words stay exactly the same.
    public static async Task<string> Paragraphs(string text, CleanRules r) {
        if (Splits(text) is not { } parts) return text;
        var starts = await Starts(parts, r);
        return parts.Select((p, i) => (i == 0 ? "" : starts.Contains(i) ? "\n\n" : " ") + p).Joined();
    }

    private const string formalMark = "[Say this formally, with the same meaning]\n";
    private static readonly (string, string)[] formalShots = [
        (formalMark + "Hey Priya, can you send me that thing by Friday? I kinda need it for the meeting.", "Hi Priya, could you please send me that by Friday? I need it for the meeting."),
        (formalMark + "Yeah, that doesn't work for me. I'm super busy on Tuesday, so let's do 3:30 PM on Wednesday.", "Unfortunately, that does not work for me. I am very busy on Tuesday, so let us meet at 3:30 PM on Wednesday."),
        (formalMark + "I messed up the order, my bad. I'll fix it tonight.", "I made a mistake with the order, and I apologize. I will correct it tonight."),
        (formalMark + "The report is attached.", "The report is attached."),
    ];

    public static async Task<string> Formal(string text, CleanRules r) {
        if (Phrase.Words(text).Count < 3 || text.Contains("```")) return Tone.Neat.Apply(text);
        try {
            var answer = await Thinker.Shared.Ask([.. Prompt(r, formalShots), new("user", formalMark + text)], Phrase.Words(text).Count * 3 + 60);
            return KeepsMeaning(answer, text) ? answer : Tone.Neat.Apply(text);
        } catch { return Tone.Neat.Apply(text); }
    }

    /// Every number and name has to still be there, and it can't have grown or shrunk much.
    public static bool KeepsMeaning(string now, string old) {
        static IEnumerable<string> Numbers(string s) => s.SplitBy(c => !char.IsDigit(c)).Order(StringComparer.Ordinal);
        List<string> a = Phrase.Words(old), b = Phrase.Words(now); var got = b.Select(Phrase.Bare).ToHashSet();
        if (!Numbers(now).SequenceEqual(Numbers(old)) || b.Count * 2 < a.Count || b.Count > a.Count * 2 + 6 || now.Contains("[Say this")) return false;
        if (now.Count(c => c == '?') != old.Count(c => c == '?')) return false;
        // Capitals in the middle of a sentence are names.
        foreach (var (word, next) in a.Zip(a.Skip(1))) {
            if (word.LastChar().Is(".?!:") || !char.IsUpper(next[0])) continue;
            var name = Phrase.Bare(next);
            if (name.Length > 2 && name is not ("ill" or "ive" or "asap") && !got.Contains(name)) return false;
        }
        return true;
    }
}

/// How formal the words themselves are. Only `formal` asks the language model; the rest is instant.
[JsonConverter(typeof(JsonStringEnumConverter<Tone>))]
public enum Tone { Mine, Relaxed, Neat, Formal }

public static class Tones {
    public static string Name(this Tone t) => t switch { Tone.Mine => "As I say it", Tone.Relaxed => "Relaxed", Tone.Neat => "Neat", _ => "Formal" };
    public static string About(this Tone t) => t switch {
        Tone.Mine => "Your words, untouched.", Tone.Relaxed => "“I am” becomes “I’m”, like you’d say it.",
        Tone.Neat => "“Gonna” becomes “going to”. The rest stays yours.", _ => "Rewrites it more politely. Takes a moment longer."
    };
    private static readonly (string, string)[] slang = [
        ("gonna", "going to"), ("wanna", "want to"), ("kinda", "kind of"), ("sorta", "sort of"), ("lemme", "let me"), ("gimme", "give me"), ("dunno", "don't know"), ("outta", "out of"),
        ("(?:['’]cause|cuz|coz)", "because"), ("(?:yeah|yep|yup)", "yes"), ("(?:nope|nah)", "no"), ("y['’]all", "you all"), ("c['’]mon", "come on"), ("lotta", "lot of"), ("tryna", "trying to"), ("shoulda", "should have"), ("coulda", "could have"), ("woulda", "would have"), ("wassup", "what's up"),
    ];
    private static readonly (string, string)[] contractions = [
        ("I am", "I'm"), ("I have been", "I've been"), ("I will", "I'll"), ("we are", "we're"), ("we will", "we'll"), ("you are", "you're"), ("they are", "they're"), ("it is", "it's"), ("that is", "that's"), ("he is", "he's"), ("she is", "she's"),
        ("do not", "don't"), ("does not", "doesn't"), ("did not", "didn't"), ("cannot", "can't"), ("will not", "won't"), ("is not", "isn't"), ("are not", "aren't"), ("was not", "wasn't"), ("could not", "couldn't"), ("should not", "shouldn't"), ("would not", "wouldn't"), ("have not", "haven't"), ("let us", "let's"),
    ];
    public static string Apply(this Tone t, string text) {
        static string Swap((string, string)[] list, string s, string after = "") {
            foreach (var (from, to) in list) s = Phrase.Replace(@"(?<![\w'’])" + from + @"(?![\w'’])" + after, s, p => char.IsUpper(p[0].First(char.IsLetter)) && !from.StartsWith("I ", StringComparison.Ordinal) ? to.UpFirst() : to);
            return s;
        }
        switch (t) {
            case Tone.Mine: return text;
            // "Yes, it is." can't be shortened, so another word has to follow.
            case Tone.Relaxed: return Swap(contractions, text, @"(?= \w)");
            default:
                var s = Phrase.Replace(@"\b(I|you|we|they) gotta\b", text, p => p[1] + " have to");
                return Swap(slang, Phrase.Replace(@"\bgotta\b", s, _ => "got to"));
        }
    }
}
