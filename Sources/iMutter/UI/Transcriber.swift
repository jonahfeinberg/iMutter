import SwiftUI
import UniformTypeIdentifiers

/// Turns a sound or video file, or a link to one, into text.
@MainActor
final class Transcriber {
    static let shared = Transcriber()
    enum Stage: Equatable { case empty, working, done, needsHelper, failed(String) }
    @Observable final class Model {
        var stage = Stage.empty
        var link = ""
        var name = ""
        var doing = ""
        var text = ""
        var progress = 0.0
        /// How long it took, once it's done.
        var note = ""
    }
    let model = Model()
    private var work: Task<Void, Never>?
    var isWorking: Bool { model.stage == .working }

    /// It's a page in Settings.
    func open() { SettingsWindow.shared.show(.transcribe) }

    func clear() { work?.cancel(); (model.stage, model.link, model.name, model.text, model.progress, model.note) = (.empty, "", "", "", 0, "") }

    /// Stops right away, and keeps the text there is so far.
    func stop() {
        guard isWorking else { return }
        work?.cancel()
        let link = model.link
        if model.text.isEmpty { clear(); model.link = link; return }
        model.note = "Stopped at \(model.progress.formatted(.percent.precision(.fractionLength(0)))), \(Phrase.words(model.text).count.formatted()) words"
        model.stage = .done
    }

    func choose() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.audiovisualContent]
        panel.message = "Choose a sound or video file."
        if panel.runModal() == .OK, let url = panel.url { show(url) }
    }

    func show(_ url: URL) { open(); start(url.lastPathComponent) { try await self.read(url) } }

    func show(link typed: String) {
        open()
        model.link = typed
        guard let url = Links.read(typed) else { model.stage = .failed("That isn’t a link."); return }
        start(url.host() ?? typed) {
            let got: Links.Got
            do { got = try await Links.shared.get(url) { self.model.doing = $0; self.model.progress = $1 } } catch is Links.NeedsHelper { self.model.stage = .needsHelper; return }
            defer { try? FileManager.default.removeItem(at: got.folder) }
            self.model.name = got.title
            try await self.read(got.file)
        }
    }

    func getHelper() {
        let link = model.link
        start("Getting yt-dlp") {
            self.model.doing = "Downloading"
            try await Links.shared.fetchHelper { self.model.progress = $0 }
            // On its own, since this one is about to end.
            Task { self.show(link: link) }
        }
    }

    private func read(_ file: URL) async throws {
        (model.doing, model.progress, model.text) = ("Transcribing", 0, "")
        let from = Date()
        try await SoundFile.transcribe(file) { text, progress in if !Task.isCancelled { self.model.text = text; self.model.progress = progress } }
        try Task.checkCancellation()
        guard !model.text.isEmpty else { model.stage = .failed("Nobody’s talking in this one."); return }
        model.note = "\(Phrase.words(model.text).count.formatted()) words in \(Date().timeIntervalSince(from).formatted(.number.precision(.fractionLength(1)))) seconds"
        model.stage = .done
    }

    private func start(_ name: String, _ job: @escaping @MainActor () async throws -> Void) {
        work?.cancel()
        (model.stage, model.name, model.text, model.progress, model.note, model.doing) = (.working, name, "", 0, "", "Opening")
        work = Task {
            do { try await job() } catch is CancellationError {} catch { if !Task.isCancelled { model.stage = .failed(error.localizedDescription) } }
        }
    }
}

