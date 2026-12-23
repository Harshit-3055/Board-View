import Foundation

/// A project turned into files for the free Wokwi simulator, for trying it without any parts.
/// Part types and pin names follow docs.wokwi.com.
struct Simulation: Equatable {
    /// The new project page that matches the board.
    let page: URL
    let diagram: String
    let code: String
    /// Libraries to add, one per line, or empty.
    let libraries: String
    /// Differences from the real project.
    let notes: [String]

    private struct Stand {
        let type: String
        var attributes: [String: String] = [:]
        /// Wokwi's pin for each of the catalog's pins.
        let pins: [String: String]
        var note: String?
    }

    private struct Host {
        let type: String
        let page: String
        let pin: (String) -> String?
    }

    init?(_ project: Project) {
        guard let part = project.controllerPart, let id = part.board, let board = Controller.find(id), let host = Self.host(id) else { return nil }
        var placed: [[String: Any]] = [["id": "board", "type": host.type, "left": 0, "top": 0, "attrs": [String: String]()]]
        var stands = [project.controller: ("board", Stand(type: host.type, pins: [:]))]
        var notes = [String](), left = [String]()
        for part in project.parts where part.ref != project.controller {
            guard let stand = Self.stand(for: part) else {
                // Wires and breadboards aren't needed in a simulator.
                if !["breadboard", "jumper-wires"].contains(part.board), project.wires.contains(where: { $0.part == part.ref || $0.to == part.ref }) { left.append(part.name) }
                continue
            }
            let index = placed.count - 1, name = "part\(placed.count)"
            placed.append(["id": name, "type": stand.type, "left": 380 + index % 2 * 220, "top": index / 2 * 170 - 60, "attrs": stand.attributes])
            stands[part.ref] = (name, stand)
            if let note = stand.note { notes.append("\(part.name): \(note)") }
        }
        guard placed.count > 1 else { return nil }

        func end(_ ref: String, _ pin: String) -> String? {
            guard let (name, stand) = stands[ref] else { return nil }
            if ref == project.controller { return board.pin(pin).flatMap(host.pin).map { "\(name):\($0)" } }
            return stand.pins[Board.pinKey(pin)].map { "\(name):\($0)" }
        }
        var connections = [[Any]](), signals = 0
        for wire in project.wires {
            guard let a = end(wire.part, wire.pin), let b = end(wire.to, wire.toPin) else { continue }
            let roles = [Board.role(ofPin: wire.pin), Board.role(ofPin: wire.toPin)]
            let color: String
            if roles.contains(.ground) { color = "black" } else if roles.contains(.power) { color = "red" } else {
                color = ["gold", "blue", "green", "purple", "orange"][signals % 5]
                signals += 1
            }
            connections.append([a, b, color, [String]()])
        }

        var program = project.code
        // Wokwi has the DHT22 only. It works the same way but sends its readings in another format.
        if project.parts.contains(where: { $0.board == "dht11" }) {
            program = program.replacingOccurrences(of: #"\bDHT11\b"#, with: "DHT22", options: .regularExpression)
        }
        if Sketch(project.code, language: board.language).usesWiFi {
            notes.append("Wi-Fi: use the network name Wokwi-GUEST with an empty password. Opening the board's own web page needs Wokwi's Private Gateway.")
        }
        if !left.isEmpty { notes.append("Not in the simulator: \(left.formatted(.list(type: .and))).") }

        let file: [String: Any] = ["version": 1, "author": "Board View", "editor": "wokwi", "parts": placed, "connections": connections]
        guard let data = try? JSONSerialization.data(withJSONObject: file, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]),
              let page = URL(string: "https://wokwi.com/projects/new/\(host.page)") else { return nil }
        self.page = page
        diagram = String(decoding: data, as: UTF8.self)
        code = program
        // The Library Manager's names don't include "by Adafruit".
        libraries = board.language == .arduino ? project.libraries.map { $0.replacingOccurrences(of: #"\s+by\s+.*$"#, with: "", options: .regularExpression) }.joined(separator: "\n") : ""
        self.notes = notes
    }

    /// Boards the simulator has, and how it spells their pins.
    private static func host(_ id: String) -> Host? {
        func arduino(_ type: String, _ page: String) -> Host {
            Host(type: type, page: page) { pin in
                switch pin {
                case "GND": "GND.1"
                case "ICSP": nil
                default: pin.hasPrefix("D") ? String(pin.dropFirst()) : pin
                }
            }
        }
        switch id {
        case "arduino-uno": return arduino("wokwi-arduino-uno", "arduino-uno")
        case "arduino-nano": return arduino("wokwi-arduino-nano", "arduino-nano")
        case "arduino-mega-2560": return arduino("wokwi-arduino-mega", "arduino-mega")
        case "esp32":
            return Host(type: "board-esp32-devkit-c-v4", page: "esp32") { pin in
                ["GND": "GND.1", "3.3V": "3V3", "5V": "5V", "VIN": "5V", "GPIO36": "VP", "GPIO39": "VN"][pin] ?? String(pin.dropFirst(4))
            }
        case "pico":
            return Host(type: "wokwi-pi-pico", page: "micropython-pi-pico") { ["GND": "GND.1", "3.3V": "3V3", "5V": "VBUS", "VIN": "VSYS"][$0] ?? $0 }
        default: return nil
        }
    }

    private static func stand(for part: Project.Part) -> Stand? {
        let supply = ["VCC": "VCC", "GND": "GND"]
        /// A knob for sensors that send a level, and a switch for sensors that send on or off.
        func knob(_ pin: String) -> Stand {
            Stand(type: "wokwi-potentiometer", attributes: ["value": "512"], pins: ["VCC": "VCC", "+": "VCC", "GND": "GND", "-": "GND", pin: "SIG"], note: "a knob stands in for this sensor.")
        }
        func toggle(_ pins: [String]) -> Stand {
            Stand(type: "wokwi-slide-switch", pins: pins.reduce(into: ["VCC": "3", "+": "3", "GND": "1", "-": "1"]) { $0[$1] = "2" }, note: "a switch stands in for this sensor.")
        }
        switch part.board {
        case "hc-sr04": return Stand(type: "wokwi-hc-sr04", attributes: ["distance": "50"], pins: supply.merging(["TRIG": "TRIG", "ECHO": "ECHO"]) { $1 })
        case "dht11": return Stand(type: "wokwi-dht22", pins: supply.merging(["DATA": "SDA"]) { $1 }, note: "the simulator uses a DHT22, so the copied code does too.")
        case "ssd1306": return Stand(type: "board-ssd1306", pins: supply.merging(["SDA": "SDA", "SCL": "SCL"]) { $1 })
        case "mpu6050": return Stand(type: "wokwi-mpu6050", pins: supply.merging(["SDA": "SDA", "SCL": "SCL", "AD0": "AD0", "INT": "INT"]) { $1 })
        case "lcd" where part.name.localizedCaseInsensitiveContains("full"): return nil
        case "lcd": return Stand(type: "wokwi-lcd1602", attributes: ["pins": "i2c"], pins: supply.merging(["VDD": "VCC", "VSS": "GND", "SDA": "SDA", "SCL": "SCL"]) { $1 })
        case "servo": return Stand(type: "wokwi-servo", pins: ["RED": "V+", "BROWN": "GND", "BLACK": "GND", "ORANGE": "PWM", "YELLOW": "PWM", "WHITE": "PWM"])
        case "pir": return Stand(type: "wokwi-pir-motion-sensor", pins: supply.merging(["OUT": "OUT"]) { $1 })
        case "ldr": return Stand(type: "wokwi-photoresistor-sensor", pins: supply.merging(["AO": "AO", "DO": "DO"]) { $1 })
        case "gas-sensor": return Stand(type: "wokwi-gas-sensor", pins: supply.merging(["AO": "AOUT", "DO": "DOUT"]) { $1 })
        case "piezo-buzzer": return Stand(type: "wokwi-buzzer", pins: ["+": "2", "S": "2", "-": "1", "GND": "1"])
        case "joystick": return Stand(type: "wokwi-analog-joystick", pins: ["+5V": "VCC", "VCC": "VCC", "GND": "GND", "VRX": "HORZ", "VRY": "VERT", "SW": "SEL"])
        case "keypad":
            return Stand(type: "wokwi-membrane-keypad", pins: ["1": "R1", "2": "R2", "3": "R3", "4": "R4", "5": "C1", "6": "C2", "7": "C3", "8": "C4"])
        case "rotary-encoder": return Stand(type: "wokwi-ky-040", pins: ["CLK": "CLK", "DT": "DT", "SW": "SW", "+": "VCC", "VCC": "VCC", "GND": "GND"])
        case "relay": return Stand(type: "wokwi-relay-module", pins: supply.merging(["IN": "IN", "COM": "COM", "NO": "NO", "NC": "NC"]) { $1 })
        case "rc522":
            return Stand(type: "board-mfrc522", pins: Dictionary(uniqueKeysWithValues: ["3.3V", "GND", "SDA", "SCK", "MOSI", "MISO", "RST", "IRQ"].map { ($0, $0) }))
        case "led":
            let color = ["red", "green", "blue", "yellow", "white", "orange"].first { part.name.localizedCaseInsensitiveContains($0) }
            return Stand(type: "wokwi-led", attributes: ["color": color ?? "red"],
                         pins: ["LONGLEG": "A", "ANODE": "A", "+": "A", "A": "A", "SHORTLEG": "C", "CATHODE": "C", "-": "C", "K": "C"])
        case "resistor":
            return Stand(type: "wokwi-resistor", attributes: ["value": ohms(part.name)], pins: ["EITHEREND": "1", "END1": "1", "OTHEREND": "2", "END2": "2"])
        case "push-button": return Stand(type: "wokwi-pushbutton", pins: ["LEG1": "1.l", "LEG2": "2.r"])
        case "potentiometer": return Stand(type: "wokwi-potentiometer", attributes: ["value": "512"], pins: supply.merging(["WIPER": "SIG"]) { $1 })
        case "soil-moisture", "rain-sensor": return knob("AO")
        case "water-sensor": return knob("S")
        case "sound-sensor": return toggle(["OUT", "DO"])
        case "ir-sensor": return toggle(["OUT"])
        case "tcrt5000": return toggle(["DO"])
        case "touch-sensor": return toggle(["SIG", "I/O"])
        case "reed-switch", "hall-sensor": return toggle(["DO", "S"])
        default: return nil
        }
    }

    /// The value in a name such as "4.7 kΩ resistor", in ohms.
    static func ohms(_ name: String) -> String {
        guard let range = name.range(of: #"\d+(?:\.\d+)?\s*[kKM]?"#, options: .regularExpression) else { return "220" }
        let text = name[range], number = Double(text.filter { $0.isNumber || $0 == "." }) ?? 220
        let scale = text.lowercased().hasSuffix("k") ? 1000.0 : text.hasSuffix("M") ? 1_000_000 : 1
        return String(Int(number * scale))
    }
}
