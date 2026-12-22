import Foundation

/// What each pin on a supported controller can do. Pins use one spelling, such as "D7" or "GPIO21".
struct Controller {
    let name: String
    /// Voltage of a high signal. Boards at 3.3 V can be damaged by 5 V on a pin.
    let logic: Double
    let digital: Set<String>
    let analog: Set<String>
    let pwm: Set<String>
    var inputOnly: Set<String> = []
    /// Pins to avoid, with the reason.
    var avoid: [String: String] = [:]
    let sda: String
    let scl: String
    private let prefix: String
    private var extra: [String: String] = [:]

    static let ids = ["arduino-uno", "arduino-nano", "arduino-leonardo", "arduino-mega-2560", "esp32", "esp8266", "wemos"]

    static func find(_ id: String?) -> Controller? {
        guard let id else { return nil }
        let serial = ["D0": "it's used for uploading code", "D1": "it's used for uploading code"]
        func d(_ range: ClosedRange<Int>) -> Set<String> { Set(range.map { "D\($0)" }) }
        func a(_ range: ClosedRange<Int>) -> Set<String> { Set(range.map { "A\($0)" }) }
        switch id {
        case "arduino-uno":
            return Controller(name: "Arduino Uno", logic: 5, digital: d(0...13).union(a(0...5)), analog: a(0...5),
                              pwm: ["D3", "D5", "D6", "D9", "D10", "D11"], avoid: serial, sda: "A4", scl: "A5", prefix: "D")
        case "arduino-nano":
            return Controller(name: "Arduino Nano", logic: 5, digital: d(0...13).union(a(0...5)), analog: a(0...7),
                              pwm: ["D3", "D5", "D6", "D9", "D10", "D11"], avoid: serial, sda: "A4", scl: "A5", prefix: "D")
        case "arduino-leonardo":
            return Controller(name: "Arduino Leonardo", logic: 5, digital: d(0...13).union(a(0...5)), analog: a(0...5),
                              pwm: ["D3", "D5", "D6", "D9", "D10", "D11", "D13"], sda: "D2", scl: "D3", prefix: "D")
        case "arduino-mega-2560":
            return Controller(name: "Arduino Mega 2560", logic: 5, digital: d(0...53).union(a(0...15)), analog: a(0...15),
                              pwm: d(2...13).union(d(44...46)), avoid: serial, sda: "D20", scl: "D21", prefix: "D")
        case "esp32":
            let pins = Set([0, 2, 4, 5, 12, 13, 14, 15, 16, 17, 18, 19, 21, 22, 23, 25, 26, 27, 32, 33].map { "GPIO\($0)" })
            let inputs: Set = ["GPIO34", "GPIO35", "GPIO36", "GPIO39"]
            let boot = "it affects how the board starts"
            return Controller(name: "ESP32", logic: 3.3, digital: pins.union(inputs),
                              analog: Set([0, 2, 4, 12, 13, 14, 15, 25, 26, 27, 32, 33, 34, 35, 36, 39].map { "GPIO\($0)" }),
                              pwm: pins, inputOnly: inputs,
                              avoid: ["GPIO0": boot, "GPIO2": boot, "GPIO12": boot, "GPIO15": boot],
                              sda: "GPIO21", scl: "GPIO22", prefix: "GPIO", extra: ["VP": "GPIO36", "VN": "GPIO39"])
        case "esp8266", "wemos":
            let gpio = [16: "D0", 5: "D1", 4: "D2", 0: "D3", 2: "D4", 14: "D5", 12: "D6", 13: "D7", 15: "D8"]
            let boot = "it affects how the board starts"
            return Controller(name: id == "wemos" ? "Wemos D1 mini" : "ESP8266 NodeMCU", logic: 3.3,
                              digital: d(0...8), analog: ["A0"], pwm: d(1...8),
                              avoid: ["D3": boot, "D4": boot, "D8": boot], sda: "D2", scl: "D1", prefix: "D",
                              extra: Dictionary(uniqueKeysWithValues: gpio.map { ("GPIO\($0.key)", $0.value) }))
        default:
            return nil
        }
    }

    /// Supply pins and the voltage they provide. VIN depends on how the board is powered.
    static let supplies: [String: Double] = ["5V": 5, "3.3V": 3.3, "VIN": 5]

