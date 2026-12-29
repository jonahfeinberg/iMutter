namespace iMutter;

// Long lists, copied over from the Mac version by a script.
public sealed partial class WritingStyle {
    /// Common short forms, for picking from.
    public static readonly (string Name, (string Long, string Short)[] Forms)[] ShorthandGroups = [
        ("Everyday", [("because", "bc"), ("you", "u"), ("your", "ur"), ("are", "r"), ("though", "tho"), ("okay", "ok"), ("please", "pls"), ("thanks", "thx"), ("thank you", "ty"), ("thank you so much", "tysm"), ("you’re welcome", "yw"), ("no problem", "np"), ("no worries", "nw"), ("sorry", "sry"), ("probably", "prob"), ("definitely", "def"), ("obviously", "obv"), ("seriously", "srsly"), ("really", "rly"), ("about", "abt"), ("before", "b4"), ("without", "w/o"), ("with", "w/"), ("people", "ppl"), ("something", "smth"), ("someone", "smn"), ("nothing", "nth"), ("favorite", "fav"), ("message", "msg"), ("picture", "pic"), ("information", "info"), ("homework", "hw"), ("birthday", "bday"), ("boyfriend", "bf"), ("girlfriend", "gf"), ("best friend", "bff"), ("love", "luv"), ("great", "gr8"), ("of course", "ofc")]),
        ("Reactions", [("laughing out loud", "lol"), ("laughing my a** off", "lmao"), ("laughing my f***ing a** off", "lmfao"), ("rolling on the floor laughing", "rofl"), ("oh my god", "omg"), ("oh my gosh", "omg"), ("shaking my head", "smh"), ("what the f***", "wtf"), ("what the actual f***", "wtaf"), ("what the hell", "wth"), ("what the heck", "wth"), ("as f***", "af"), ("shut the f*** up", "stfu"), ("for f***’s sake", "ffs"), ("I swear to god", "istg"), ("on god", "ong"), ("for real", "fr"), ("just kidding", "jk"), ("too much information", "tmi"), ("greatest of all time", "goat"), ("for the win", "ftw"), ("fear of missing out", "fomo"), ("you only live once", "yolo"), ("if you know you know", "iykyk")]),
        ("What I think", [("I don’t know", "idk"), ("I don’t care", "idc"), ("I don’t f***ing care", "idfc"), ("I guess", "ig"), ("to be honest", "tbh"), ("to be fair", "tbf"), ("not gonna lie", "ngl"), ("in my opinion", "imo"), ("in my humble opinion", "imho"), ("whatever", "wtv"), ("never mind", "nvm"), ("no big deal", "nbd"), ("my bad", "mb"), ("you know", "yk"), ("you know what I mean", "ykwim"), ("if you know what I mean", "iykwim"), ("if I remember correctly", "iirc"), ("correct me if I’m wrong", "cmiiw"), ("as far as I know", "afaik")]),
        ("Asking", [("what are you doing", "wyd"), ("where are you at", "wya"), ("how are you", "hru"), ("how about you", "hbu"), ("what about you", "wbu"), ("what do you mean", "wdym"), ("what do you think", "wdyt"), ("what’s up", "sup"), ("let me know", "lmk"), ("hit me up", "hmu")]),
        ("Hi and bye", [("good morning", "gm"), ("good night", "gn"), ("happy birthday", "hbd"), ("have a great day", "hagd"), ("be right back", "brb"), ("on my way", "omw"), ("on the way", "otw"), ("got to go", "gtg"), ("talk to you later", "ttyl"), ("talk to you soon", "ttys"), ("see you", "cya"), ("see you later", "cya"), ("good game", "gg"), ("I love you", "ily"), ("I love you so much", "ilysm"), ("I miss you", "imy")]),
        ("Time", [("right now", "rn"), ("tomorrow", "tmrw"), ("tonight", "tn"), ("today", "tdy"), ("weekend", "wknd"), ("minutes", "mins"), ("hours", "hrs"), ("real quick", "rq"), ("at the moment", "atm"), ("as soon as possible", "asap"), ("estimated time of arrival", "eta"), ("to be determined", "tbd"), ("to be announced", "tba")]),
        ("Slang spellings", [("going to", "gonna"), ("want to", "wanna"), ("got to", "gotta"), ("kind of", "kinda"), ("sort of", "sorta"), ("out of", "outta"), ("let me", "lemme"), ("give me", "gimme"), ("don’t know", "dunno"), ("come on", "cmon"), ("about to", "bouta"), ("you all", "yall")]),
        ("Online", [("by the way", "btw"), ("for your information", "fyi"), ("in real life", "irl"), ("direct message", "dm"), ("do not disturb", "dnd"), ("away from keyboard", "afk"), ("in case you missed it", "icymi"), ("too long didn’t read", "tldr"), ("throwback Thursday", "tbt")]),
    ];
    public static readonly (string Long, string Short)[] Shorthand = ShorthandGroups.SelectMany(g => g.Forms).ToArray();
}

