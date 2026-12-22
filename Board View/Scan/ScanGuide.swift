import SwiftUI

struct ScanGuide: View {
    let usesText: Bool
    let hasCamera: Bool
    let trySample: () -> Void
    let analyzeExample: () -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    tip("viewfinder", usesText ? "Printed label mode" : "Board detection",
                        usesText
                            ? "This build uses Apple Vision to read known model names, such as UNO R3 or ESP32. It needs a readable marking. The trained object detector isn’t bundled."
                            : "YOLO11s runs on this iPhone. It recognizes 32 trained classes across 29 board and shield families. Live results need three matching frames. The six other catalog entries are reference only.")
                    tip("camera", "Frame a single board",
                        usesText ? "Keep the printed name upright and close. Move away from glare. The green outline shows the lettering that matched." : "Center the whole board against a simple background. Keep it steady and try another angle if the result is unclear.")
                    tip("photo.on.rectangle", "Scan a photo",
                        "Choose a photo with the board in the center. A photo gives a single reading. Confirm the revision on the board before using a pinout.")
                    tip("lock", "On this device",
                        "Frames and photos are analyzed locally. Board View doesn’t save them to your library or upload them. Only your bookmarks are stored.")
                    Divider()
                    tip("square.stack", "Sample scans",
                        hasCamera ? "Swipe through three labeled examples to explore the app. Tap Camera to return to live scanning." : "This device has no rear camera. Swipe through the labeled examples or choose a photo to run recognition.")
                    Button(action: trySample) { ActionLabel(title: "Explore samples", icon: "arrow.right") }
                    Button(action: analyzeExample) {
                        Label("Analyze the Uno photo", systemImage: "viewfinder")
                            .font(.headline).foregroundStyle(Theme.mint)
                            .frame(maxWidth: .infinity, minHeight: 44)
                    }
                    VStack(alignment: .leading, spacing: 10) {
                        Text("Credits").font(.headline)
                        Text("[Uno photo](https://commons.wikimedia.org/wiki/File:Arduino-uno-perspective-transparent.png) by Creative Tools, cutout by JotaCartas · [CC BY 2.0](https://creativecommons.org/licenses/by/2.0/)")
                        Text("Pinouts by [Arduino](https://docs.arduino.cc/) · [CC BY-SA 4.0](https://creativecommons.org/licenses/by-sa/4.0/)")
                        Text("Board families based on the [IoTKITs class list](https://pmc.ncbi.nlm.nih.gov/articles/PMC12149570/).")
                    }
                    .font(.footnote)
                    .foregroundStyle(Theme.muted)
                }
                .padding(22)
            }
            .background(Theme.base)
            .navigationTitle("Scan guide")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
        }
        .tint(Theme.mint)
    }

    private func tip(_ icon: String, _ heading: String, _ description: String) -> some View {
        HStack(alignment: .top, spacing: 15) {
            Image(systemName: icon).font(.title3.weight(.medium))
                .frame(width: 28).foregroundStyle(Theme.mint)
            VStack(alignment: .leading, spacing: 6) {
                Text(heading).font(.headline)
                Text(description).font(.subheadline).foregroundStyle(Theme.muted).lineSpacing(4)
            }
        }
    }
}
