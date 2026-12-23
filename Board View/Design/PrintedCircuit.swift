import Foundation
import CoreGraphics
import CoreText

/// Local artwork in points. The silhouettes group related form factors.
struct PrintedCircuit {
    let ctx: CGContext
    let dark = 0x101316, chip = 0x272B2F, silver = 0xDFE2E4, gold = 0xE8B457

    static func draw(_ id: String, in ctx: CGContext, size: CGSize) {
        let art = PrintedCircuit(ctx: ctx)
        if !art.drawModule(id, in: size) { art.drawBoard(id, in: size) }
    }

    /// Center a drawing of the given size and scale it to fit.
    func place(_ w: CGFloat, _ h: CGFloat, in size: CGSize) {
        let scale = min(size.width / (w + 14), size.height / (h + 10))
        ctx.translateBy(x: size.width / 2, y: size.height / 2)
        ctx.scaleBy(x: scale, y: scale)
        ctx.translateBy(x: -w / 2, y: -h / 2)
    }

    func color(_ v: Int) -> CGColor {
        CGColor(red: CGFloat(v >> 16) / 255, green: CGFloat(v >> 8 & 255) / 255,
                blue: CGFloat(v & 255) / 255, alpha: 1)
    }

    func rect(_ x: CGFloat, _ y: CGFloat, _ width: CGFloat, _ height: CGFloat, _ shade: Int, _ radius: CGFloat = 1) {
        ctx.setFillColor(color(shade))
        let r = CGRect(x: x, y: y, width: width, height: height)
        ctx.addPath(CGPath(roundedRect: r, cornerWidth: radius, cornerHeight: radius, transform: nil))
        ctx.fillPath()
    }

    func dot(_ x: CGFloat, _ y: CGFloat, _ r: CGFloat, _ shade: Int) {
        ctx.setFillColor(color(shade))
        ctx.fillEllipse(in: CGRect(x: x - r, y: y - r, width: r * 2, height: r * 2))
    }

    func printName(_ name: String, _ x: CGFloat, _ y: CGFloat, _ size: CGFloat, _ ink: Int = 0xEDF5F8) {
        ctx.saveGState()
        ctx.translateBy(x: x, y: y)
        ctx.scaleBy(x: 1, y: -1)
        ctx.textMatrix = .identity
        let font = CTFontCreateWithName("HelveticaNeue-Bold" as CFString, size, nil)
        let attrs = [kCTFontAttributeName: font, kCTForegroundColorAttributeName: color(ink)] as CFDictionary
        let line = CTLineCreateWithAttributedString(CFAttributedStringCreate(nil, name as CFString, attrs)!)
        ctx.textPosition = .zero
        CTLineDraw(line, ctx)
        ctx.restoreGState()
    }

    func socket(_ x: CGFloat, _ y: CGFloat, _ wide: CGFloat, _ tall: CGFloat) {
        rect(x, y + 2, wide, tall, dark, 2)
        rect(x, y, wide, tall, 0xA7B1B8, 2)
        rect(x + 1, y + 1, wide - 3, tall - 5, silver, 1.5)
        rect(x + 2, y + 1, wide - 5, 2, 0xFFFFFF)
        rect(x + wide * 0.4, y + 3, wide * 0.33, tall - 8, 0xC9CED3)
    }

    func header(_ x: CGFloat, _ y: CGFloat, _ count: Int, _ space: CGFloat = 8, holes: Bool = false) {
        if !holes { rect(x - 4, y - 4, CGFloat(count) * space + 8 - space, 9, dark) }
        for i in 0..<count {
            let p = x + CGFloat(i) * space
            if holes {
                dot(p, y, space * 0.34, gold)
                dot(p, y, space * 0.18, dark)
            } else {
                rect(p - 1.8, y - 2, 3.6, 4, 0x636970)
                rect(p - 1.6, y - 1.5, 3.2, 3.2, 0x040505)
            }
        }
    }

    func ic(_ x: CGFloat, _ y: CGFloat, _ width: CGFloat, _ height: CGFloat) {
        for i in stride(from: x + 2, through: x + width - 2, by: 4) {
            rect(i, y - 3, 2, height + 6, silver, 0)
        }
        rect(x, y - 1, width, height + 2, dark, 2)
        rect(x + 1, y, width - 2, height - 1, chip, 2)
        dot(x + 4, y + 4, 1.4, 0x565F62)
    }