public sealed partial class SoundMatcher {
    /// Names whose spelling says little about their sound.
    private static readonly Dictionary<string, string> odd = new() {
        ["siobhan"] = "shivon", ["niamh"] = "neev", ["saoirse"] = "sersha", ["caoimhe"] = "keeva", ["aoife"] = "eefa", ["sean"] = "shon", ["sinead"] = "shinaid", ["eoin"] = "owen", ["nguyen"] = "win", ["xochitl"] = "sochil", ["joaquin"] = "wakeen",
        ["jose"] = "hosay", ["jorge"] = "horhay", ["juan"] = "wan", ["javier"] = "havier", ["jesus"] = "haysus", ["julio"] = "hulio", ["guillermo"] = "giyermo", ["geoff"] = "jef", ["geoffrey"] = "jefree", ["stephen"] = "steven", ["phoebe"] = "feebee", ["chloe"] = "kloee", ["zoe"] = "zoee",
        ["hermione"] = "hermioni", ["penelope"] = "penelopi", ["persephone"] = "persefoni", ["isla"] = "ila", ["louis"] = "luee", ["leigh"] = "lee", ["leicester"] = "lester", ["worcester"] = "wooster", ["xiao"] = "shao", ["xavier"] = "zavier", ["zhang"] = "jang", ["zhou"] = "jo", ["qi"] = "chee", ["xi"] = "shee", ["cheng"] = "chung",
        ["thomas"] = "tomas", ["theresa"] = "teresa", ["anthony"] = "antony", ["hugh"] = "hyu", ["sioux"] = "soo", ["yosemite"] = "yosemiti", ["colonel"] = "kernel", ["one"] = "wun", ["two"] = "too", ["eight"] = "ate", ["you"] = "yu", ["eye"] = "i", ["why"] = "y", ["are"] = "r", ["see"] = "c", ["sea"] = "c", ["bee"] = "b", ["tea"] = "t", ["queue"] = "q", ["kaitlin"] = "katelin", ["caitlin"] = "katelin", ["caitlyn"] = "katelin",
    };
    private static readonly Dictionary<char, string> letters = new() { ['a'] = "e", ['b'] = "bi", ['c'] = "si", ['d'] = "di", ['e'] = "i", ['f'] = "ef", ['g'] = "ji", ['h'] = "ech", ['i'] = "a", ['j'] = "je", ['k'] = "ke", ['l'] = "el", ['m'] = "em", ['n'] = "en", ['o'] = "o", ['p'] = "pi", ['q'] = "kyu", ['r'] = "ar", ['s'] = "es", ['t'] = "ti", ['u'] = "yu", ['v'] = "vi", ['w'] = "dabelyu", ['x'] = "eks", ['y'] = "wa", ['z'] = "zi" };
}

