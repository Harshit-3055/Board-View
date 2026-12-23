import AVFoundation
import Combine
import SwiftUI

/// Reads short instructions with the iPhone's own voice, even when the ringer is off.
@MainActor
final class Narrator: NSObject, ObservableObject {
    private let voice = AVSpeechSynthesizer()

    func say(_ text: String) {
        voice.stopSpeaking(at: .immediate)
        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.playback, mode: .spokenAudio, options: .duckOthers)
        try? session.setActive(true)
        let words = AVSpeechUtterance(string: Speech.spoken(text))
        words.voice = AVSpeechSynthesisVoice(language: "en-US")
        words.rate = AVSpeechUtteranceDefaultSpeechRate * 0.94
        voice.speak(words)
    }

    func stop() {
        voice.stopSpeaking(at: .immediate)
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }
}

/// One instruction at a time in large type, read aloud, for when both hands are busy.
struct ReadAloudView: View {
    let project: Project
    let instructions: [Project.Instruction]
    @EnvironmentObject private var workshop: Workshop
    @StateObject private var narrator = Narrator()
    @Environment(\.dismiss) private var dismiss
    @ViewState private var index = 0
    @ViewState private var isMuted = false

    private var isFinished: Bool { index >= instructions.count }

    var body: some View {
        NavigationStack {
            VStack(spacing: 22) {
                ProgressView(value: Double(min(index, instructions.count)), total: Double(max(1, instructions.count))).tint(Theme.mint)
                if isFinished {
                    Spacer()
                    Label("That's everything", systemImage: "checkmark.seal.fill").font(.largeTitle.bold()).foregroundStyle(Theme.mint)
                    Text("Check the wiring once more before you connect power.").font(.title3).foregroundStyle(Theme.muted).multilineTextAlignment(.center)
                    Spacer()
                    Button { dismiss() } label: { ActionLabel(title: "Done", icon: "checkmark") }
                } else {
                    // The whole middle of the screen moves on, so a knuckle or elbow will do.
                    Button(action: next) {
                        ScrollView {
                            VStack(alignment: .leading, spacing: 16) {
                                Text(instructions[index].title.uppercased()).font(.subheadline.bold()).tracking(1).foregroundStyle(Theme.mint)
                                Text(instructions[index].text).font(.system(.largeTitle, weight: .bold)).lineSpacing(6)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                            }
                            .padding(24)
                        }
                        .scrollBounceBehavior(.basedOnSize)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .panel()
                        .contentShape(Rectangle())
                    }
                    .accessibilityHint("Marks this as done and reads the next one")
                    HStack(spacing: 14) {
                        control("Back", "chevron.left") { move(to: index - 1) }.disabled(index == 0).opacity(index == 0 ? 0.4 : 1)
                        control("Repeat", "speaker.wave.2") { read(evenIfMuted: true) }
                    }
                    Button(action: next) { ActionLabel(title: "Done, next", icon: "arrow.right") }
                }
            }
            .buttonStyle(.plain)
            .padding(20)
            .background(Theme.base.ignoresSafeArea())
            .navigationTitle(project.title).navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Close") { dismiss() } }
                ToolbarItem(placement: .primaryAction) {
                    Button {
                        isMuted.toggle()
                        if isMuted { narrator.stop() } else { read() }
                    } label: { Image(systemName: isMuted ? "speaker.slash" : "speaker.wave.2.fill") }
                        .accessibilityLabel(isMuted ? "Turn the voice on" : "Turn the voice off")
                }
            }
        }
        .tint(Theme.mint)
        .sensoryFeedback(.impact, trigger: index)
        .onAppear {
            // Carry on from the first thing that isn't ticked yet.
            index = instructions.firstIndex { !workshop.isDone($0.key, in: project) } ?? 0
            read()
            UIApplication.shared.isIdleTimerDisabled = true
        }
        .onDisappear { narrator.stop() }
    }

    private func control(_ title: String, _ icon: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: icon).font(.headline)
                .frame(maxWidth: .infinity, minHeight: 58)
                .panel(radius: 16)
                .contentShape(Rectangle())
        }
    }

    private func next() {
        guard !isFinished else { return }
        let key = instructions[index].key
        if !workshop.isDone(key, in: project) { workshop.toggle(key, in: project) }
        move(to: index + 1)
    }

    private func move(to place: Int) {
        withAnimation(.snappy(duration: 0.25)) { index = max(0, place) }
        read()
    }

    private func read(evenIfMuted: Bool = false) {
        guard !isMuted || evenIfMuted else { return }
        narrator.say(isFinished ? "That's everything. Check the wiring once more before you connect power." : instructions[index].text)
    }
}