    /// One spelling for each pin, or nil if the board has no such pin.
    func pin(_ raw: String) -> String? {
        var key = raw.uppercased().filter { !$0.isWhitespace && $0 != "~" }
        if key.hasPrefix("GND") || key == "G" { return "GND" }
        if ["5V", "+5V", "VU", "VBUS"].contains(key) { return "5V" }
        if ["3.3V", "3V3", "3V", "+3.3V"].contains(key) { return "3.3V" }
        if key == "VIN" { return "VIN" }
        if key == "SDA" { return sda }
        if key == "SCL" { return scl }
        if let known = extra[key] { return known }
        for start in ["GPIO", "PIN", "IO"] where key.hasPrefix(start) { key.removeFirst(start.count); break }
        if prefix == "GPIO", key.hasPrefix("D") || key.hasPrefix("G") { key.removeFirst() }
        if let number = Int(key) { key = "\(prefix)\(number)" }
        return digital.contains(key) || analog.contains(key) ? key : nil
    }
}

/// Electrical limits of catalog modules, used to check wiring before anyone builds it.
struct ModuleRule {
    /// Supply voltages the common version accepts. Nil means it isn't powered from a board pin.
    var supply: ClosedRange<Double>?
    /// Signals the module sends to the controller.
    var outputs: Set<String> = []
    var analog: Set<String> = []
    var pwm: Set<String> = []
    /// Outputs stay at about 3.3 V even when the module runs from 5 V.
    var gentle = false
    var caution: String?
    /// Draws so little that a digital pin can switch it on for each reading.
    var pinPowered = false

    static let all: [String: ModuleRule] = {
        let both = 3.3...5.0, five = 5.0...5.5, three = 3.0...3.6
        let variants = "Some versions accept 3.3 V only, so check yours before using 5 V."
        return [
            "dht11": .init(supply: both, outputs: ["DATA"]),
            "bme280": .init(supply: both, gentle: true, caution: variants),
            "accelerometer": .init(supply: both, gentle: true, caution: variants),
            "mpu6050": .init(supply: both, gentle: true),
            "ssd1306": .init(supply: both, gentle: true),
            "hc-sr04": .init(supply: five, outputs: ["ECHO"]),
            "pir": .init(supply: 5.0...12, outputs: ["OUT"], gentle: true),
            "gas-sensor": .init(supply: five, outputs: ["AO", "DO"], analog: ["AO"]),
            "hall-sensor": .init(supply: 4.5...24, outputs: ["S", "DO", "AO"], analog: ["AO"]),
            "ir-sensor": .init(supply: both, outputs: ["OUT"]),
            "ldr": .init(supply: both, outputs: ["AO", "DO"], analog: ["AO"], pinPowered: true),
            "rain-sensor": .init(supply: both, outputs: ["AO", "DO"], analog: ["AO"], pinPowered: true),
            "soil-moisture": .init(supply: both, outputs: ["AO", "DO"], analog: ["AO"], pinPowered: true),
            "water-sensor": .init(supply: both, outputs: ["S"], analog: ["S"], pinPowered: true),
            "reed-switch": .init(supply: both, outputs: ["DO", "S"]),
            "sound-sensor": .init(supply: both, outputs: ["OUT", "DO", "AO"], analog: ["AO"]),
            "tcrt5000": .init(supply: both, outputs: ["AO", "DO"], analog: ["AO"]),
            "touch-sensor": .init(supply: both, outputs: ["SIG", "I/O"]),
            "lcd": .init(supply: five),
            "joystick": .init(supply: both, outputs: ["VRX", "VRY", "SW"], analog: ["VRX", "VRY"]),
            "rotary-encoder": .init(supply: both, outputs: ["CLK", "DT", "SW"]),
            "motor-driver": .init(pwm: ["ENA", "ENB"]),
            "stepper-driver": .init(supply: 5.0...12),
            "relay": .init(supply: five),
            "servo": .init(supply: 4.8...6),
            "bluetooth": .init(supply: five, outputs: ["TXD", "STATE"], gentle: true),
            "gsm": .init(supply: 3.4...4.4, outputs: ["TXD"], gentle: true),
            "nrf24l01": .init(supply: three, outputs: ["MISO", "IRQ"], gentle: true),
            "rc522": .init(supply: three, outputs: ["MISO", "IRQ"], gentle: true),
            "esp-01": .init(supply: three, outputs: ["TX"], gentle: true)
        ]
    }()
}

enum PinRole: Equatable { case power, ground, signal }

