namespace iMutter;

/// Words that are sometimes orders and sometimes just words: "period", "next sentence", "press enter".
public static class Spoken {
    /// Right before one of these, it's about the thing itself: "the next sentence", "a new paragraph".
    public const string About = @"(?<!\b(?:a|an|the|that|this|my|your|his|her|their|our|its|no|any|every|each|another|one|two|three|first|second|last|whole|entire|of|with|without|word|words|say|said|says|saying|write|wrote|read|add|adding|need|needs|start|starts|started|starting|begin|make|insert|want|called)[ ,])";
    /// Kinds of period that aren't a dot.
    private const string kinds = @"\b(?:time|trial|grace|waiting|test|class|free|lunch|study|notice|payment|pay|holiday|rest|cooling|cooling off|incubation|probation|transition|recovery|long|short|brief|same|later|early|first|second|third|fourth|fifth|sixth|seventh|eighth|ninth|last|next|final|jurassic|triassic|victorian|colonial|romantic|classical|history|math|science|english|gym|art|a|an|the|that|this|my|your|his|her|their|our|its|no|any|every|each|per|of|on|word|said|say|missed)[ -]period\b";
    private const string more = @"(?!['’s-])(?!,? (?:of|piece|pieces|drama|dramas|cramps|pains?|pain|products?|costume|costumes|instrument|instruments|furniture|when|where|during|between|from|for|ended|ends|started|starts|lasted|lasts|is|was|will|has|had|key|button|sign|symbol)\b)";

    /// Whether this "period" can only be told from what the sentence means.
    public static bool IsUnclear(string s) => Phrase.Matches(@"\w \bperiod\b" + more, Phrase.Replace(kinds, s, _ => ""));

    /// "I went home next sentence it was late" becomes two sentences.
    public static string Ends(string text) {
        if (!Phrase.Matches(@"\b(sentence|period)\b", text)) return text;
        const string next = @"([^\s,.?!])?([\s,.?!]*)" + About + @"\b(?:next|new) sentence\b(?!['’-])(?!,? (?:is|are|was|were|must|should|(?:will|would|could|can)(?! (?:you|we|i|he|she|they)\b)|in|of|on|about|says|said|has|had|needs|need|starts|started|that|which|to|for|or|after|before|because|sounds|doesn['’]t|makes|made|please)\b)[,.?!]*(\s*)(\p{L}?)";
        var s = Phrase.Replace(next, text, p => {
            if (p[1] == "" && p[4] == "") return null;
            var marks = p[2].Where(c => ".?!".Contains(c)).ToArray();
            char mark = marks.Length > 0 ? marks[^1] : '.';
            return (p[1] == "" ? "" : p[1] + mark) + (p[4] == "" ? "" : (p[1] == "" ? "" : " ") + p[4].Up());
        });
        // The speech model already heard a new sentence there, or there's nothing after it.
        var hits = Text.Rx(@"([\p{L}\d'’]) [Pp]eriod\b" + more + @"[.,]?(?=\s+\p{Lu}|\s*$)", false).Matches(s).ToArray();
        foreach (var hit in hits.Reverse()) {
            // "First period" in the same breath doesn't change what the others mean.
            if (Phrase.Matches(kinds + "$", s[..(hit.Index + hit.Length)].TrimPunct())) continue;
            // "It was a strange period" has something for it to belong to.
            var one = hit.Groups[1]; var near = Phrase.Words(s[..(one.Index + one.Length)]);
            if (near.Skip(Math.Max(0, near.Count - 3)).SkipLast(1).Select(Phrase.Bare).Any(w => w is "a" or "an" or "the" or "this" or "that" or "my" or "your" or "his" or "her" or "their" or "our" or "its" or "every" or "each" or "one")) continue;
            s = s[..hit.Index] + one.Value + "." + s[(hit.Index + hit.Length)..];
        }
        return s;
    }

