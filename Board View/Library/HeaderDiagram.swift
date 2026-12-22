import SwiftUI

struct HeaderDiagram: View {
    let map: HeaderMap
    @ViewState private var filter = "All"
    private let filters = ["All", "Power", "Ground", "Signals"]

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Picker("Highlight pins", selection: $filter) {
                ForEach(filters, id: \.self) { Text($0).tag($0) }
            }
            .pickerStyle(.segmented)
            .padding(.horizontal, 18)
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    Text(map.orientation)
                        .font(.subheadline).foregroundStyle(Theme.muted).lineSpacing(3)
                    VStack(spacing: 7) {
                        let rows = map.rows
                        ForEach(rows.indices, id: \.self) { i in
                            let n = map == .raspberryPi ? i * 2 + 1 : i + 1
                            HStack(spacing: 9) {
                                pin(rows[i].0, number: n, left: true)
                                pin(rows[i].1, number: map == .raspberryPi ? n + 1 : n, left: false)
                            }
                        }
                    }
                    .padding(.vertical, 15).padding(.horizontal, 8)
                    .panel(radius: 18)
                    Text(map == .raspberryPi ? "Pins 27 and 28 are reserved for add-on board identification." : "The pins marked Flash are reserved for internal memory.")
                        .font(.footnote).foregroundStyle(Theme.muted)
                    if let url = URL(string: map.source) {
                        Link("Manufacturer reference ↗", destination: url)
                    }
                }
                .padding(.horizontal, 18).padding(.bottom, 30)
            }
        }
        .padding(.top, 12)
        .background(Theme.base)
    }

    private func pin(_ name: String, number: Int, left: Bool) -> some View {
        let power = name == "5V" || name == "3.3V"
        let type = power ? "Power" : (name == "GND" ? "Ground" : "Signals")
        let color = power ? Color.orange : (name == "GND" ? Color.gray : Theme.mint)
        let circle = Text("\(number)").font(.system(.footnote, design: .monospaced).bold())
            .foregroundStyle(.black).frame(width: 29, height: 29).background(color, in: Circle())
        return HStack(spacing: 8) {
            if !left { circle }
            Text(name).font(.system(.caption, design: .monospaced).weight(.medium))
                .multilineTextAlignment(left ? .trailing : .leading)
            if left { circle }
        }
        .frame(maxWidth: .infinity, alignment: left ? .trailing : .leading)
        .opacity(filter == "All" || filter == type ? 1 : 0.3)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Pin \(number), \(name)")
    }
}