extension Board {
    /// Every connection name in the catalog's pin list, with "A or B", lists and ranges spelled out.
    var pinNames: Set<String> {
        var names = Set<String>()
        for pin in pins ?? [] {
            let entries = pin.name.replacingOccurrences(of: " or ", with: ",").split(separator: ",")
            for entry in entries.map({ Self.pinKey(String($0)) }) {
                let ends = entry.components(separatedBy: "TO")
                let first = ends.first.map { ($0.filter { !$0.isNumber }, Int($0.filter(\.isNumber))) }
                let last = ends.last.map { ($0.filter { !$0.isNumber }, Int($0.filter(\.isNumber))) }
                if ends.count == 2, let first, let last, first.0 == last.0, let low = first.1, let high = last.1, low < high {
                    for number in low...high { names.insert("\(first.0)\(number)") }
                } else {
                    names.insert(entry)
                }
            }
        }
        return names
    }

    static func pinKey(_ raw: String) -> String {
        raw.uppercased().filter { !$0.isWhitespace }
            .replacingOccurrences(of: "−", with: "-").replacingOccurrences(of: "–", with: "-")
    }

    static func role(ofPin raw: String) -> PinRole {
        switch pinKey(raw) {
        case "GND", "-", "G", "VSS", "BROWN", "BLACK", "K": .ground
        case "VCC", "VIN", "VDD", "+", "5V", "+5V", "3.3V", "3V3", "RED", "12V", "VS", "A": .power
        default: .signal
        }
    }
}

/// Finds wiring mistakes that could damage a part or stop a project from working.
struct WiringCheck: Equatable {
    struct Issue: Equatable, Identifiable {
        enum Level { case stop, caution }
        let level: Level
        let text: String
        let wire: Int?
        var id: String { text }
    }

    /// False when the app has no pin data for the controller.
    let isSupported: Bool
    let issues: [Issue]
    var stops: [Issue] { issues.filter { $0.level == .stop } }
    var cautions: [Issue] { issues.filter { $0.level == .caution } }

