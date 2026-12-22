import SwiftUI

struct ScanGuide: View {
    let usesText: Bool
    let hasCamera: Bool
    let catalog: Catalog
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
                            : "This iPhone recognizes \(catalog.labels.count) kinds of boards, sensors and modules. It also reads the names printed on them, which settles most look-alikes.")
                    if !usesText {
                        tip("checkmark.seal", "How sure is it?",
                            "“Identified” means the name was read or the match is strong. “Possible match” is a guess, so check the board. Parts outside the list can get a wrong name.")
                    }
                    tip("camera", "Frame one part",
                        usesText ? "Keep the printed name upright and close. Move away from glare. The green outline shows the lettering that matched." : "Center the whole part on a plain background and hold steady. If the result is unclear, move closer or show the side with the printed name.")
                    tip("photo.on.rectangle", "Scan a photo",
                        "Choose a sharp photo. If it shows several parts, each one is listed. Confirm the revision on the board before using a pinout.")
                    tip("lock", "On this device",
                        "Frames and photos are analyzed locally. Board View doesn’t save them to your library or upload them. Your bookmarks, parts and projects stay on this iPhone. When you ask for a project idea in Build, your words and parts list are sent to Google Gemini.")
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
                        Text("IoT Component Recognizer v1 trained by Shreya Singh with [Ultralytics YOLO11](https://github.com/ultralytics/ultralytics) (AGPL-3.0).")
                        Text("Training photos include [IoTKITs](https://pmc.ncbi.nlm.nih.gov/articles/PMC12149570/) (CC BY 4.0) and public Roboflow Universe datasets.")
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
