using System.Text.Json;
using System.Text.Json.Nodes;
using System.Text.Json.Serialization;
namespace iMutter;

public sealed class KnownWord {
    public Guid Id { get; set; } = Guid.NewGuid();
    public string Word { get; set; } = "";
    /// What the speech model writes instead.
    public List<string> HeardAs { get; set; } = [];
    public bool Learned { get; set; }
}
/// What was heard wrong, and what it should have been. From "That was wrong", or added by hand.
public sealed class KnownPhrase {
    public Guid Id { get; set; } = Guid.NewGuid();
    public string Heard { get; set; } = "";
    public string Meant { get; set; } = "";
}
public sealed class Snippet {
    public Guid Id { get; set; } = Guid.NewGuid();
    public string Say { get; set; } = "";
    public string Get { get; set; } = "";
}

/// Where the black shape grows from.
[JsonConverter(typeof(JsonStringEnumConverter<Side>))] public enum Side { Right, Left, Top }
[JsonConverter(typeof(JsonStringEnumConverter<Sounds>))] public enum Sounds { Murmur, Pillow, Moon, Cloud, Cotton, Dew, Hush, Feather, Bubble, Droplet, Pop, Marble, Felt, Kalimba, Breath, Halo, Wood, Velvet, Latch, Harp, Off }
[JsonConverter(typeof(JsonStringEnumConverter<Keep>))] public enum Keep { Off, Month, Year, Forever }
[JsonConverter(typeof(JsonStringEnumConverter<Look>))] public enum Look { Light, Dark, System }

public static class Names {
    public static readonly Sounds[] Soft = [Sounds.Murmur, Sounds.Pillow, Sounds.Moon, Sounds.Cloud, Sounds.Cotton, Sounds.Dew, Sounds.Hush, Sounds.Feather];
    public static readonly Sounds[] Bright = Enum.GetValues<Sounds>().Where(s => !Soft.Contains(s) && s != Sounds.Off).ToArray();
    public static string Name(this Sounds s) => s == Sounds.Felt ? "Felt piano" : s.ToString();
    public static string About(this Sounds s) => s switch {
        Sounds.Murmur => "A tiny hum, like a mutter", Sounds.Pillow => "A low, padded thump", Sounds.Moon => "One round note", Sounds.Cloud => "A low chord drifting up", Sounds.Cotton => "Two muffled notes", Sounds.Dew => "One very small drop", Sounds.Hush => "Just air", Sounds.Feather => "Two light brushes",
        Sounds.Bubble => "A little glassy bubble", Sounds.Droplet => "Drops in still water", Sounds.Pop => "A tiny soap bubble pop", Sounds.Marble => "Two marbles touching", Sounds.Felt => "Two warm piano notes", Sounds.Kalimba => "Bright metal tines", Sounds.Breath => "A breath in, then out", Sounds.Halo => "A chord that blooms", Sounds.Wood => "Two light knocks", Sounds.Velvet => "Mellow electric piano", Sounds.Latch => "A crisp little switch", Sounds.Harp => "A quick run of strings", _ => "Silence"
    };
    public static string Name(this Keep k) => k switch { Keep.Off => "Off", Keep.Month => "For 1 month", Keep.Year => "For 1 year", _ => "Forever" };
    public static string Name(this Look l) => l switch { Look.Light => "White", Look.Dark => "Dark", _ => "Match my PC" };
    public static string Name(this Fillers f) => f switch { Fillers.Remove => "Remove", Fillers.Few => "Keep a few", _ => "Keep all" };
}

public sealed class Choices {
    public bool DidSetup { get; set; }
    /// The newest version whose new things this person has seen.
    public string SeenVersion { get; set; } = "";
    /// Looks for a new version when iMutter opens, and every day at noon.
    public bool ChecksDaily { get; set; } = true;
    public string Microphone { get; set; } = "";  // empty: the PC's current input
    public Shortcut TalkKey { get; set; } = Shortcut.Talk;
    public Shortcut LiteralKey { get; set; } = Shortcut.Literal;
    public bool UsesLiteralKey { get; set; } = true;
    public bool PausesMusic { get; set; } = true;
    /// Turns off everything else the PC plays, too.
    public bool MutesPc { get; set; } = true;
    public Sounds Sounds { get; set; } = Sounds.Murmur;
    /// Volume for each sound, 0 to 1.
    public Dictionary<string, double> Volumes { get; set; } = [];
    public double Volume(Sounds s) => Volumes.GetValueOrDefault(s.ToString(), 0.25);
    public Look Look { get; set; } = Look.Light;

