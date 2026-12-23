import CoreGraphics

/// Where each pin sits on a real board, measured from the top left corner with the printed name reading upright.
struct PinLayout {
    enum Side { case above, below, left, right }

    struct Pin: Equatable {
        let name: String
        /// Position across the board, from 0 to 1.
        let x: CGFloat
        let y: CGFloat
        /// Where there's room to write its name.
        let label: Side

        var kind: PinRole {
            if name.hasPrefix("GND") { return .ground }
            return ["5V", "3.3V", "VIN", "VBUS", "VSYS"].contains(name) ? .power : .signal
        }
    }

    /// The version these positions fit.
    let version: String
    /// Board size in millimeters.
    let size: CGSize
    /// How far connectors stick out past the left and right edges, in millimeters.
    var overhang: (left: CGFloat, right: CGFloat, top: CGFloat, bottom: CGFloat) = (0, 0, 0, 0)
    /// Printed words that read upright in this direction. When they vary between makers, pin labels are used instead.
    let words: [String]
    let pins: [Pin]

    private struct Row {
        let names: [String]
        let x: CGFloat, y: CGFloat
        let label: Side
        var dx: CGFloat = 0, dy: CGFloat = 0
    }

    private init(_ version: String, _ width: CGFloat, _ height: CGFloat, words: [String], rows: [Row]) {
        self.version = version
        self.words = words
        size = CGSize(width: width, height: height)
        pins = rows.flatMap { row in
            row.names.enumerated().compactMap { index, name in
                name.isEmpty ? nil : Pin(name: name, x: (row.x + row.dx * CGFloat(index)) / width, y: (row.y + row.dy * CGFloat(index)) / height, label: row.label)
            }
        }
    }

    private static let pitch: CGFloat = 2.54

    static func find(_ id: String) -> PinLayout? {
        func across(_ names: String, _ x: CGFloat, _ y: CGFloat, by step: CGFloat = pitch, _ label: Side) -> Row {
            Row(names: names.split(separator: " ").map { $0 == "-" ? "" : String($0) }, x: x, y: y, label: label, dx: step)
        }
        func down(_ names: String, _ x: CGFloat, _ y: CGFloat, _ label: Side) -> Row {
            Row(names: names.split(separator: " ").map { $0 == "-" ? "" : String($0) }, x: x, y: y, label: label, dy: pitch)
        }
        // The Uno's headers, which larger Arduino boards repeat.
        let top = [across("SCL SDA AREF GND D13 D12 D11 D10 D9 D8", 18.8, 2.54, .above), across("D7 D6 D5 D4 D3 D2 D1 D0", 45.72, 2.54, .above)]
        let power = "- IOREF RESET 3.3V 5V GND GND VIN"
        switch id {
        case "arduino-uno", "arduino-leonardo":
            var layout = PinLayout(id == "arduino-uno" ? "Arduino Uno R3" : "Arduino Leonardo", 68.58, 53.34, words: ["UNO", "LEONARDO", "ARDUINO", "DIGITAL", "ANALOG", "POWER"],
                                   rows: top + [across(power, 27.94, 50.8, .below), across("A0 A1 A2 A3 A4 A5", 50.8, 50.8, .below)])
            layout.overhang.left = id == "arduino-uno" ? 6.35 : 2
            return layout
        case "arduino-mega-2560":
            let even = stride(from: 22, through: 52, by: 2).map { "D\($0)" }.joined(separator: " ")
            let odd = stride(from: 23, through: 53, by: 2).map { "D\($0)" }.joined(separator: " ")
            var layout = PinLayout("Arduino Mega 2560 R3", 101.6, 53.34, words: ["MEGA", "ARDUINO", "DIGITAL", "ANALOG", "POWER", "COMMUNICATION"],
                                   rows: top + [across("D14 D15 D16 D17 D18 D19 D20 D21", 68.58, 2.54, .above), across(power, 27.94, 50.8, .below),
                                                across("A0 A1 A2 A3 A4 A5 A6 A7", 50.8, 50.8, .below), across("A8 A9 A10 A11 A12 A13 A14 A15", 73.66, 50.8, .below),
                                                down("5V \(even) GND", 93.98, 2.54, .left), down("5V \(odd) GND", 96.52, 2.54, .right)])
            layout.overhang.left = 6.35
            return layout
        case "arduino-nano":
            // The USB port is on the left.
            var layout = PinLayout("Arduino Nano", 43.18, 17.78, words: [],
                                   rows: [across("D12 D11 D10 D9 D8 D7 D6 D5 D4 D3 D2 GND RESET D0 D1", 3.81, 1.27, .above),
                                          across("D13 3.3V AREF A0 A1 A2 A3 A4 A5 A6 A7 5V RESET GND VIN", 3.81, 16.51, .below)])
            layout.overhang.left = 2
            return layout
        case "esp32":
            // The antenna is at the top and the USB port at the bottom.
            var layout = PinLayout("ESP32-DevKitC V4 with 38 pins", 27.9, 54.4, words: ["ESP32", "WROOM", "WROVER", "ESPRESSIF"],
                                   rows: [down("3.3V EN IO36 IO39 IO34 IO35 IO32 IO33 IO25 IO26 IO27 IO14 IO12 GND IO13 D2 D3 CMD 5V", 1.25, 7.4, .left),
                                          down("GND IO23 IO22 TX RX IO21 GND IO19 IO18 IO5 IO17 IO16 IO4 IO0 IO2 IO15 D1 D0 CLK", 26.65, 7.4, .right)])
            layout.overhang.bottom = 1
            return layout
        case "pico":
            // The name runs along the board, with the USB port on the right.
            var layout = PinLayout("Raspberry Pi Pico", 51, 21, words: ["RASPBERRY", "PICO"],
                                   rows: [across("GP0 GP1 GND GP2 GP3 GP4 GP5 GND GP6 GP7 GP8 GP9 GND GP10 GP11 GP12 GP13 GND GP14 GP15", 49.63, 1.61, by: -pitch, .above),
                                          across("VBUS VSYS GND 3V3EN 3.3V VREF GP28 GND GP27 GP26 RUN GP22 GND GP21 GP20 GP19 GP18 GND GP17 GP16", 49.63, 19.39, by: -pitch, .below)])
            layout.overhang.right = 1.3
            return layout
        case _ where id.hasPrefix("rpi-"):
            // Pin 1 is on the inner row, near the corner.
            let inner = "3.3V GPIO2 GPIO3 GPIO4 GND GPIO17 GPIO27 GPIO22 3.3V GPIO10 GPIO9 GPIO11 GND GPIO0 GPIO5 GPIO6 GPIO13 GPIO19 GPIO26 GND"
            let outer = "5V 5V GND GPIO14 GPIO15 GPIO18 GND GPIO23 GPIO24 GND GPIO25 GPIO8 GPIO7 GPIO1 GND GPIO12 GND GPIO16 GPIO20 GPIO21"
            let isZero = id.hasPrefix("rpi-zero"), isSmall = id.hasSuffix("-a-plus")
            var layout = PinLayout(isZero ? "Raspberry Pi Zero" : "Raspberry Pi with 40 pins", isZero || isSmall ? 65 : 85, isZero ? 30 : 56, words: ["RASPBERRY", "MODEL", "GPIO"],
                                   rows: [across(outer, 8.37, 2.23, .above), across(inner, 8.37, 4.77, .below)])
            if !isZero { layout.overhang.right = 2.5; layout.overhang.bottom = 1.5 } else { layout.overhang.bottom = 1 }
            return layout
        default:
            return nil
        }
    }
}