public static partial class Orders {
    private static readonly (string, Move)[] moves = [
        (@"(?:enter|(?:press|hit|click|push|tap) (?:enter|return|send)|(?:send|submit)(?: (?:it|this|that|the message|this message|my message))?)", Move.Enter),
        (@"(?:(?:open|make|start|create|add|give me)(?: up)? )?(?:a |another )?(?:brand )?new tab", Move.NewTab),
        (@"(?:open|give me) another tab", Move.NewTab),
        (@"(?:go|switch|take me) to a (?:brand )?new tab", Move.NewTab),
        ("(?:close|exit|leave|kill|get out of|get rid of|x out of|exit out of|close out of|close out) " + the + @"(?:tab|page|web ?page|site|web ?site)", Move.CloseTab),
        (@"(?:reopen|bring back|restore|open|undo close) (?:that|the|my)(?: last| closed| last closed)? (?:tab|page)(?: back up| again| back| i just closed)", Move.ReopenTab),
        (@"(?:reopen|bring back|restore) (?:that |the |my )?(?:last |closed |last closed |previous )?(?:tab|page)", Move.ReopenTab),
        (@"(?:(?:go to|switch to|show) )?(?:the )?next tab", Move.NextTab),
        (@"(?:(?:go(?: back)? to|switch(?: back)? to|show) )?(?:the )?previous tab", Move.LastTab),
        (@"(?:(?:open|make|start|create)(?: up)? )?(?:a |another )?new window", Move.NewWindow),
        ("(?:close|exit|get rid of|get out of) " + the + "window", Move.CloseWindow),
        ("minimize(?: " + the + "(?:window|app)| this| it)?", Move.Minimize),
        ("hide " + the + "(?:window|app)", Move.Hide),
        (@"(?:(?:exit|leave|get out of|close|end|stop|turn off|go out of) (?:the )?full ?screen(?: mode)?|un[ -]?full ?screen)", Move.LeaveFullscreen),
        (@"(?:make|have) (?:this|the|my) window (?:take up|fill|cover) the (?:full|whole|entire) screen", Move.Fullscreen),
        (@"(?:(?:go|enter|make (?:this|it|the window|this window)|turn on|put (?:this|it) in(?:to)?|go in(?:to)?) )?full ?screen(?: mode| this| it| this window| the window)?", Move.Fullscreen),
        (@"go back(?: (?:a|one|to the (?:last|previous)) page)?", Move.Back),
        (@"go forward(?: (?:a|one) page)?", Move.Forward),
        ("(?:reload|refresh)(?: " + the + "(?:page|tab|site|website)| this| it)?", Move.Reload),
        (@"scroll up(?: a (?:bit|little))?", Move.Up), (@"(?:scroll|page) down(?: a (?:bit|little))?", Move.Down), (@"page up", Move.Up),
        (@"(?:go|scroll)(?: back)?(?: all the way)?(?: up)? to the (?:very )?top(?: of (?:the|this) page)?", Move.Top),
        (@"(?:go|scroll)(?: all the way)?(?: down)? to the (?:very )?bottom(?: of (?:the|this) page)?", Move.Bottom),
        (@"zoom in", Move.Bigger), (@"zoom out", Move.Smaller),
        (@"undo(?: (?:that|this|it))?", Move.Undo), (@"redo(?: (?:that|this|it))?", Move.Redo),
        (@"copy(?: (?:this|it|the selection|the selected text|the text))?", Move.Copy), (@"paste(?: (?:that|this|it))?(?: (?:here|in here))?", Move.Paste),
        (@"select (?:all|everything)(?: of (?:it|this))?", Move.All), (@"save(?: (?:this|the|my) (?:file|document|page|project))?", Move.Save),
    ];
    private static readonly (string, Media, bool IsBare)[] mediaWays = [
        (@"(?:pause|stop)(?: (?:the|this|my))? (?:music|song|video|playback|podcast|audio|track|movie)|pause it|stop playing(?: (?:the )?music)?", Media.Pause, false),
        (@"pause", Media.Pause, true),
        (@"(?:play|resume|unpause|continue|start|keep playing)(?: (?:the|this|my|some))? (?:music|song|video|playback|podcast|audio|track|movie)|(?:unpause|resume)(?: it)?|press play|hit play", Media.Play, false),
        (@"play(?: it)?|keep playing", Media.Play, true),
        (@"(?:(?:go|skip|jump|move|switch|change|advance|scroll|take me)(?: ahead| on| over| forward| down)? to|play|put on|show(?: me)?|start|watch) (?:the |my )?next (?:(?:youtube|tiktok) )?(?:video|vid|clip|short|reel|tiktok)|(?:skip|swipe past|scroll past) (?:past )?(?:(?:this|the|that) )?(?:(?:youtube|tiktok) )?(?:video|vid|clip|short|reel|tiktok)|next video", Media.NextVideo, false),
        (@"(?:(?:go|skip|jump|move|switch|change|scroll|take me)(?: back| up)? to|play|put on|show(?: me)?|watch) (?:the |my )?(?:previous|last) (?:(?:youtube|tiktok) )?(?:video|vid|clip|short|reel|tiktok)(?: again)?|(?:go )?back (?:a|one) (?:(?:youtube|tiktok) )?(?:video|vid|clip|short|reel|tiktok)|previous video", Media.LastVideo, false),
        (@"(?:(?:(?:go|skip|jump|move|switch|change|advance|scroll|take me)(?: ahead| on| over| forward| down)? to|play|put on|show(?: me)?|start|watch) )?(?:the |my )?next episode|skip (?:(?:this|the|that) )?episode", Media.NextEpisode, false),
        (@"(?:(?:(?:go|skip|jump|move|switch|change|scroll|take me)(?: back| up)? to|play|put on|show(?: me)?|watch) )?(?:the |my )?(?:previous|last) episode", Media.LastEpisode, false),
        (@"(?:(?:go|skip|jump|move|switch|change|advance|scroll|take me)(?: ahead| on| over| forward| down)? to|play|put on|show(?: me)?|start|watch) (?:the |my )?next", Media.Next, true),
        (@"(?:(?:go|skip|jump|move|switch|change|scroll|take me)(?: back| up)? to|play|put on|show(?: me)?|watch) (?:the )?previous(?: one)?|previous", Media.Last, true),
        (@"(?:(?:(?:go|skip|jump|move|switch|change|advance|scroll|take me)(?: ahead| on| over| forward| down)? to|play|put on|show(?: me)?|start|watch) )?(?:the )?next (?:song|track|one)|skip (?:this|the|that) (?:song|track|one)|skip (?:song|track)|skip to the next(?: (?:song|track|one))?", Media.Next, false),
        (@"skip(?: (?:it|this|that))?|next", Media.Next, true),
        (@"(?:(?:play|go(?: back)? to|skip(?: back)? to) )?(?:the )?(?:previous|last) (?:song|track)(?: again)?|(?:go )?back (?:a|one) (?:song|track)|play (?:that|the last one) again", Media.Last, false),
        (@"(?:turn|crank) (?:it|(?:the |my )?(?:volume|music|sound|song)) up|turn up (?:the |my )?(?:volume|music|sound|song)|volume up|(?:raise|increase) the volume|make it louder|louder", Media.Louder, false),
        (@"turn (?:it|(?:the |my )?(?:volume|music|sound|song)) down|turn down (?:the |my )?(?:volume|music|sound|song)|volume down|(?:lower|decrease|reduce) the volume|make it quieter|quieter|softer", Media.Quieter, false),
        (@"mute(?: (?:it|this|the (?:sound|volume|music|computer|video)|my (?:mac|pc|laptop|computer)))?|turn (?:the )?(?:sound|volume) off|turn off the sound", Media.Mute, false),
        (@"unmute(?: (?:it|this|the (?:sound|volume|music|computer|video)|my (?:mac|pc|laptop|computer)))?|turn (?:the )?(?:sound|volume) (?:back )?on|turn (?:back )?on the sound", Media.Unmute, false),
    ];
    private static readonly Dictionary<string, string[]> ways = new() {
        ["start"] = ["start", "begin", "play", "go", "run", "resume"], ["begin"] = ["begin", "start", "play", "go"], ["run"] = ["run", "start", "play"], ["stop"] = ["stop", "end", "finish", "pause"], ["end"] = ["end", "stop", "finish"], ["finish"] = ["finish", "done", "end"],
        ["pause"] = ["pause", "hold", "stop"], ["resume"] = ["resume", "continue", "unpause", "play", "start"], ["continue"] = ["continue", "resume", "next"], ["unpause"] = ["resume", "unpause", "play", "continue"], ["reset"] = ["reset", "restart", "clear"], ["restart"] = ["restart", "reset", "replay", "start over"], ["replay"] = ["replay", "play again", "restart"],
        ["skip"] = ["skip", "next"], ["next"] = ["next", "continue", "skip"], ["previous"] = ["previous", "back", "prev"], ["join"] = ["join", "join now"], ["shuffle"] = ["shuffle"], ["roll"] = ["roll"], ["spin"] = ["spin"], ["flip"] = ["flip"], ["record"] = ["record", "start recording"], ["refresh"] = ["refresh", "reload"], ["sign in"] = ["sign in", "log in", "login"], ["log in"] = ["log in", "sign in", "login"],
        // These only count with their whole name.
        ["open"] = [], ["show"] = [], ["hide"] = [], ["expand"] = [], ["collapse"] = [], ["close"] = [], ["add"] = [], ["create"] = [], ["view"] = [], ["try"] = [], ["check"] = [], ["edit"] = [], ["learn"] = [], ["see"] = [], ["get"] = [], ["take"] = [],
    };
    private static readonly (string, string)[] shots = [
        ("Close out of this thing I have open in the tab.", "close this tab"), ("Open the window, it's hot in here.", "type"), ("Get me back to the page I was just on.", "go back"),
        ("Pull Spotify up for me on the screen.", "open Spotify"), ("Leave the page blank for now.", "type"), ("Make the window take up the whole screen.", "full screen"),
        ("Go to the second page of the packet.", "type"), ("Find me the tab where I was reading about whales.", "go to the tab about whales"), ("Show Dad the website when he's home.", "type"),
        ("Put this window away.", "minimize this window"), ("Close the tab at the restaurant.", "type"), ("Have this window fill the entire screen.", "full screen"), ("Open Safari and tell me if it works for you.", "type"), ("Bring that tab I closed back.", "reopen the last tab"),
    ];
    private static readonly (string, string)[] sendShots = [
        ("I'll be there at six. Send it.", "order"), ("The draft looks great. Send it.", "message"), ("Thanks for dinner, it was so good, send it.", "order"), ("If Kim says yes to the photo, send it.", "message"),
        ("Okay, sounds good enter", "order"), ("Leaving in five minutes, enter.", "order"), ("Knock on the door, then enter.", "message"), ("Can you pick me up? Send.", "order"), ("Finish the slides tonight. Send this.", "message"),
        ("Happy birthday, Theo. Send this.", "order"), ("You can use the side door to enter", "message"), ("Do you want pizza or tacos? Enter.", "order"), ("Your letter reads really well. Send it.", "message"),
    ];
}