    /// The words before a closing "press enter", or nil if it isn't an order. A sent message can't be taken back, so this has to be clear.
    public static string? BeforeEnter(string words, bool sendIt, bool pressEnter) {
        if (MaybeEnter(words, sendIt, pressEnter) is { IsSure: true } kept) return kept.Before;
        if (!pressEnter) return null;
        var hit = Text.Rx(@"(?:^|[\s,]+)(?:(?:and|then|now|okay|ok) )*(?:press|hit) (?:enter|return)\W*$").Match(words);
        if (!hit.Success) return null;
        string order = hit.Value, before = words[..hit.Index];
        if (before == "") return "";
        bool ended = before.LastChar().Is(".?!");
        var cutAt = Text.Rx(@"[.?!]\s+(?=[^.?!]*$)").Match(before);
        var sentence = cutAt.Success ? before[(cutAt.Index + cutAt.Length)..] : before;
        if (!ended) {
            // "Then press enter" and "you just press enter" explain something.
            if (Phrase.Matches(@"\b(and|then)\b", order)) return null;
            if (Phrase.Matches(@"\b(to|you|i|we|they|he|she|just|or|must|can|can['’]t|will|should|could|would|not|don['’]t|didn['’]t|never|always|when|if|after|before|by|button|says?|said|word|words|and|then|please|simply|also|finally)$", before)) return null;
            if (Phrase.Matches(@"^\W*((and|so|then|okay|ok) )?(to|if|when|once|after|before|type|click|open|enter|select|choose|fill|first|next|finally)\b", sentence)) return null;
        } else if (Phrase.Matches(@"\b(and|then)\b", order) && Phrase.Matches(@"\b(type|click|select|choose|fill in|open|password|field|box)\b", before)) return null;
        return Cut(before);
    }

    private static string Cut(string s) {
        while (s != "" && (char.IsWhiteSpace(s[^1]) || s[^1] == ',')) s = s.DropLast();
        return s != "" && char.IsLetterOrDigit(s[^1]) ? s + "." : s;
    }

    public sealed record Enter(string Before, bool IsSure);

    /// The words before a closing "enter" or "send it", and whether that's clearly an order. Nil when it clearly isn't.
    public static Enter? MaybeEnter(string words, bool sendIt, bool pressEnter) {
        List<string> ways = [];
        if (pressEnter) ways.Add("enter");
        if (sendIt) ways.AddRange(["send it", "send this", "send that", "send", "send (?:the|this|my) message", "(?:press|hit|click) send"]);
        if (ways.Count == 0) return null;
        var hit = Text.Rx(@"(?:^|[\s,]+)(?:(?:now|okay|ok) )?(?:" + ways.Joined("|") + @")\W*$").Match(words);
        if (!hit.Success) return null;
        string before = words[..hit.Index], order = hit.Value;
        // Said on its own, it was looked at as a whole before.
        if (before == "" || order.Contains('?')) return null;
        if (Phrase.Matches(@"\b(to|you|i|we|they|he|she|it|please|and|then|or|will|just|don['’]t|didn['’]t|not|never|could|should|would|can|can['’]t|must|let['’]s|gonna|wanna|who|when|if|before|after|the|a|an|my|your|says?|said|word|press|hit|click|re|do|did|does|may|cannot|center|also|control|shift|command|alt|windows)[,]?$", before)) return null;
        bool ended = before.LastChar().Is(".?!"), isEnter = Phrase.Matches(@"^\W*enter\W*$", order);
        if (!isEnter || !ended) {
            // "When it's done, send it" and "The essay is ready. Send it" are about sending something else. Not sending by mistake matters most.
            var last = Composer.Sentences(before).LastOrDefault() ?? before;
            if (Phrase.Matches(@"^\W*(?:(?:and|so|then|okay|ok) )?(?:when|if|once|after|as soon as|before|until|whenever)\b", last) && !last.EndsWith('?')) return null;
            if (Phrase.Matches(@"\b(?:essay|draft|report|letter|email|e-mail|slides|paper|file|package|photo|picture|video|resume|application|form|invoice|document|invitation|box)\b[^?]*\b(?:is|are|looks?|reads?|sounds?|seems?|was)\b[^?]*$", last)) return null;
        }
        // "See you at six. Enter." can't be anything else.
        return new(Cut(before), ended && isEnter);
    }

    /// "Hi Sam, … Thanks, Maya" the way a letter looks.
    public static string Letter(string text) {
        const string name = @"(?-i:\p{Lu})[\p{L}'’-]*\.?(?: (?:and |& )?(?-i:\p{Lu})[\p{L}'’-]*){0,2}";
        var s = Phrase.Replace("^((?:hi|hey|hello|dear|good (?:morning|afternoon|evening)),? (?:" + name + @"|everyone|all|team|there|folks|guys))[,.!]\s+(\S)", text, p => p[1] + ",\n\n" + p[2].Up());
        return Phrase.Replace(@"([.?!])\s+((?:thanks|thank you|thanks so much|thank you so much|many thanks|best|best regards|kind regards|regards|warmly|sincerely|cheers|love|talk soon|see you soon)),?\s+(" + name + @")[.!]?\s*$", s, p => p[1] + "\n\n" + p[2].UpFirst() + ",\n" + (p[3].EndsWith('.') ? p[3].DropLast() : p[3]));
    }
}
