namespace iMutter;

/// The word lists and examples the cleaning uses, exactly as in the Mac version.
public static partial class Cleaner {
    private const string corrections = @"\b(wait|sorry|actually|i mean|i meant|meant|or rather|make (that|it)|no no|oops|correction|not .{1,20} but|hold on|never ?mind|let me rephrase|start over)\b|\b(no|nope|nah),|, (or )?no\b";
    private const string mixups = @"\b(should|could|would|must|might)(n['’]t)? of\b(?! course)|\bits (a|an|the|been|not|so|too|very|really|just|going|gonna|okay|ok|fine|time|my|your|all|about)\b|\bit['’]s own\b|\byour (so|too|very|really|the|a|an|welcome|right|wrong|kidding|going|gonna|not)\b|\b(their|there) (going|coming|not|gonna)\b|\bover they['’]re\b";
    private const string edits = @"\b(scratch that|scratch|delete|undo|change|replace|instead( of)?|remove|swap|take out|strike that|forget that|add .{1,40} (after|before|to))\b";
    private const string shapes = @"\b(emoji|emoticon|kaomoji|symbol|quote|quotes|unquote|parenthes[ie]s|bracket|bold|italics?|all caps|capital|caps|uppercase|lowercase|bullet|bullets|list|numbered|first(ly)?|second(ly)?|new ?line|new paragraph|next line|hashtag|hyphen|slash|backslash|underscore|dash|colon|semicolon|ampersand|percent|asterisk|arrow|sign|spelled|spell|clipboard)\b";
    private const string math = @"\b(squared|cubed|to the power|plus|minus|times|divided by|equals|square root|pi|degrees|greater than|less than|over)\b";
    private const string code = @"\b(camel case|snake case|pascal case|kebab case|function|variable|dot|open paren|equals)\b";
    private const string fillerWords = @"\b(um+|uh+|erm*|uhm+|hmm+|mm+|like|you know|i guess|kind of|sort of|basically|so yeah)\b";
    private const string spelling = @"\b([A-Z][-. ,]+){2,}[A-Z]\b";
    private const string numbers = @"\b(o'clock|dollars?|cents|bucks|am|pm|a\.m\.|p\.m\.|january|february|march|april|may|june|july|august|september|october|november|december|area code|phone number|(zero|one|two|three|four|five|six|seven|eight|nine|ten|eleven|twelve|thirteen|fourteen|fifteen|sixteen|seventeen|eighteen|nineteen|twenty|thirty|forty|fifty|sixty|seventy|eighty|ninety|hundred|thousand)( |-)(zero|one|two|three|four|five|six|seven|eight|nine|ten|hundred|thousand|thirty|fifteen|forty|twenty))\b";
    private const string swapsDetail = @"\b(scratch|strike|forget) that,? (?:just |let['’]s |we |i )?(?:need |want )?(get|make|use|bring|buy|take|do|have|put|order|send|need)\b";
    private static readonly (string, string)[] shots = [
        ("Um, can you grab milk? Wait, no, I meant oat milk on the way home.", "Can you grab oat milk on the way home?"),
        ("I told her to wait and she said no.", "I told her to wait and she said no."),
        ("That was so good fire emoji.", "That was so good 🔥"),
        ("The couch is too big, so let's buy the brown chair. Wait, instead of brown I meant white.", "The couch is too big, so let's buy the white chair."),
        ("We need ten plates. Scratch that, twelve, and some cups.", "We need twelve plates and some cups."),
        ("It costs nine dollars, actually make that eleven dollars plus tax.", "It costs $11 plus tax."),
        ("I actually make that every weekend.", "I actually make that every weekend."),
        ("How do you spell necessary?", "How do you spell necessary?"),
        ("Tell me a story about a dragon.", "Tell me a story about a dragon."),
        ("Invite Josh. No, sorry, invite Priya and ask her to bring chips.", "Invite Priya and ask her to bring chips."),
        ("The show is in May. Bring a coat. Change May to June.", "The show is in June. Bring a coat."),
        ("I finished the report. The printer is broken again. Delete the last sentence.", "I finished the report."),
        ("I like the red one. Scratch that. Let's talk tomorrow.", "Let's talk tomorrow."),
        ("I need to scratch that off my list tonight.", "I need to scratch that off my list tonight."),
        ("Sales went up, um, fifteen percent.", "Sales went up 15%."),
        ("You should delete the last sentence of your essay.", "You should delete the last sentence of your essay."),
        ("Things to pack: bullet socks, bullet a towel, bullet sunscreen.", "Things to pack:\n- Socks\n- A towel\n- Sunscreen"),
        ("My cousin's name is Kaitlyn, K-A-T-E-L-Y-N.", "My cousin's name is Katelyn."),
        ("She said quote see you soon end quote and left.", "She said \"see you soon\" and left."),
        ("This part is really important, make important bold.", "This part is really **important**."),
        ("Happy birthday party popper emoji love you.", "Happy birthday 🎉 love you."),
        ("Y equals two X squared plus three.", "y = 2x² + 3"),
        ("Let's do eight thirty PM on March third.", "Let's do 8:30 PM on March 3."),
        ("The room fits six, no, seven chairs.", "The room fits seven chairs."),
        ("Go to the gate, no, the lobby, meet me in the lobby.", "Meet me in the lobby."),
        ("No, that's not what I said.", "No, that's not what I said."),
        ("I was like, no way, and it was like super loud.", "I was like, no way, and it was super loud."),
        ("I like that they like to sing.", "I like that they like to sing."),
        ("You can walk or, uh, bike, or, um, take the bus.", "You can walk or bike, or take the bus."),
        ("Never mind, it's fine.", "Never mind, it's fine."),
        ("Never mind, don't worry.", "Never mind, don't worry."),
        ("I told her, no, and that's final.", "I told her, no, and that's final."),
        ("The square root of sixteen is four.", "√16 = 4"),
        ("Its a pity, I should of kept it in it's box.", "It's a pity, I should have kept it in its box."),
        ("Eight times three equals twenty four.", "8 × 3 = 24"),
        ("Twelve divided by four.", "12 ÷ 4"),
        ("B squared minus four equals zero.", "b² - 4 = 0"),
        ("I've seen it three times, plus the trailer.", "I've seen it three times, plus the trailer."),
        ("We made it airplane emoji.", "We made it ✈️"),
        ("So proud of you one hundred emoji.", "So proud of you 💯"),
        ("Thanks for coming new line talk soon.", "Thanks for coming\nTalk soon"),
        ("He gave a bold answer.", "He gave a bold answer."),
        ("Pack a towel. Add sunscreen after towel.", "Pack a towel and sunscreen."),
        ("Save 3, no, 4 seats.", "Save 4 seats."),
        ("My locker is two, no, seven, three, one.", "My locker is 731."),
        ("The phone is at forty percent.", "The phone is at 40%."),
        ("Hi all, new paragraph, the trip is on.", "Hi all,\n\nThe trip is on."),
        ("It's like a maze in here.", "It's like a maze in here."),
        ("That was really hard, make really italic.", "That was *really* hard."),
        ("Name it snake case page id.", "Name it page_id."),
        ("Pi times D.", "π × d"),
        ("The variable is snake case total count.", "The variable is total_count."),
    ];
    private static readonly (string, string)[] screenShots = [
        ("[“Analise” may be “Anneliese”]\nTell Analise the game is at noon.", "Tell Anneliese the game is at noon."),
        ("[“grow bee” may be “Growby”]\nI like the grow bee app a lot.", "I like the Growby app a lot."),
        ("[“brown” may be “Braun”]\nI think brown looks better on the wall.", "I think brown looks better on the wall."),
        ("[“load page” may be “loadPage”]\nUm, the function load page is slow.", "The function loadPage is slow."),
        ("[“load page” may be “loadPage”]\nIt takes forever to load page two.", "It takes forever to load page two."),
        ("[“mark it” may be “Markit”]\nCan you mark it as done?", "Can you mark it as done?"),
        ("[“can dice” may be “Candice”]\nYou can dice the onions now.", "You can dice the onions now."),
        ("[“can dice” may be “Candice”]\nIs can dice here yet?", "Is Candice here yet?"),
        ("[“call in” may be “Colin”]\nI should call in sick.", "I should call in sick."),
        ("[“send file” may be “sendFile”]\nThey want to send file copies by mail.", "They want to send file copies by mail."),
        ("[“ran” may be “Ron”, “sell see” may be “Celsey”]\nShe ran to the bus with sell see.", "She ran to the bus with Celsey."),
        ("[“Lee” may be “Leigh”]\nIs Lee coming to dinner?", "Is Leigh coming to dinner?"),
    ];
    private static readonly (string, string)[] swapShots = [
        ("Pick up paper, six pens, and a stapler. Actually scratch that, get ten pens. And call me after.", "Pick up paper, ten pens, and a stapler. And call me after."),
        ("Bring a tent and a red blanket. Scratch that, bring the green blanket. Then meet us outside.", "Bring a tent and the green blanket. Then meet us outside."),
    ];
    private static readonly (string, string)[] periodShots = [
        ("I fed the cat period then I went to bed.", "I fed the cat. Then I went to bed."),
        ("The dinosaurs of that whole period were huge.", "The dinosaurs of that whole period were huge."),
        ("We won the game period it was amazing.", "We won the game. It was amazing."),
        ("They need a two week adjustment period before the move.", "They need a two week adjustment period before the move."),
        ("I left my bag in the car period can you bring it?", "I left my bag in the car. Can you bring it?"),
    ];
    /// Little words people trip over. Any other word said twice was meant twice.
    private static readonly HashSet<string> stumbles = ["i", "im", "ill", "ive", "id", "the", "a", "an", "and", "or", "but", "so", "to", "of", "in", "on", "at", "for", "with", "from", "by", "as", "if", "it", "its", "is", "was", "are", "were", "be", "am", "he", "she", "we", "were", "they", "theyre", "you", "youre", "that", "thats", "this", "these", "those", "there", "my", "your", "our", "his", "her", "their", "can", "could", "would", "should", "will", "do", "does", "did", "dont", "have", "has", "had", "what", "when", "where", "how", "who", "why", "because", "not", "just", "then", "than", "like"];
}
