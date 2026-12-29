namespace iMutter;

/// "She said quote see you soon end quote" becomes: She said "see you soon."
/// The language model only gets these right most of the time, so they're put in before it sees anything.
public static class Quotes {
    /// Before "quote", these mean it's about a quote: "a quote", "can you quote me a price".
    private const string about = @"(?<!\b(?:a|an|the|this|that|my|your|his|her|their|our|its|any|every|each|another|some|no|one|to|can|could|will|would|you|we|they|please|first|second|last|next|favorite|famous|good|great|price|free|direct|word|in|of|with|end|close|closed|un) )";
    private const string opens = @"\b(?:(?:open|begin|start) quotes?|" + about + @"quotes?)\b(?!['’-])";
    private const string closes = @"\b(?:end[ -]?(?:of )?quotes?|un-?quote|closed? quotes?)\b(?!['’-])";

    /// Someone said "quote" and hasn't said "end quote" yet.
    public static bool IsOpen(string s) {
        var text = Write(s);
        var hit = Text.Rx(@"(?:\b(?:open|begin|start) quotes?|" + about + @"\bquote)\b(?!['’-])(?! (?:me|him|us|them|from|for)\b)").Match(text);
        return hit.Success && Phrase.Words(text[(hit.Index + hit.Length)..]).Count <= 40;
    }

    public static string Write(string s) {
        if (!Phrase.Matches(closes, s)) return s;
        string done = "", rest = s;
        while (true) {
            var open = Text.Rx(opens).Match(rest);
            if (!open.Success) break;
            var close = Text.Rx(closes).Match(rest, open.Index + open.Length);
            if (!close.Success) break;
            string inside = rest[(open.Index + open.Length)..close.Index], before = rest[..open.Index], after = rest[(close.Index + close.Length)..];
            inside = inside.DropWhile(c => " ,.:;".Contains(c)).TrimEndOf(" ,;:");
            // "Quote unquote best friend", and talking about the words themselves.
            if (inside == "" || Phrase.Matches("^(and|or|and then|then)$", inside)) { done += rest[..(close.Index + close.Length)]; rest = after; continue; }
            before = before.TrimEndOf(" ");
            // A pause after "she said" can look like the end of a sentence.
            if (before.LastChar() == '.' && Phrase.Matches(@"\b(said|says|say|told \w+|asked|wrote|writes|replied|yelled|like|goes|went)\.$", before)) before = before.DropLast() + ",";
            var mark = after.PrefixWhile(c => ",.?!".Contains(c)).FirstChar();
            after = after.DropWhile(c => ",.?!".Contains(c)).DropWhile(c => c == ' ');
            var soFar = done + before; bool isStart = soFar == "" || soFar.LastChar().Is(".?!\n");
            if (isStart || before.LastChar() == ',' || before.LastChar() == ':') inside = inside.UpFirst();
            char? end = inside.LastChar().Is(".?!") ? inside[^1] : null; var outside = "";
            bool goesOn = after != "" && (mark == null || mark == ',') && !(end != null && mark == null && char.IsUpper(after[0]) && !Phrase.Matches(@"^I\b", after));
            if (goesOn) {
                if (end == '.') { inside = inside.TrimEndOf("."); end = null; }
                if (mark == ',' && end == null) inside += ",";
            } else if (mark is '?' or '!') {
                if (end == '.') { inside = inside.TrimEndOf("."); end = null; }
                // "Did she say "hello"?" asks about it. "She asked, "Are you okay?"" has the question in it.
                var sentence = Composer.Sentences(soFar).LastOrDefault() ?? "";
                bool asks = !isStart && Phrase.Matches(@"^((and|so|but|wait|okay|ok|hey),? )*(who|what|when|where|why|how|which|can|could|would|will|do|does|did|is|are|was|were|has|have|had|should)\b", sentence);
                if (end == null) { if (asks) outside = mark.ToString()!; else inside += mark; }
            } else if (end == null) inside += ".";
            done += before + (before == "" ? (done == "" || char.IsWhiteSpace(done[^1]) ? "" : " ") : before[^1] is '\n' or '\r' ? "" : " ") + "\"" + inside + "\"" + outside + (after == "" ? "" : " ");
            rest = after;
        }
        return done + rest;
    }

    /// Whether the model kept every quote it was given.
    public static bool Survive(string answer, string said) { static int Count(string s) => s.Count(c => "\"“”".Contains(c)); return Count(answer) >= Count(said); }

    /// The sentence turned out to go on after the quote.
    public static string Settle(string s) => s.Contains('"') ? Text.Rx(@"(\p{L})\.("" \p{Ll})", false).Replace(s, "$1$2") : s;
}