    public bool FixesCorrections { get; set; } = true;
    public bool VoiceEdits { get; set; } = true;
    /// Types nothing until it's sure, instead of typing along.
    public bool ThinkOutLoud { get; set; } = true;
    public bool Literal { get; set; }
    public bool OnlyMyVoice { get; set; }
    public bool SendIt { get; set; } = true;
    /// "New tab", "go to Chrome": does it instead of typing it.
    public bool DoesOrders { get; set; } = true;
    /// Phrases the person made up, and what they do.
    public List<Command> Commands { get; set; } = [];
    /// "Press enter" at the end presses it.
    public bool PressesEnter { get; set; } = true;
    public bool MakesParagraphs { get; set; } = true;
    public bool SendItEverywhere { get; set; } = true;
    public List<string> SendItApps { get; set; } = [];

    public Fillers Fillers { get; set; } = Fillers.Remove;
    [JsonIgnore] public CleanRules Rules => new(Fillers, FixesCorrections, VoiceEdits);

    public List<WritingStyle> Styles { get; set; } = [WritingStyle.Friends, WritingStyle.Email, WritingStyle.Work];
    public Dictionary<string, string> StyleForApp { get; set; } = new() { ["discord"] = "Texting", ["whatsapp"] = "Texting", ["whatsapp.root"] = "Texting", ["phoneexperiencehost"] = "Texting", ["telegram"] = "Texting", ["outlook"] = "Email", ["olk"] = "Email", ["hxoutlook"] = "Email", ["thunderbird"] = "Email" };
    public string OtherStyle { get; set; } = "Everything else";

    public List<KnownWord> Words { get; set; } = [new() { Word = "iMutter", HeardAs = ["I mutter", "eye mutter"] }];
    public List<KnownPhrase> Phrases { get; set; } = [];
    public bool LearnsFromFixes { get; set; } = true;
    /// Changes capitals, punctuation and short forms to match how the person fixes them.
    public bool LearnsStyle { get; set; } = true;
    /// Uses the app, website and words around the person.
    public bool UsesNearbyText { get; set; } = true;
    public List<Snippet> Snippets { get; set; } = [new() { Say = "shrug", Get = "¯\\_(ツ)_/¯" }, new() { Say = "running late", Get = "Running late, be there in [minutes]!" }];

    public bool ShowsBubble { get; set; } = true;
    public Side Side { get; set; } = Side.Right;
    /// Points across.
    public double BubbleSize { get; set; } = 40;
    public bool Shimmer { get; set; } = true;

    public int UnloadMinutes { get; set; } = LanguageModel.IsSmallPc ? 1 : 10;  // 0: never
    public bool UnloadsOnLowBattery { get; set; } = true;
    public Keep History { get; set; } = Keep.Month;
    public bool SkipsPasswords { get; set; } = true;
    public List<string> PluginsOn { get; set; } = [];
}

/// The person's settings, saved as they change.
public sealed class Settings {
    private static Settings? shared;
    public static Settings Shared => shared ??= new();
    public static readonly JsonSerializerOptions Json = new() { WriteIndented = true, Encoder = System.Text.Encodings.Web.JavaScriptEncoder.UnsafeRelaxedJsonEscaping };
    public Choices Choices { get; private set; }
    /// After anything is changed.
    public event Action? Changed;
    /// Off in checks that try other settings, so the person's own stay as they are.
    public bool Saves = true;

    private Settings() {
        string? saved = null;
        try { if (File.Exists(Paths.Settings)) saved = File.ReadAllText(Paths.Settings); } catch { }
        Choices = Read(saved);
    }

    /// Settings added in later versions keep their defaults, and one that can't be read doesn't take the others with it.
    public static Choices Read(string? saved) {
        static Choices? Made(JsonObject all) { try { return all.Deserialize<Choices>(Json); } catch { return null; } }
        var merged = JsonSerializer.SerializeToNode(new Choices(), Json)!.AsObject();
        try {
            foreach (var (name, value) in saved == null ? [] : JsonNode.Parse(saved)!.AsObject()) {
                if (!merged.ContainsKey(name) || value == null) continue;
                var before = merged[name]?.DeepClone();
                merged[name] = value.DeepClone();
                if (Made(merged) is not { } c || typeof(Choices).GetProperty(name)?.GetValue(c) == null) merged[name] = before;
            }
        } catch { }
        return Made(merged) ?? new();
    }

    public void Change(Action<Choices> change) { change(Choices); Save(); Changed?.Invoke(); }
    /// For checks and for "Start over".
    public void Reset() { Choices = new(); Save(); Changed?.Invoke(); }
    public void Save() { if (Saves) Paths.Write(Paths.Settings, JsonSerializer.Serialize(Choices, Json)); }
}
