import SwiftUI

enum Theme {
    static let mint = Color(red: 0.42, green: 0.973, blue: 0.679)
    static let base = Color(red: 0.042, green: 0.050, blue: 0.059)
    static let panel = Color(red: 0.099, green: 0.114, blue: 0.123)
    static let muted = Color(red: 0.66, green: 0.69, blue: 0.71)
    static let edge = Color.white.opacity(0.095)
    static let ink = Color(red: 0.021, green: 0.090, blue: 0.065)
}

extension View {
    func panel(radius: CGFloat = 23) -> some View {
        background(Theme.panel, in: RoundedRectangle(cornerRadius: radius))
            .overlay { RoundedRectangle(cornerRadius: radius).strokeBorder(Theme.edge, lineWidth: 1) }
    }
}

struct Wordmark: View {
    var body: some View {
        HStack(spacing: 10) {
            Canvas { context, size in
                context.withCGContext { BoardMark.draw(in: $0, size: size.width, ink: Theme.mint.cgColor!) }
            }
            .frame(width: 32, height: 32)
            Text("Board View").font(.system(size: 25, weight: .bold)).tracking(-0.8)
        }
        .accessibilityElement(children: .combine)
    }
}

struct CircleIcon: View {
    let symbol: String
    var highlighted = false
    var size: CGFloat = 44

    var body: some View {
        Image(systemName: symbol)
            .font(.system(size: size * 0.429, weight: .medium))
            .foregroundStyle(highlighted ? Theme.mint : Color.white)
            .frame(width: size, height: size)
            .background(highlighted ? Theme.mint.opacity(0.12) : Color.white.opacity(0.07), in: Circle())
            .overlay { Circle().strokeBorder(Theme.edge, lineWidth: 1) }
            .contentShape(Circle())
    }
}

struct ActionLabel: View {
    let title: String
    let icon: String
    var body: some View {
        HStack(spacing: 9) {
            Text(title)
            Image(systemName: icon).font(.subheadline.bold())
        }
        .font(.body.weight(.semibold))
        .foregroundStyle(Theme.ink)
        .frame(maxWidth: .infinity)
        .padding(.vertical, 14)
        .background(Theme.mint, in: RoundedRectangle(cornerRadius: 15))
    }
}

struct BookmarkButton: View {
    let board: Board
    @EnvironmentObject private var saved: Bookmarks
    private var marked: Bool { saved.contains(board) }

    var body: some View {
        Button { saved.toggle(board) } label: {
            Image(systemName: marked ? "bookmark.fill" : "bookmark")
                .font(.system(size: 20, weight: .medium))
                .foregroundStyle(marked ? Theme.mint : Color.white)
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .sensoryFeedback(.selection, trigger: marked)
        .accessibilityLabel(marked ? "Remove \(board.name) from Saved" : "Save \(board.name)")
        .accessibilityIdentifier("bookmark-\(board.id)")
    }
}

struct Mat: View {
    var fine = false
    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width
            let h = geo.size.height
            ZStack {
                RadialGradient(colors: [Color(white: fine ? 0.19 : 0.28), Color(white: fine ? 0.105 : 0.122)],
                               center: UnitPoint(x: 0.45, y: 0.38), startRadius: 0, endRadius: max(w, h) * 0.72)
                Canvas { ctx, size in
                    let step = fine ? CGFloat(15) : 26
                    var dots = Path()
                    var lines = Path()
                    for x in stride(from: size.width.truncatingRemainder(dividingBy: step) / 2, to: size.width, by: step) {
                        for y in stride(from: size.height.truncatingRemainder(dividingBy: step) / 2, to: size.height, by: step) {
                            dots.addEllipse(in: CGRect(x: x - 0.85, y: y - 0.85, width: 1.7, height: 1.7))
                        }
                        lines.move(to: CGPoint(x: x, y: 0))
                        lines.addLine(to: CGPoint(x: x, y: size.height))
                    }
                    for y in stride(from: size.height.truncatingRemainder(dividingBy: step) / 2, to: size.height, by: step) {
                        lines.move(to: CGPoint(x: 0, y: y))
                        lines.addLine(to: CGPoint(x: size.width, y: y))
                    }
                    ctx.fill(dots, with: .color(.white.opacity(fine ? 0.12 : 0.19)))
                    if !fine { ctx.stroke(lines, with: .color(.white.opacity(0.055)), lineWidth: 0.65) }
                }
            }
        }
        .accessibilityHidden(true)
    }
}