    private func drawBoard(_ id: String, in size: CGSize) {
        let zero = id.hasPrefix("rpi-zero")
        let pi = id.hasPrefix("rpi-")
        let jetson = id.hasPrefix("jetson")
        let narrow = ["arduino-nano", "arduino-micro", "arduino-pro-mini", "stm32", "telosb", "pico"].contains(id)
        let large = ["arduino-mega-2560", "arduino-due"].contains(id)
        let small = ["ssd1306", "mpu6050", "dht11", "pir", "bme280"].contains(id)
        let wireless = ["esp32", "esp8266", "wemos"].contains(id)
        let w: CGFloat = small ? 123 : (large ? 229 : 186)
        let h: CGFloat = narrow || zero ? 75 : (wireless || large || id == "hc-sr04" ? 110 : 130)
        ctx.saveGState()
        defer { ctx.restoreGState() }
        place(w, h, in: size)

        var pcb = 0x057F91
        if large || narrow { pcb = 0x08639F }
        if small || id == "hc-sr04" { pcb = 0x174FAB }
        if id == "bme280" { pcb = 0x733F96 }
        if pi || jetson || id == "telosb" || id == "pico" { pcb = 0x24814A }
        if wireless || id.contains("shield") { pcb = id == "wemos" ? 0x1366B0 : 0x252932 }
        rect(0, 2, w, h, 0x0C3432, 7)
        rect(0, 0, w, h, pcb, 7)
        // Etched traces, plated holes, resistors and pads.
        ctx.setLineWidth(0.7)
        ctx.setStrokeColor(CGColor(gray: 0.81, alpha: 0.21))
        for i in 0..<15 {
            let y = h * CGFloat(i + 2) / 19
            let x = CGFloat(10 + (i * 29) % 61)
            ctx.move(to: CGPoint(x: 6, y: y))
            ctx.addLine(to: CGPoint(x: x, y: y))
            ctx.addLine(to: CGPoint(x: x + 8, y: y - 8))
            ctx.addLine(to: CGPoint(x: w - 4, y: y - 8))
            ctx.strokePath()
        }
        for x in [CGFloat(8), w - 8] {
            for y in [CGFloat(8), h - 8] {
                dot(x, y, 5, pi ? gold : silver)
                dot(x, y, 3.35, 0x15181A)
            }
        }
        for i in 0..<58 {
            let x = CGFloat(12 + (i * 47) % Int(w - 25))
            let y = CGFloat(15 + (i * 37) % Int(h - 31))
            rect(x, y, 6, 2.3, silver, 0)
            rect(x + 1.2, y, 3.6, 2.3, i % 3 == 0 ? gold : chip, 0)
        }
        if pi {
            let bare = zero && id != "rpi-zero-wh"
            header(21, 7, 20, 5.8, holes: bare)
            header(21, 13, 20, 5.8, holes: bare)
            ic(63, zero ? 26 : 43, zero ? 27 : 36, zero ? 23 : 35)
            if zero {
                socket(19, 58, 30, 20)
                for x: CGFloat in [114, 148] { socket(x, 61, 21, 16) }
                socket(-2, 24, 26, 30)
                let name = ["rpi-zero-w": "Zero W", "rpi-zero-wh": "Zero WH", "rpi-zero-2-w": "Zero 2 W"][id] ?? "Pi Zero"
                rect(106, 27, 62, 18, pcb)
                printName(name, 111, 41, 11)
            } else {
                for y: CGFloat in [8, 49, 90] {
                    if !id.contains("-a-plus") || y == 49 { socket(149, y, 41, 32) }
                }
                socket(14, 112, 21, 21)
                socket(46, 108, 30, 25)
                if ["rpi-4-b", "rpi-5"].contains(id) { socket(84, 108, 30, 25) }
                socket(9, 37, 32, 29)
                ic(113, 58, 21, 20)
                let model = id.dropFirst(4).replacingOccurrences(of: "-plus", with: "+")
                    .replacingOccurrences(of: "-", with: "").uppercased()
                rect(42, 21, 98, 16, pcb)
                printName("Raspberry Pi " + model, 47, 33, 10)
                rect(7, 78, 35, 7, silver)
                rect(116, 94, 9, 29, dark)
            }
        } else if jetson {
            header(27, 9, 20, 6)
            rect(16, 24, 111, 78, dark, 4)
            for i in 0..<13 { rect(20 + CGFloat(i) * 8, 27, 4, 71, 0x52565B) }
            for y: CGFloat in [6, 47, 88] { socket(148, y, 42, 34) }
            printName(id == "jetson-nano" ? "JETSON NANO" : "JETSON TX2", 24, 119, 11)
        } else if wireless {
            header(18, 7, 18, 8.8, holes: true)
            header(18, h - 7, 18, 8.8, holes: true)
            socket(-5, 39, 26, 30)
            ic(36, 40, 23, 27)
            rect(76, 21, 104, 68, 0x0C1117)
            socket(79, 23, 74, 62)
            printName(id == "esp32" ? "ESP32" : "ESP8266", 89, 57, 12, 0x333E47)
            for i in 0..<5 {
                let y = 29 + CGFloat(i) * 11
                rect(157, y, 18, 2, gold)
                rect(i % 2 == 0 ? 173 : 157, y, 2, 12, gold)
            }
            for y: CGFloat in [19, 75] { rect(7, y, 20, 16, silver); dot(17, y + 8, 6, dark) }
        } else if narrow {
            let count = ["arduino-nano": 15, "arduino-micro": 17, "arduino-pro-mini": 12, "stm32": 20, "pico": 20][id] ?? 19
            header(18, 7, count, 150 / CGFloat(count - 1), holes: true)
            header(18, h - 7, count, 150 / CGFloat(count - 1), holes: true)
            if id != "arduino-pro-mini" { socket(-5, 21, 36, 34) }
            ic(81, 22, 33, 31)
            socket(45, 32, 20, 14)
            rect(127, 20, 17, 16, silver)
            dot(135, 28, 5, dark)
            let name = ["arduino-nano": "NANO", "arduino-micro": "MICRO", "arduino-pro-mini": "MINI",
                        "stm32": "STM32", "telosb": "TelosB", "pico": "PICO"][id] ?? "MCU"
            rect(123, 42, 46, 15, pcb)
            printName(name, 126, 55, 10)
        } else if small {
            let count = ["dht11": 3, "mpu6050": 8, "bme280": 6, "pir": 3][id] ?? 4
            header(w / 2 - CGFloat(count - 1) * 5, 121, count, 10, holes: true)
            if id == "ssd1306" {
                rect(5, 15, 113, 96, 0x090C13, 3)
                rect(13, 28, 97, 61, 0x142538)
                printName("23.4 °C", 21, 68, 23, 0x8BE3FF)
                rect(40, 100, 40, 13, 0xA25C32)
            } else if id == "dht11" {
                rect(19, 8, 85, 102, 0x30AEDE, 4)
                for x in 0..<4 { for y in 0..<7 {
                    rect(25 + CGFloat(x) * 19, 14 + CGFloat(y) * 13, 16, 9, 0x085693, 1)
                } }
            } else if id == "pir" {
                dot(62, 58, 52, 0xC2C6C9)
                dot(59, 54, 46, 0xDFE4E7)
                dot(51, 43, 30, 0xF9FAFB)
            } else {
                ic(36, 38, 49, 48)
                if id == "bme280" { socket(39, 42, 43, 39); dot(68, 53, 3, dark) }
                printName(id == "bme280" ? "BME280" : "GY-521", 31, 23, 14)
            }
        } else if id == "hc-sr04" {
            for x: CGFloat in [46, 140] {
                dot(x, 55, 40, silver)
                dot(x, 55, 33, 0x707780)
                dot(x, 55, 29, dark)
                dot(x, 55, 20, 0x383D45)
            }
            printName("HC-SR04", 67, 14, 10)
        } else {
            header(34, 8, 10)
            header(119, 8, 8)
            header(53, h - 8, 8)
            let count = id == "arduino-due" ? 12 : (large ? 16 : 6)
            header(125, h - 8, count, large ? 5 : 8)
            socket(-5, 25, 39, 30)
            rect(-3, h - 41, 36, 23, dark, 4)
            rect(4, h - 37, 27, 4, chip)
            if id.contains("shield") {
                if id.contains("camera") {
                    rect(61, 34, 68, 66, dark, 5)
                    dot(95, 66, 28, 0x3C424A)
                    dot(95, 66, 21, dark)
                    dot(95, 66, 13, 0x1D354D)
                    dot(91, 61, 5, 0x477490)
                } else { socket(62, 31, 84, 68); printName("WiFi", 81, 70, 17, chip) }
            } else {
                for x: CGFloat in [47, 62] { dot(x, h - 30, 7, silver); dot(x, h - 30, 5, 0xBFC6C7) }
                ic(44, 42, 19, 20)
                if id == "arduino-uno" {
                    ic(76, 74, 94, 22)
                    rect(72, 28, 93, 31, pcb)
                    printName("ARDUINO", 72, 48, 11)
                    printName("UNO", 128, 49, 15)
                } else {
                    ic(88, 45, 43, 37)
                    let name = id.replacingOccurrences(of: "arduino-", with: "").uppercased()
                    rect(77, 18, 90, 18, pcb)
                    printName(name, 78, 32, 12)
                    if large { for x in [w - 9, w - 17] {
                        for y in 0..<12 { dot(x, 15 + CGFloat(y) * 7.2, 3.4, dark) }
                    } }
                }
                rect(14, 7, 14, 12, silver)
                dot(21, 13, 4, 0xEC5B47)
            }
        }
    }
}