    init(_ project: Project, catalog: Catalog) {
        guard let part = project.controllerPart, let board = Controller.find(part.board) else {
            isSupported = false
            issues = []
            return
        }
        isSupported = true
        var found = [Issue]()
        func report(_ level: Issue.Level, _ text: String, _ wire: Int? = nil) {
            if !found.contains(where: { $0.text == text }) { found.append(Issue(level: level, text: text, wire: wire)) }
        }

        struct Link { let index: Int; let ref: String; let pin: String; let boardPin: String }
        var links = [Link]()
        for (index, wire) in project.wires.enumerated() {
            let ends = [(wire.part, wire.pin), (wire.to, wire.toPin)]
            guard ends.allSatisfy({ project.part($0.0) != nil }) else {
                report(.stop, "A wire goes to “\(project.part(wire.part) == nil ? wire.part : wire.to)”, which isn't in the parts list.", index)
                continue
            }
            // Check module pin names against the catalog.
            for (ref, pin) in ends where ref != project.controller {
                guard let part = project.part(ref), let id = part.board, let known = catalog[id]?.pinNames, !known.isEmpty,
                      Board.role(ofPin: pin) == .signal, !known.contains(Board.pinKey(pin)) else { continue }
                report(.caution, "Look for the label on your \(part.name). This app doesn't know a pin called \(pin).", index)
            }
            let roles = ends.map { Board.role(ofPin: $0.1) }
            if roles.contains(.power), roles.contains(.ground) {
                report(.stop, "\(wire.pin) and \(wire.toPin) must not be joined. That would be a short circuit.", index)
            }
            guard let own = ends.firstIndex(where: { $0.0 == project.controller }) else { continue }
            let other = ends[1 - own]
            guard let pin = board.pin(ends[own].1) else {
                report(.stop, "The \(board.name) has no pin called \(ends[own].1).", index)
                continue
            }
            links.append(Link(index: index, ref: other.0, pin: Board.pinKey(other.1), boardPin: pin))
        }

        // One signal per pin, except on shared buses.
        func bus(_ link: Link) -> String? {
            let isReader = project.part(link.ref)?.board == "rc522"
            if ["SDA", "SCL"].contains(link.pin), !isReader { return link.pin }
            return ["SCK", "MOSI", "MISO"].contains(link.pin) ? link.pin : nil
        }
        for (pin, users) in Dictionary(grouping: links.filter { board.digital.union(board.analog).contains($0.boardPin) }, by: \.boardPin)
            where users.count > 1 {
            let buses = users.map(bus)
            if buses.contains(nil) || Set(buses).count > 1 {
                report(.stop, "Pin \(pin) is used \(users.count) times. Each signal needs its own pin.", users.map(\.index).max())
            }
        }

        for link in links {
            guard let part = project.part(link.ref) else { continue }
            let rule = part.board.flatMap { ModuleRule.all[$0] }
            let isSupply = Controller.supplies[link.boardPin] != nil
            let isGround = link.boardPin == "GND"
            let role = Board.role(ofPin: link.pin)

            if part.board == "stepper-motor", !isSupply, !isGround {
                report(.stop, "Connect the \(part.name) to a driver board, not to a board pin.", link.index)
            }
            if role == .power, let supply = rule?.supply {
                if let volts = Controller.supplies[link.boardPin] {
                    if volts > supply.upperBound + 0.2 {
                        report(.stop, "The \(part.name) can be damaged by \(link.boardPin). It needs \(Self.volts(supply)).", link.index)
                    } else if volts < supply.lowerBound - 0.2 {
                        report(.stop, "\(link.boardPin) is too low for the \(part.name). It needs \(Self.volts(supply)).", link.index)
                    } else if volts > 3.6, let caution = rule?.caution {
                        report(.caution, "\(part.name): \(caution)", link.index)
                    }
                } else if !isGround, rule?.pinPowered != true {
                    report(.stop, "Power the \(part.name) from a supply pin, not from \(link.boardPin).", link.index)
                }
                continue
            }
            guard role == .signal, !isGround, !isSupply else { continue }

            if let reason = board.avoid[link.boardPin] {
                report(.caution, "Try another pin instead of \(link.boardPin), because \(reason).", link.index)
            }
            let isOutput = rule?.outputs.contains(link.pin) == true
            if let rule {
                if rule.analog.contains(link.pin), !board.analog.contains(link.boardPin) {
                    report(.stop, "\(link.pin) on the \(part.name) needs an analog pin. \(link.boardPin) isn't one.", link.index)
                }
                if rule.pwm.contains(link.pin), !board.pwm.contains(link.boardPin) {
                    report(.caution, "\(link.boardPin) can't control speed. Use a PWM pin for \(link.pin).", link.index)
                }
                if !isOutput, part.board != "keypad", board.inputOnly.contains(link.boardPin) {
                    report(.stop, "\(link.boardPin) can only read signals, so it can't control the \(part.name).", link.index)
                }
                if board.logic < 4, isOutput, !rule.gentle {
                    let supply = links.first { $0.ref == link.ref && Board.role(ofPin: $0.pin) == .power }?.boardPin
                    if supply == "5V" || supply == "VIN" {
                        report(.stop, "\(link.pin) on the \(part.name) can send 5 V, but the \(board.name) accepts 3.3 V. Add a voltage divider or power the part from 3.3 V if it allows that.", link.index)
                    }
                }
            } else if board.analog.contains(link.boardPin), !board.digital.contains(link.boardPin), part.board != nil {
                report(.caution, "\(link.boardPin) can only read analog signals.", link.index)
            }
            if board.logic > 4, part.board == "bluetooth", link.pin == "RXD" {
                report(.caution, "RXD on the \(part.name) expects 3.3 V. Add a voltage divider on this wire.", link.index)
            }
        }

        // Every powered module needs both power and ground.
        for part in project.parts where part.ref != project.controller {
            guard let id = part.board, let rule = ModuleRule.all[id] else { continue }
            let pins = project.wires.flatMap { wire in
                (wire.part == part.ref ? [wire.pin] : []) + (wire.to == part.ref ? [wire.toPin] : [])
            }
            if pins.isEmpty { report(.stop, "The \(part.name) isn't connected to anything."); continue }
            if !pins.contains(where: { Board.role(ofPin: $0) == .ground }) { report(.stop, "The \(part.name) has no ground connection.") }
            if (rule.supply != nil || id == "motor-driver"), !pins.contains(where: { Board.role(ofPin: $0) == .power }) {
                report(.stop, "The \(part.name) has no power connection.")
            }
        }
        let servos = links.filter { project.part($0.ref)?.board == "servo" && Board.role(ofPin: $0.pin) == .power && Controller.supplies[$0.boardPin] != nil }
        if servos.count > 1 { report(.caution, "Power the servos from a separate 5 V supply. Together they can draw more than the board can give.") }
        if project.parts.contains(where: { $0.board == "relay" }) {
            report(.caution, "Use the relay with low voltage only. Mains voltage can kill.")
        }
        issues = found.filter { $0.level == .stop } + found.filter { $0.level == .caution }
    }

    private static func volts(_ range: ClosedRange<Double>) -> String {
        if range == 3.0...3.6 { return "3.3 V" }
        if range == 5.0...5.5 { return "5 V" }
        func text(_ value: Double) -> String { value == value.rounded() ? String(Int(value)) : String(value) }
        return "\(text(range.lowerBound)) to \(text(range.upperBound)) V"
    }
}
