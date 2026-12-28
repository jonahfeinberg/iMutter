import SwiftUI

/// The app doing its thing: the black shape slides out of the side with what's being said, then the clean words land on the page.
struct QuoteShow: View {
    let examples: [Example]
    var type: CGFloat = 56
    @Environment(\.accessibilityReduceMotion) private var calm
    @State private var isOn = false
    @State private var said = ""
    @State private var got = ""

    var body: some View {
        GeometryReader { g in
            let w = g.size.width, h = g.size.height, isWide = w > h * 1.9, big: CGFloat = isWide ? min(1.5, h / 210) : 1.35
            ZStack {
                TimelineView(.periodic(from: .now, by: 0.53)) { c in
                    let blink = Int(c.date.timeIntervalSinceReferenceDate / 0.53) % 2 == 0
                    (Text(got) + Text("\u{2009}|").foregroundStyle(blink || !got.isEmpty && isOn ? accent : .clear).fontWeight(.regular))
                        .font(.system(size: type, weight: .bold)).tracking(-type * 0.03).foregroundStyle(deep).lineSpacing(-type * 0.05)
                }
                .frame(width: isWide ? w * 0.5 : w - 64, alignment: .leading)
                .position(x: isWide ? w * 0.09 + w * 0.25 : w / 2, y: isWide ? h * 0.52 : h * 0.6)
                EdgeCard(isOn: isOn, text: said, showsEnd: true, top: isWide ? h / big * 0.22 : 60, widest: isWide ? 190 : 200, level: {
                    let n = CACurrentMediaTime()
                    return 0.42 + 0.3 * sin(n * 5.1) * sin(n * 2.3) + 0.12 * sin(n * 9.7)
                }).frame(width: w / big, height: h / big).scaleEffect(big).frame(width: w, height: h).allowsHitTesting(false)
            }
        }
        .accessibilityElement().accessibilityLabel(examples.map { "You say: \($0.said). It types: \($0.got)" }.joined(separator: ". "))
        .task(id: examples) { await play() }
    }

    private func play() async {
        if calm { (isOn, said, got) = (true, examples[0].said, examples[0].got); return }
        func wait(_ s: Double) async -> Bool { (try? await Task.sleep(for: .seconds(s))) != nil }
        (isOn, said, got) = (false, "", "")
        guard await wait(0.7) else { return }
        while true {
            for e in examples {
                isOn = true
                guard await wait(0.55) else { return }
                for word in e.said.split(separator: " ") {
                    said += (said.isEmpty ? "" : " ") + word
                    guard await wait(word.hasSuffix(",") ? 0.36 : 0.19) else { return }
                }
                guard await wait(0.6) else { return }
                for word in e.got.split(separator: " ") {
                    got += (got.isEmpty ? "" : " ") + word
                    guard await wait(0.045) else { return }
                }
                guard await wait(0.35) else { return }
                isOn = false
                guard await wait(2.5) else { return }
                (said, got) = ("", "")
                guard await wait(0.5) else { return }
            }
        }
    }
}

/// A little browser that does what it's told.
struct OrderShow: View {
    var isOn = true
    @Environment(\.accessibilityReduceMotion) private var calm
    @State private var talks = false
    @State private var said = ""
    @State private var tabs = ["Whale facts", "Pizza near me"]
    @State private var at = 0
    @State private var isFull = false
    @State private var typed = ""

    var body: some View {
        GeometryReader { g in
            ZStack {
                VStack(spacing: 0) {
                    HStack(spacing: 6) {
                        HStack(spacing: 5) { ForEach(0..<3) { _ in Circle().fill(deep.opacity(0.18)).frame(width: 8) } }.padding(.trailing, 5)
                        ForEach(tabs.indices, id: \.self) { i in
                            Text(tabs[i]).font(.system(size: 11.5, weight: i == at ? .semibold : .regular)).lineLimit(1).padding(.horizontal, 10).frame(maxWidth: 108, alignment: .leading).frame(height: 27)
                                .background(i == at ? .white : .clear, in: .rect(cornerRadius: 8)).transition(.scale(scale: 0.6, anchor: .leading).combined(with: .opacity))
                        }
                        Spacer(minLength: 0)
                    }.padding(.horizontal, 12).frame(height: 40).background(deep.opacity(0.09))
                    VStack(alignment: .leading, spacing: 11) {
                        if typed.isEmpty {
                            Text(tabs[min(at, tabs.count - 1)]).font(.system(size: 18, weight: .bold))
                            ForEach([0.92, 0.8, 0.86, 0.5], id: \.self) { k in Capsule().fill(deep.opacity(0.11)).frame(height: 8).frame(maxWidth: .infinity).scaleEffect(x: k, anchor: .leading) }
                        } else { Text(typed).font(.system(size: 16.5, weight: .medium)).fixedSize(horizontal: false, vertical: true) }
                        Spacer(minLength: 0)
                    }.padding(18).frame(maxWidth: .infinity, alignment: .topLeading)
                }
                .foregroundStyle(deep).background(.white).clipShape(.rect(cornerRadius: isFull ? 0 : 14)).shadow(color: deep.opacity(0.17), radius: 22, y: 12)
                .padding(.horizontal, isFull ? 0 : 34).frame(height: isFull ? g.size.height : 236)
                EdgeCard(isOn: talks, text: said, showsEnd: true, top: 44, widest: 190, level: {
                    let n = CACurrentMediaTime()
                    return 0.42 + 0.3 * sin(n * 5.1) * sin(n * 2.3)
                })
            }.frame(width: g.size.width, height: g.size.height)
        }
        .accessibilityElement().accessibilityLabel(isOn ? "Saying “go to the pizza tab”, “new tab” and “full screen”, and a browser doing it" : "Saying “new tab”, and the words being typed")
        .task(id: isOn) { await play() }
    }

    private func play() async {
        func wait(_ s: Double) async -> Bool { (try? await Task.sleep(for: .seconds(s))) != nil }
        while true {
            (said, talks, tabs, at, isFull, typed) = ("", false, ["Whale facts", "Pizza near me"], 0, false, "")
            if calm { (said, talks, at) = ("Go to the pizza tab", true, 1); return }
            guard await wait(0.9) else { return }
            for (order, act) in [("Go to the pizza tab", { at = 1 }), ("New tab", { tabs.append("New tab"); at = 2 }), ("Full screen", { isFull = true })] as [(String, () -> Void)] {
                said = ""
                talks = true
                guard await wait(0.5) else { return }
                for word in order.split(separator: " ") {
                    said += (said.isEmpty ? "" : " ") + word
                    guard await wait(0.2) else { return }
                }
                guard await wait(0.5) else { return }
                withAnimation(.spring(duration: 0.5, bounce: 0.16)) { if isOn { act() } else { typed += (typed.isEmpty ? "" : " ") + order + "." } }
                guard await wait(0.3) else { return }
                talks = false
                guard await wait(1.3) else { return }
            }
            guard await wait(0.9) else { return }
            withAnimation(.smooth(duration: 0.4)) { isFull = false }
            guard await wait(0.6) else { return }
        }
    }
}
