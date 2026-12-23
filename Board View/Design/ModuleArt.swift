import CoreGraphics
import Foundation

/// Artwork for sensors, modules and motors, which don't share the shape of a development board.
extension PrintedCircuit {
    /// Draw a module, or return false for a board that `drawBoard` handles.
    func drawModule(_ id: String, in size: CGSize) -> Bool {
        let red = 0xB3312F, blue = 0x174FAB, black = 0x1D2126, green = 0x1F7A48
        let copper = 0xD9A45B, white = 0xF1F3F4, amber = 0xF0A53A, glow = 0x7FE6A8

        /// Leave room for pins and parts that stick out past the edge by `dx` or `dy`.
        func begin(_ w: CGFloat, _ h: CGFloat, dx: CGFloat = 0, dy: CGFloat = 0, board: Int? = nil) {
            place(w + dx * 2, h + dy * 2, in: size)
            ctx.translateBy(x: dx, y: dy)
            guard let board else { return }
            rect(0, 2, w, h, 0x0B1215, 6)
            rect(0, 0, w, h, board, 6)
        }
        func ring(_ x: CGFloat, _ y: CGFloat, _ r: CGFloat, _ shade: Int, _ width: CGFloat) {
            ctx.setStrokeColor(color(shade))
            ctx.setLineWidth(width)
            ctx.strokeEllipse(in: CGRect(x: x - r, y: y - r, width: r * 2, height: r * 2))
        }
        func line(_ points: [(CGFloat, CGFloat)], _ shade: Int, _ width: CGFloat) {
            ctx.setStrokeColor(color(shade))
            ctx.setLineWidth(width)
            ctx.setLineJoin(.round)
            ctx.setLineCap(.round)
            ctx.addLines(between: points.map { CGPoint(x: $0.0, y: $0.1) })
            ctx.strokePath()
        }
        func hole(_ x: CGFloat, _ y: CGFloat) { dot(x, y, 5, silver); dot(x, y, 3.3, 0x15181A) }
        /// Pins leaving the bottom edge of a board.
        func legs(_ x: CGFloat, _ y: CGFloat, _ count: Int, _ space: CGFloat = 10) {
            for i in 0..<count { rect(x + CGFloat(i) * space - 1.5, y, 3, 17, silver, 0.5) }
            rect(x - 5, y - 6, CGFloat(count - 1) * space + 10, 8, dark, 1)
        }
        func trimmer(_ x: CGFloat, _ y: CGFloat) {
            rect(x, y, 20, 20, 0x2F6FD0, 2)
            dot(x + 10, y + 10, 6, white)
            rect(x + 5, y + 9, 10, 2, 0x707780)
        }
        /// Three-coil printed antenna.
        func antenna(_ x: CGFloat, _ y: CGFloat, _ width: CGFloat, _ height: CGFloat) {
            var points = [(CGFloat, CGFloat)]()
            for i in 0...6 {
                let step = x + width * CGFloat(i) / 6
                points += i % 2 == 0 ? [(step, y), (step, y + height)] : [(step, y + height), (step, y)]
            }
            line(points, gold, 2.4)
        }
        func terminal(_ x: CGFloat, _ y: CGFloat, _ count: Int, _ shade: Int = 0x2F6FD0) {
            rect(x, y, CGFloat(count) * 17, 22, shade, 2)
            for i in 0..<count { dot(x + 8.5 + CGFloat(i) * 17, y + 11, 5.5, silver); rect(x + 4.5 + CGFloat(i) * 17, y + 10, 8, 2, 0x5B636A) }
        }
        func wires(_ shades: [Int], from x: CGFloat, _ y: CGFloat, length: CGFloat) {
            for (i, shade) in shades.enumerated() {
                let top = y + CGFloat(i) * 6
                line([(x, top), (x + length * 0.5, top + CGFloat(i) * 3 - 5), (x + length, top + CGFloat(i) * 2)], shade, 4)
            }
        }

        ctx.saveGState()
        defer { ctx.restoreGState() }
        switch id {
        case "esp32-cam":
            begin(112, 150, board: black)
            for x: CGFloat in [7, 105] { for i in 0..<8 { rect(x - 3, 16 + CGFloat(i) * 11, 6, 6, gold, 1) } }
            rect(24, 12, 64, 58, silver, 2)
            rect(38, 26, 36, 36, dark, 4)
            dot(56, 44, 15, 0x3C424A); dot(56, 44, 10, dark); dot(56, 44, 6, 0x1D354D); dot(53, 41, 2.5, 0x6FA5C8)
            rect(42, 70, 28, 18, copper)
            rect(24, 88, 64, 12, 0xE9E2D0, 1)
            rect(92, 108, 13, 13, 0xFFF3B0, 2)
            printName("ESP32-CAM", 16, 138, 13)
        case "esp-01":
            begin(140, 82, board: black)
            for x: CGFloat in [10, 21] { for i in 0..<4 { rect(x - 4, 18 + CGFloat(i) * 12, 8, 8, gold, 1); dot(x, 22 + CGFloat(i) * 12, 2.3, dark) } }
            ic(38, 24, 26, 32); ic(74, 14, 24, 18)
            antenna(108, 14, 24, 52)
            printName("ESP-01", 66, 60, 10)
        case "bluetooth":
            begin(158, 74, dx: 10, board: blue)
            rect(28, 9, 122, 56, green, 2)
            ic(46, 21, 27, 27); ic(82, 25, 19, 19)
            antenna(118, 16, 26, 42)
            for i in 0..<6 { rect(-14, 11 + CGFloat(i) * 9.5, 18, 3, silver, 0) }
            rect(3, 7, 8, 59, dark, 1)
            printName("HC-05", 12, 71, 7)
        case "gsm":
            begin(126, 116, board: red)
            rect(27, 22, 72, 70, silver, 3)
            printName("SIM800L", 36, 61, 13, 0x333E47)
            for x: CGFloat in [9, 117] { for i in 0..<6 { dot(x, 20 + CGFloat(i) * 15, 4, gold); dot(x, 20 + CGFloat(i) * 15, 2, dark) } }
            for i in 0..<6 { ring(36 + CGFloat(i) * 6, 8, 5, copper, 1.8) }
        case "nrf24l01":
            begin(146, 78, board: black)
            for x: CGFloat in [12, 24] { for i in 0..<4 { rect(x - 4, 17 + CGFloat(i) * 11, 8, 8, dark); dot(x, 21 + CGFloat(i) * 11, 2.6, gold) } }
            ic(46, 26, 24, 24)
            rect(80, 18, 13, 38, silver, 6)
            antenna(106, 14, 30, 48)
            printName("NRF24L01", 40, 71, 9)
        case "rc522":
            begin(112, 158, board: blue)
            for i in 0..<8 { dot(21 + CGFloat(i) * 10, 9, 3.6, gold); dot(21 + CGFloat(i) * 10, 9, 1.8, dark) }
            ic(46, 26, 21, 21)
            rect(86, 24, 11, 25, silver, 5)
            for i in 0..<4 {
                let r = 9 + CGFloat(i) * 10
                for start in [CGFloat.pi * 0.72, -.pi * 0.28] {
                    ctx.addArc(center: CGPoint(x: 56, y: 102), radius: r, startAngle: start, endAngle: start + .pi * 0.56, clockwise: false)
                    ctx.setStrokeColor(color(white)); ctx.setLineWidth(2.6); ctx.strokePath()
                }
            }
            for (x, y) in [(CGFloat(9), CGFloat(58)), (103, 58), (17, 147), (95, 147)] { hole(x, y) }
            printName("RFID-RC522", 27, 151, 10)
        case "accelerometer":
            begin(118, 88, board: blue)
            hole(12, 12); hole(106, 12)
            ic(47, 28, 25, 20)
            line([(20, 50), (20, 24)], white, 1.6); line([(20, 50), (36, 50)], white, 1.6)
            printName("Y", 17, 21, 8); printName("X", 38, 53, 8)
            printName("3-AXIS", 72, 58, 9)
            for i in 0..<8 { dot(17 + CGFloat(i) * 12, 76, 4, gold); dot(17 + CGFloat(i) * 12, 76, 2, dark) }
        case "gas-sensor":
            begin(150, 98, dx: 8, board: blue)
            dot(58, 49, 41, 0x9AA1A8); dot(58, 49, 37, silver); dot(58, 49, 28, 0x8D959B)
            for i in -4...4 { for j in -4...4 where i * i + j * j < 17 { dot(58 + CGFloat(i) * 6, 49 + CGFloat(j) * 6, 1.6, 0x4D5459) } }
            trimmer(112, 14)
            for i in 0..<4 { rect(143, 26 + CGFloat(i) * 14, 19, 3, silver, 0) }
            rect(138, 20, 8, 56, dark, 1)
            printName("MQ-2", 107, 89, 11)
        case "hall-sensor":
            begin(88, 88, dy: 13, board: black)
            for i in 0..<3 { line([(34 + CGFloat(i) * 10, 45), (34 + CGFloat(i) * 10, 60)], silver, 2.4) }
            rect(27, 16, 34, 31, 0x33383E, 3); rect(27, 16, 34, 7, 0x4A5157, 3)
            printName("3144", 31, 39, 11)
            printName("N", 9, 36, 13, 0xF07A6E); printName("S", 71, 36, 13, 0x7FB4F5)
            legs(34, 88, 3)
        case "ir-sensor":
            begin(168, 66, dx: 17, board: blue)
            ic(58, 21, 24, 21); trimmer(94, 21)
            for (y, shade, shine) in [(CGFloat(6), 0xDCE9F2, white), (36, 0x2A2F36, 0x59626B)] {
                rect(-22, y, 34, 24, shade, 12); rect(6, y - 1, 6, 26, shade, 1)
                rect(-15, y + 5, 16, 4, shine, 2)
            }
            for y: CGFloat in [18, 33, 48] { rect(161, y - 1.5, 20, 3, silver, 0) }
            rect(155, 11, 9, 44, dark, 1)
            printName("IR", 132, 39, 14); dot(135, 53, 3, glow)
        case "ldr":
            begin(104, 92, dy: 13, board: blue)
            dot(52, 36, 25, 0xE9DFC5); dot(52, 36, 22, 0xC98D3E)
            var track = [(CGFloat, CGFloat)]()
            for i in 0..<6 {
                let y = 22 + CGFloat(i) * 5.6, reach = sqrt(max(0, 380 - (y - 36) * (y - 36))) - 4
                track += i % 2 == 0 ? [(52 - reach, y), (52 + reach, y)] : [(52 + reach, y), (52 - reach, y)]
            }
            line(track, 0x5A3517, 2.2)
            hole(11, 11); hole(93, 11)
            printName("LDR", 40, 77, 11)
            legs(37, 92, 4)
        case "rain-sensor":
            begin(150, 112, board: 0x2B2F33)
            for i in 0..<10 {
                let y = 12 + CGFloat(i) * 9.6
                rect(i % 2 == 0 ? 10 : 20, y, 120, 4.4, silver, 1)
            }
            rect(10, 12, 4.4, 82, silver); rect(136, 21, 4.4, 82, silver)
            for (x, y, r) in [(CGFloat(48), CGFloat(38), CGFloat(8)), (97, 62, 11), (62, 82, 6), (112, 28, 5)] {
                dot(x, y, r, 0x4FA9E8); dot(x - r * 0.3, y - r * 0.35, r * 0.28, white)
            }
        case "reed-switch":
            begin(148, 72, dy: 13, board: black)
            line([(12, 27), (136, 27)], silver, 2.4)
            rect(34, 16, 80, 22, 0x9CC8B4, 11); rect(40, 19, 68, 5, 0xD8F0E5, 2)
            line([(38, 28), (78, 26)], 0x59626B, 3); line([(70, 30), (110, 28)], 0x59626B, 3)
            printName("REED", 58, 58, 11)
            legs(64, 72, 3)
        case "soil-moisture":
            begin(92, 158, dy: 9)
            for x: CGFloat in [6, 58] {
                rect(x, 40, 28, 108, black, 4)
                ctx.setFillColor(color(black))
                ctx.addLines(between: [CGPoint(x: x, y: 144), CGPoint(x: x + 28, y: 144), CGPoint(x: x + 14, y: 160)])
                ctx.fillPath()
                rect(x + 8, 48, 12, 92, silver, 2)
            }
            rect(6, 2, 80, 48, black, 5)
            hole(18, 14); hole(74, 14)
            for x: CGFloat in [40, 52] { rect(x - 2, -12, 4, 19, silver, 0) }
            rect(34, 0, 24, 9, dark, 1)
            printName("SOIL", 32, 36, 12)
        case "sound-sensor":
            begin(156, 66, dx: 15, board: red)
            rect(-20, 14, 30, 38, silver, 4); rect(-20, 14, 9, 38, 0x2A2F36, 4)
            trimmer(36, 22); ic(76, 22, 25, 21)
            for y: CGFloat in [12, 26, 40, 54] { rect(149, y - 1.5, 20, 3, silver, 0) }
            rect(143, 5, 9, 56, dark, 1)
            for r: CGFloat in [6, 12, 18] {
                ctx.addArc(center: CGPoint(x: 112, y: 33), radius: r, startAngle: -0.8, endAngle: 0.8, clockwise: false)
                ctx.setStrokeColor(color(white)); ctx.setLineWidth(2.4); ctx.strokePath()
            }
        case "tcrt5000":
            begin(150, 66, dx: 10, board: blue)
            rect(-14, 7, 42, 52, dark, 3)
            dot(7, 20, 10, 0x4A78D0); dot(4, 17, 3, 0xA9C6F7)
            dot(7, 45, 10, 0x33383E); dot(4, 42, 3, 0x6A737C)
            ic(48, 23, 24, 20); trimmer(86, 22)
            for y: CGFloat in [12, 26, 40, 54] { rect(143, y - 1.5, 20, 3, silver, 0) }
            rect(137, 5, 9, 56, dark, 1)
        case "touch-sensor":
            begin(104, 92, dy: 13, board: red)
            for r: CGFloat in [33, 26, 19, 12, 5] { ring(52, 38, r, r == 33 ? white : gold, 2.4) }
            printName("TOUCH", 33, 84, 10)
            legs(42, 92, 3)
        case "water-sensor":
            begin(92, 148, dy: 9, board: red)
            for i in 0..<10 { rect(9 + CGFloat(i) * 7.8, i % 2 == 0 ? 50 : 56, 4, 86, i % 2 == 0 ? silver : gold, 1) }
            ic(18, 21, 14, 12); dot(70, 25, 4, glow)
            printName("WATER", 34, 40, 9)
            for i in 0..<3 { rect(35 + CGFloat(i) * 10, -12, 3, 18, silver, 0) }
            rect(31, 1, 31, 9, dark, 1)
        case "lcd":
            begin(212, 96, board: green)
            for i in 0..<16 { dot(20 + CGFloat(i) * 8.4, 8, 2.8, gold); dot(20 + CGFloat(i) * 8.4, 8, 1.4, dark) }
            rect(15, 18, 182, 64, dark, 3)
            rect(26, 28, 160, 44, 0x2458D6, 2)
            for row in 0..<2 { for i in 0..<16 { rect(31 + CGFloat(i) * 9.5, 32 + CGFloat(row) * 19, 7.6, 16, 0x3A6BE4, 0.5) } }
            printName("BOARD VIEW", 32, 46, 14.5, white); printName("23.4 C", 32, 65, 14.5, white)
            for (x, y) in [(CGFloat(7), CGFloat(9)), (205, 9), (7, 87), (205, 87)] { hole(x, y) }
        case "joystick":
            begin(118, 118, dx: 8, board: black)
            for (x, y) in [(CGFloat(10), CGFloat(10)), (108, 10), (10, 108), (108, 108)] { hole(x, y) }
            rect(24, 20, 74, 74, 0x3A4046, 6)
            dot(61, 57, 34, 0x15181B); dot(61, 57, 30, 0x2A2F35); dot(61, 57, 21, 0x1A1E22); dot(54, 50, 7, 0x3D444B)
            for i in 0..<5 { rect(-13, 34 + CGFloat(i) * 11, 18, 3, silver, 0) }
            rect(3, 28, 8, 58, dark, 1)
        case "keypad":
            begin(112, 146)
            rect(32, 104, 48, 44, 0xD5D9DC, 1)
            for i in 0..<7 { rect(37 + CGFloat(i) * 6, 104, 1.4, 44, 0x8D959B, 0) }
            rect(30, 140, 52, 12, dark, 2)
            rect(0, 0, 112, 110, 0x15181B, 7)
            let keys = Array("123A456B789C*0#D")
            for (i, key) in keys.enumerated() {
                let x = 8 + CGFloat(i % 4) * 25, y = 8 + CGFloat(i / 4) * 24.5
                rect(x, y, 21, 20, "ABCD*#".contains(key) ? 0xC43C38 : 0x2F6FD0, 3)
                printName(String(key), x + 6.5, y + 15, 13)
            }
        case "rotary-encoder":
            begin(110, 116, dy: 13, board: black)
            hole(12, 12); hole(98, 12)
            rect(24, 18, 62, 62, silver, 5); rect(29, 23, 52, 52, 0xA7B1B8, 4)
            dot(55, 49, 21, 0x59626B); dot(55, 49, 18, silver)
            for i in 0..<18 {
                let angle = CGFloat(i) / 18 * 2 * .pi
                line([(55 + cos(angle) * 15, 49 + sin(angle) * 15), (55 + cos(angle) * 18, 49 + sin(angle) * 18)], 0x6A737C, 1.4)
            }
            rect(53, 34, 4, 14, 0x3C424A, 1)
            printName("KY-040", 34, 99, 11)
            legs(35, 116, 5)
        case "motor-driver":
            begin(136, 136, board: red)
            rect(31, 4, 74, 40, dark, 2)
            for i in 0..<7 { rect(36 + CGFloat(i) * 10, 2, 5, 42, 0x3C424A, 1) }
            rect(38, 46, 60, 25, chip, 2); printName("L298N", 48, 64, 14)
            for i in 0..<10 { rect(42 + CGFloat(i) * 5.5, 71, 2.4, 8, silver, 0) }
            for x: CGFloat in [22, 114] { dot(x, 88, 12, 0x24282D); dot(x, 88, 9, silver) }
            terminal(34, 112, 3)
            for x: CGFloat in [-3, 117] {
                rect(x, 28, 22, 34, 0x2F6FD0, 2)
                for y: CGFloat in [36.5, 53.5] { dot(x + 11, y, 5.5, silver); rect(x + 10, y - 4, 2, 8, 0x5B636A) }
            }
            for i in 0..<4 { rect(94 + CGFloat(i) * 9, 116, 3, 16, gold, 0) }
        case "stepper-driver":
            begin(134, 110, board: green)
            rect(28, 40, 66, 22, dark, 2)
            for i in 0..<8 { rect(32 + CGFloat(i) * 7.6, 36, 3, 30, silver, 0) }
            rect(29, 41, 64, 20, chip, 2); printName("ULN2003", 38, 55, 10)
            for i in 0..<4 { dot(38 + CGFloat(i) * 15, 18, 5.5, 0xEC5B47); dot(36.5 + CGFloat(i) * 15, 16.5, 1.8, 0xF9B4AB) }
            rect(104, 30, 22, 50, white, 2)
            for i in 0..<5 { rect(111, 35 + CGFloat(i) * 8.6, 9, 3.4, 0x8D959B) }
            for i in 0..<4 { rect(8, 36 + CGFloat(i) * 10, 5, 5, gold) }
            for i in 0..<4 { rect(40 + CGFloat(i) * 12, 86, 5, 12, gold, 1) }
        case "relay":
            begin(166, 84, dx: 8, board: blue)
            rect(47, 11, 72, 62, 0x0D2F6E, 3); rect(47, 9, 72, 62, 0x2E7BE8, 3)
            printName("RELAY", 57, 36, 16); printName("5V DC  10A", 57, 53, 9)
            rect(126, 15, 30, 54, green, 2)
            for i in 0..<3 { dot(141, 25 + CGFloat(i) * 17, 6.5, silver); rect(136, 24 + CGFloat(i) * 17, 10, 2, 0x5B636A) }
            ic(22, 34, 12, 11); dot(27, 18, 4, 0xEC5B47); dot(27, 63, 4, glow)
            for y: CGFloat in [28, 42, 56] { rect(-13, y - 1.5, 19, 3, silver, 0) }
            rect(3, 20, 8, 44, dark, 1)
        case "piezo-buzzer":
            begin(112, 126)
            for x: CGFloat in [40, 72] { rect(x - 2, 92, 4, x == 40 ? 36 : 26, silver, 1) }
            dot(56, 52, 50, 0x0E1012); dot(56, 50, 50, 0x23272C); dot(56, 50, 42, 0x1A1D21)
            dot(56, 50, 10, 0x060708); ring(56, 50, 10, 0x3C424A, 2)
            printName("+", 22, 40, 24)
        case "servo":
            begin(176, 104, dx: 2)
            wires([0x6B4226, 0xD23B35, amber], from: 128, 66, length: 48)
            rect(4, 34, 132, 11, 0x2B6FD6, 2)
            hole(13, 39.5); hole(127, 39.5)
            rect(22, 18, 96, 80, 0x1F57B0, 5); rect(22, 16, 96, 80, 0x3480EE, 5)
            dot(48, 16, 15, 0x3480EE); dot(48, 12, 9, white)
            rect(22, 3, 74, 9, white, 4.5)
            for i in 0..<5 { dot(63 + CGFloat(i) * 7, 7.5, 1.3, 0x8D959B) }
            printName("SG90", 45, 68, 21)
        case "stepper-motor":
            begin(172, 122, dx: 2)
            wires([0x2F6FD0, 0xF08CB4, 0xF3D34A, amber, 0xD23B35], from: 112, 44, length: 60)
            rect(2, 48, 124, 26, 0xA7B1B8, 13)
            hole(12, 61); hole(116, 61)
            dot(64, 62, 48, 0x858E95); dot(64, 60, 48, silver); ring(64, 60, 40, 0xB9C0C5, 2)
            rect(100, 42, 18, 36, 0x2F6FD0, 3)
            dot(64, 36, 13, 0xB9C0C5); dot(64, 36, 8, gold); rect(58, 34.5, 12, 3, 0x9B6E24)
            printName("28BYJ-48", 38, 78, 12, 0x333E47)
        case "led":
            begin(84, 150)
            rect(33, 78, 4, 70, silver, 1); rect(47, 78, 4, 54, silver, 1)
            rect(16, 66, 52, 12, 0xA8201C, 3)
            rect(20, 8, 44, 64, 0xE0332C, 22); rect(20, 40, 44, 32, 0xE0332C, 0)
            rect(27, 18, 7, 34, 0xF9A29B, 3.5)
            rect(35, 50, 5, 18, 0x8F1B17, 1); rect(44, 44, 7, 24, 0x8F1B17, 1)
        case "resistor":
            begin(176, 56)
            line([(2, 28), (174, 28)], silver, 4)
            rect(42, 12, 92, 32, 0xD9BE8C, 12)
            rect(38, 9, 22, 38, 0xD9BE8C, 10); rect(116, 9, 22, 38, 0xD9BE8C, 10)
            for (x, shade) in [(CGFloat(46), 0xC43C38), (66, 0xC43C38), (80, 0x7A4A20)] { rect(x, x == 46 ? 9 : 12, 8, x == 46 ? 38 : 32, shade, 0) }
            rect(121, 9, 8, 38, 0xD4AF37, 0)
        case "breadboard":
            begin(176, 112)
            rect(0, 0, 176, 112, 0xF2F0EA, 5)
            for (y, shade) in [(CGFloat(6), 0xD23B35), (22, 0x2F6FD0), (88, 0xD23B35), (104, 0x2F6FD0)] { rect(8, y, 160, 1.8, shade, 0) }
            for y: CGFloat in [11, 17, 93, 99] { for i in 0..<25 where i % 6 != 5 { rect(11 + CGFloat(i) * 6.3, y, 2.8, 2.8, 0x4A4F53, 0.5) } }
            for i in 0..<26 { for y: CGFloat in [30, 36, 42, 48, 63, 69, 75, 81] { rect(8.5 + CGFloat(i) * 6.3, y - 1, 2.8, 2.8, 0x4A4F53, 0.5) } }
            rect(4, 54, 168, 5, 0xD3D0C6, 1)
        case "jumper-wires":
            begin(172, 104)
            for (i, shade) in [0xD23B35, amber, 0xF3D34A, 0x3FAE5B, 0x2F6FD0, 0x8A56C9].enumerated() {
                let y = 12 + CGFloat(i) * 16
                line([(26, y), (60, y + (i % 2 == 0 ? 7 : -5)), (112, y + (i % 2 == 0 ? -6 : 6)), (146, y)], shade, 5)
                rect(8, y - 5, 24, 10, dark, 2); rect(140, y - 5, 24, 10, dark, 2)
                rect(-2, y - 1.4, 11, 2.8, silver, 0); rect(163, y - 1.4, 11, 2.8, silver, 0)
            }
        case "push-button":
            begin(108, 108, dx: 10)
            for y: CGFloat in [22, 80] { rect(-9, y - 3, 14, 6, silver, 1); rect(103, y - 3, 14, 6, silver, 1) }
            rect(2, 2, 104, 104, 0x24282D, 7); rect(9, 9, 90, 90, 0xB9C0C5, 4)
            for x: CGFloat in [18, 90] { for y: CGFloat in [18, 90] { dot(x, y, 4, 0x24282D) } }
            dot(54, 56, 29, 0x15181B); dot(54, 53, 28, 0xD23B35); dot(47, 45, 9, 0xEC7A70)
        case "potentiometer":
            begin(112, 138)
            for x: CGFloat in [32, 56, 80] { rect(x - 2.5, 100, 5, 36, silver, 1) }
            dot(56, 60, 50, 0x2F6FD0); dot(56, 58, 50, 0x3E84EC)
            dot(56, 58, 33, 0xB9C0C5); dot(56, 58, 29, silver)
            for i in 0..<20 {
                let angle = CGFloat(i) / 20 * 2 * .pi
                line([(56 + cos(angle) * 24, 58 + sin(angle) * 24), (56 + cos(angle) * 29, 58 + sin(angle) * 29)], 0x6A737C, 1.6)
            }
            rect(53.5, 32, 5, 24, 0x3C424A, 1)
        case "dc-motor":
            begin(182, 88, dx: 6)
            wires([0xD23B35, 0x24282D], from: 150, 40, length: 34)
            rect(2, 16, 96, 56, 0xF2C230, 6); rect(2, 16, 96, 9, 0xF9DB74, 5)
            rect(-7, 37, 16, 14, white, 2)
            for (x, y) in [(CGFloat(24), CGFloat(27)), (24, 61), (84, 27), (84, 61)] { dot(x, y, 4, 0xB98F16) }
            rect(96, 24, 56, 40, 0xA7B1B8, 5); rect(96, 24, 56, 10, silver, 4)
            rect(146, 32, 9, 24, dark, 2)
        case "battery-pack":
            begin(178, 104, dx: 2)
            wires([0xD23B35, 0x24282D], from: 142, 44, length: 36)
            rect(0, 4, 144, 96, 0x1D2126, 6)
            for y: CGFloat in [12, 55] {
                rect(10, y, 116, 37, 0x2B8A57, 9); rect(10, y + 5, 116, 7, 0x57B784, 3)
                rect(102, y, 24, 37, copper, 6); rect(126, y + 12, 7, 13, silver, 2)
                printName("+", 106, y + 27, 22, white)
            }
        default:
            return false
        }
        return true
    }
}