struct TranscribePage: View {
    @Bindable var model: Transcriber.Model
    @State private var isOver = false
    @State private var copied = false
    private var isBig: Bool { model.stage != .done && model.text.isEmpty }
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            if !isBig {
                HStack {
                    Text(model.name).font(brand(18, .semibold)).lineLimit(1).truncationMode(.middle)
                    Spacer()
                    if model.stage != .working { Button("New one") { Transcriber.shared.clear() }.buttonStyle(QuietButton(small: true)) }
                }
            }
            if isBig { start } else { result }
        }
        .contentShape(.rect)
        .dropDestination(for: URL.self) { urls, _ in
            guard let url = urls.first else { return false }
            url.isFileURL ? Transcriber.shared.show(url) : Transcriber.shared.show(link: url.absoluteString)
            return true
        } isTargeted: { isOver = $0 }
        .animation(.smooth(duration: 0.3), value: model.stage)
    }

    private var start: some View {
        VStack(spacing: 14) {
            VStack(spacing: 10) {
                switch model.stage {
                case .working:
                    Text(model.doing + "…").font(brand(19, .semibold))
                    Text(model.name).foregroundStyle(faint).lineLimit(1).truncationMode(.middle)
                    ProgressView(value: model.progress > 0 ? model.progress : nil).progressViewStyle(.linear).frame(width: 240).padding(.top, 6)
                    Button("Stop", systemImage: "stop.fill") { Transcriber.shared.stop() }.buttonStyle(QuietButton()).padding(.top, 8)
                case .needsHelper:
                    Text("One more thing for video sites").font(brand(19, .semibold))
                    Text("YouTube, Vimeo and most other sites need yt-dlp, a free program from GitHub. iMutter gets it once and keeps it to itself. Only use it on videos you’re allowed to.").foregroundStyle(faint).multilineTextAlignment(.center).frame(maxWidth: 390)
                    Button("Get yt-dlp") { Transcriber.shared.getHelper() }.buttonStyle(MainButton()).keyboardShortcut(.defaultAction).padding(.top, 8)
                default:
                    if case .failed(let why) = model.stage { Text(why).font(.system(size: 15, weight: .medium)).foregroundStyle(warn).multilineTextAlignment(.center).frame(maxWidth: 400).padding(.bottom, 4) }
                    Text(isOver ? "Let go!" : "Drop a sound or video here").font(brand(19, .semibold))
                    Button("Choose a file") { Transcriber.shared.choose() }.buttonStyle(QuietButton())
                }
            }
            .padding(24).frame(maxWidth: .infinity).frame(height: 270)
            .background(isOver ? markFill : panel, in: .rect(cornerRadius: 18))
            .overlay(RoundedRectangle(cornerRadius: 18).strokeBorder(isOver ? accent : edge.opacity(0.55), style: .init(lineWidth: 1.5, dash: model.stage == .working || model.stage == .needsHelper ? [] : [6, 5])))
            if model.stage != .working, model.stage != .needsHelper {
                HStack(spacing: 10) {
                    TextField("Or paste a link: YouTube, Vimeo, an MP3, anything", text: $model.link).textFieldStyle(PlainField()).onSubmit { Transcriber.shared.show(link: model.link) }
                    Button("Go") { Transcriber.shared.show(link: model.link) }.buttonStyle(MainButton()).disabled(model.link.trimmingCharacters(in: .whitespaces).isEmpty)
                }
                Text("Watching something? Say “transcribe the video I’m watching”, or drag a file or link to where the black shape comes out.").font(.system(size: 12.5)).foregroundStyle(faint).multilineTextAlignment(.center)
                Text("Files stay on this Mac. For a link, iMutter only goes online to get the video.").font(.system(size: 12.5)).foregroundStyle(faint)
            }
        }
    }

    private var result: some View {
        VStack(alignment: .leading, spacing: 14) {
            TextEditor(text: $model.text).font(.system(size: 15)).lineSpacing(4).scrollContentBackground(.hidden).padding(12).frame(height: 380).background(panel, in: .rect(cornerRadius: 16))
            HStack(spacing: 10) {
                if case .failed(let why) = model.stage { Text(why).foregroundStyle(warn) } else if model.stage == .working { ProgressView(value: model.progress).frame(width: 150); Text(model.progress, format: .percent.precision(.fractionLength(0))).monospacedDigit().foregroundStyle(faint) } else { Text(model.note).foregroundStyle(faint) }
                Spacer()
                if model.stage == .working { Button("Stop", systemImage: "stop.fill") { Transcriber.shared.stop() }.buttonStyle(QuietButton()) }
                Button("Save…") { save() }.buttonStyle(QuietButton())
                Button(copied ? "Copied!" : "Copy") { History.copy(model.text); copied = true; Task { try? await Task.sleep(for: .seconds(1.5)); copied = false } }.buttonStyle(MainButton())
            }.font(.system(size: 13))
        }
    }
    private func save() {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.plainText]
        panel.nameFieldStringValue = (UTType(filenameExtension: (model.name as NSString).pathExtension) == nil ? model.name : (model.name as NSString).deletingPathExtension).replacingOccurrences(of: "/", with: "-") + ".txt"
        if panel.runModal() == .OK, let url = panel.url { try? model.text.write(to: url, atomically: true, encoding: .utf8) }
    }
}
