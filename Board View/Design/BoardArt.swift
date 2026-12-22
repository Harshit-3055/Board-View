import SwiftUI

/// Stylized, locally drawn catalog illustrations. Wiring diagrams are presented separately.
struct BoardArt: View {
    let board: Board
    var showcase = false

    var body: some View {
        Group {
            if board.id == "arduino-uno", showcase, let photo = UIImage(named: "UnoSample.png") {
                Image(uiImage: photo).resizable().scaledToFit()
            } else {
                Canvas { context, size in
                    context.withCGContext { PrintedCircuit.draw(board.id, in: $0, size: size) }
                }
            }
        }
        .shadow(color: .black.opacity(0.48), radius: showcase ? 9 : 4, x: 0, y: showcase ? 9 : 4)
        .accessibilityHidden(true)
    }
}
