import Foundation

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
    /// Signals it can't work without. One pin from each group is enough.
    var needs: [[String]] = []
    /// I²C addresses it can use, the usual one first.
    var addresses: [String] = []
    /// False for parts without their own ground pin, such as a push button.
    var hasGround = true

    static let all: [String: ModuleRule] = {
        let both = 3.3...5.0, five = 5.0...5.5, three = 3.0...3.6
        let i2c = [["SDA"], ["SCL"]], spi = [["SCK"], ["MOSI"], ["MISO"]], reading = [["AO", "DO"]]
        let variants = "Some versions accept 3.3 V only, so check yours before using 5 V."
        return [
            "dht11": .init(supply: both, outputs: ["DATA"], needs: [["DATA"]]),
            "bme280": .init(supply: both, gentle: true, caution: variants, needs: i2c, addresses: ["0x76", "0x77"]),
            "accelerometer": .init(supply: both, gentle: true, caution: variants, needs: i2c, addresses: ["0x53", "0x1D"]),
            "mpu6050": .init(supply: both, gentle: true, needs: i2c, addresses: ["0x68", "0x69"]),
            "ssd1306": .init(supply: both, gentle: true, needs: i2c, addresses: ["0x3C", "0x3D"]),
            "hc-sr04": .init(supply: five, outputs: ["ECHO"], needs: [["TRIG"], ["ECHO"]]),
            "pir": .init(supply: 5.0...12, outputs: ["OUT"], gentle: true, needs: [["OUT"]]),
            "gas-sensor": .init(supply: five, outputs: ["AO", "DO"], analog: ["AO"], needs: reading),
            "hall-sensor": .init(supply: 4.5...24, outputs: ["S", "DO", "AO"], analog: ["AO"], needs: [["S", "DO", "AO"]]),
            "ir-sensor": .init(supply: both, outputs: ["OUT"], needs: [["OUT"]]),
            "ldr": .init(supply: both, outputs: ["AO", "DO"], analog: ["AO"], pinPowered: true, needs: reading),
            "rain-sensor": .init(supply: both, outputs: ["AO", "DO"], analog: ["AO"], pinPowered: true, needs: reading),
            "soil-moisture": .init(supply: both, outputs: ["AO", "DO"], analog: ["AO"], pinPowered: true, needs: reading),
            "water-sensor": .init(supply: both, outputs: ["S"], analog: ["S"], pinPowered: true, needs: [["S"]]),
            "reed-switch": .init(supply: both, outputs: ["DO", "S"], needs: [["DO", "S"]]),
            "sound-sensor": .init(supply: both, outputs: ["OUT", "DO", "AO"], analog: ["AO"], needs: [["OUT", "DO", "AO"]]),
            "tcrt5000": .init(supply: both, outputs: ["AO", "DO"], analog: ["AO"], needs: reading),
            "touch-sensor": .init(supply: both, outputs: ["SIG", "I/O"], needs: [["SIG", "I/O"]]),
            "lcd": .init(supply: five, needs: [["SDA", "RS"], ["SCL", "E"]], addresses: ["0x27", "0x3F"]),
            "joystick": .init(supply: both, outputs: ["VRX", "VRY", "SW"], analog: ["VRX", "VRY"], needs: [["VRX", "VRY", "SW"]]),
            "rotary-encoder": .init(supply: both, outputs: ["CLK", "DT", "SW"], needs: [["CLK"], ["DT"]]),
            "motor-driver": .init(pwm: ["ENA", "ENB"], needs: [["IN1", "IN2", "IN3", "IN4"]]),
            "stepper-driver": .init(supply: 5.0...12, needs: [["IN1"], ["IN2"], ["IN3"], ["IN4"]]),
            "relay": .init(supply: five, needs: [["IN"]]),
            "servo": .init(supply: 4.8...6, needs: [["ORANGE", "YELLOW", "WHITE"]]),
            "bluetooth": .init(supply: five, outputs: ["TXD", "STATE"], gentle: true, needs: [["TXD", "RXD"]]),
            "gsm": .init(supply: 3.4...4.4, outputs: ["TXD"], gentle: true, needs: [["TXD"], ["RXD"]]),
            "nrf24l01": .init(supply: three, outputs: ["MISO", "IRQ"], gentle: true, needs: spi + [["CE"], ["CSN"]]),
            "rc522": .init(supply: three, outputs: ["MISO", "IRQ"], gentle: true, needs: spi + [["SDA"]]),
            "esp-01": .init(supply: three, outputs: ["TX"], gentle: true, needs: [["TX"], ["RX"]]),
            "piezo-buzzer": .init(needs: [["+", "S"]]),
            "potentiometer": .init(supply: both, outputs: ["WIPER"], analog: ["WIPER"], needs: [["WIPER"]]),
            "push-button": .init(needs: [["LEG1"], ["LEG2"]], hasGround: false)
        ]
    }()
}

enum PinRole: Equatable { case power, ground, signal }

extension Board {
    /// Every connection name in the catalog's pin list, with "A or B", lists and ranges spelled out.
    var pinNames: Set<String> { Set(pinLabels.keys) }

    /// The same names with the spelling to show, such as "Leg 1".
    var pinLabels: [String: String] {
        var names = [String: String]()
        for pin in pins ?? [] {
            let entries = pin.name.replacingOccurrences(of: " or ", with: ",").split(separator: ",")
            for label in entries.map({ $0.trimmingCharacters(in: .whitespaces) }) {
                let entry = Self.pinKey(label)
                let ends = entry.components(separatedBy: "TO")
                let first = ends.first.map { ($0.filter { !$0.isNumber }, Int($0.filter(\.isNumber))) }
                let last = ends.last.map { ($0.filter { !$0.isNumber }, Int($0.filter(\.isNumber))) }
                if ends.count == 2, let first, let last, first.0 == last.0, let low = first.1, let high = last.1, low < high {
                    for number in low...high { names["\(first.0)\(number)"] = "\(first.0)\(number)" }
                } else {
                    names[entry] = label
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

    /// A wire between the controller and another part.
    private struct Link {
        let index: Int
        let ref: String
        /// The other part's pin as written, and in one spelling.
        let label: String
        let pin: String
        let boardPin: String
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
        let sketch = Sketch(project.code, language: board.language)
        var found = [Issue]()
        func report(_ level: Issue.Level, _ text: String, _ wire: Int? = nil) {
            if !found.contains(where: { $0.text == text }) { found.append(Issue(level: level, text: text, wire: wire)) }
        }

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
            links.append(Link(index: index, ref: other.0, label: other.1, pin: Board.pinKey(other.1), boardPin: pin))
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

            if part.isMotor, !isGround {
                if isSupply {
                    report(.caution, "The \(part.name) can draw more than the \(link.boardPin) pin can give. Use a separate supply and a driver board.", link.index)
                } else {
                    report(.stop, "Connect the \(part.name) to a driver board, not to \(link.boardPin). A pin can't supply enough current.", link.index)
                }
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
            let names = Set(pins.map(Board.pinKey)), known = catalog[id]?.pinLabels ?? [:]
            // With an unfamiliar label, the missing signal may be there under another name.
            if !names.contains(where: { Board.role(ofPin: $0) == .signal && known[$0] == nil }) {
                for group in rule.needs where names.isDisjoint(with: group) {
                    report(.stop, "Nothing is connected to \(group.map { known[$0] ?? $0 }.formatted(.list(type: .or))) on the \(part.name), so it can't work.")
                }
            }
            if rule.hasGround, !pins.contains(where: { Board.role(ofPin: $0) == .ground }) { report(.stop, "The \(part.name) has no ground connection.") }
            if (rule.supply != nil || id == "motor-driver"), !pins.contains(where: { Board.role(ofPin: $0) == .power }) {
                report(.stop, "The \(part.name) has no power connection.")
            }
        }
        Self.checkLights(project, links, report)
        Self.checkAddresses(project, links, sketch, report)
        Self.checkBuses(project, links, board, sketch, report)
        Self.checkCode(project, links, board, sketch, report)

        let servos = links.filter { project.part($0.ref)?.board == "servo" && Board.role(ofPin: $0.pin) == .power && Controller.supplies[$0.boardPin] != nil }
        if servos.count > 1 { report(.caution, "Power the servos from a separate 5 V supply. Together they can draw more than the board can give.") }
        if project.parts.contains(where: { $0.board == "relay" }) {
            report(.caution, "Use the relay with low voltage only. Mains voltage can kill.")
        }
        issues = found.filter { $0.level == .stop } + found.filter { $0.level == .caution }
    }

    private typealias Report = (Issue.Level, String, Int?) -> Void

    /// An LED straight on a pin draws too much current.
    private static func checkLights(_ project: Project, _ links: [Link], _ report: Report) {
        for part in project.parts where part.isLight {
            let neighbors = project.wires.flatMap { $0.part == part.ref ? [$0.to] : $0.to == part.ref ? [$0.part] : [] }
            // Another part in between may limit the current, so only report LEDs wired straight to the board.
            guard neighbors.allSatisfy({ $0 == project.controller }),
                  let link = links.first(where: { $0.ref == part.ref && $0.boardPin != "GND" }) else { continue }
            report(.stop, "Put a resistor of about 220 Ω between the \(part.name) and \(link.boardPin). Without it, the LED or the pin can burn out.", link.index)
        }
    }

    /// Two parts on the same I²C bus need different addresses.
    private static func checkAddresses(_ project: Project, _ links: [Link], _ sketch: Sketch, _ report: Report) {
        guard !project.parts.contains(where: { $0.name.lowercased().contains("multiplexer") || $0.name.uppercased().contains("TCA9548") }) else { return }
        let users = links.filter { $0.pin == "SDA" }.compactMap { link -> (bus: String, part: Project.Part, addresses: [String])? in
            guard let part = project.part(link.ref), let rule = part.board.flatMap({ ModuleRule.all[$0] }), !rule.addresses.isEmpty else { return nil }
            return (link.boardPin, part, rule.addresses)
        }
        for group in Dictionary(grouping: users, by: { "\($0.bus) \($0.addresses[0])" }).values where group.count > 1 {
            let addresses = group[0].addresses, names = group.map(\.part.name).formatted(.list(type: .and))
            if group.count > addresses.count {
                report(.stop, "\(names) can't share one I²C bus. They only have \(addresses.count) addresses between them.", nil)
            } else if addresses.prefix(group.count).allSatisfy(sketch.mentions(address:)) {
                report(.caution, "Set the address on one of these to \(addresses[1]): \(names). They usually start at \(addresses[0]).", nil)
            } else {
                report(.stop, "\(names) both use the I²C address \(addresses[0]). Set one to \(addresses[1]) on the part and in the code.", nil)
            }
        }
    }

    /// I²C and SPI only work on certain pins unless the code moves them.
    private static func checkBuses(_ project: Project, _ links: [Link], _ board: Controller, _ sketch: Sketch, _ report: Report) {
        for link in links where link.boardPin != "GND" && Controller.supplies[link.boardPin] == nil {
            guard let part = project.part(link.ref), let id = part.board, let rule = ModuleRule.all[id] else { continue }
            let isWire = ["SDA", "SCL"].contains(link.pin) && rule.needs.contains { $0.contains("SCL") }
            // With a chip select wire, these pins carry SPI instead.
            if isWire, links.contains(where: { $0.ref == link.ref && $0.pin == "CS" }) { continue }
            guard isWire || ["SCK", "MOSI", "MISO"].contains(link.pin),
                  let expected = ["SDA": board.sda, "SCL": board.scl, "SCK": board.sck, "MOSI": board.mosi, "MISO": board.miso][link.pin],
                  link.boardPin != expected else { continue }
            let isMoved = (board.movesBuses && (isWire ? sketch.movesI2C : sketch.movesSPI)) || sketch.usesSoftwareBus
            if isMoved, sketch.mentions(link.boardPin, on: board) { continue }
            report(.stop, expected == "ICSP" ? "\(link.label) on the \(part.name) has to go to the 6-pin ICSP header on the \(board.name)."
                : "\(link.label) on the \(part.name) has to go to \(expected) on the \(board.name), not \(link.boardPin).", link.index)
        }
    }

    /// The program has to use the pins in the wiring list.
    private static func checkCode(_ project: Project, _ links: [Link], _ board: Controller, _ sketch: Sketch, _ report: Report) {
        guard !sketch.isEmpty, !sketch.usesHeaderNumbers else { return }
        let pins = board.digital.union(board.analog), buses: Set = ["SDA", "SCL", "SCK", "MOSI", "MISO"], serial: Set = ["TX", "RX", "TXD", "RXD"]
        let analog = sketch.analogPins(on: board)
        for link in links where pins.contains(link.boardPin) {
            guard let part = project.part(link.ref) else { continue }
            let rule = part.board.flatMap { ModuleRule.all[$0] }
            if sketch.usesWiFi, board.analogWithoutWiFi.contains(link.boardPin), rule?.analog.contains(link.pin) == true || analog.contains(link.boardPin) {
                let others = board.analog.subtracting(board.analogWithoutWiFi).sorted { $0.localizedStandardCompare($1) == .orderedAscending }
                report(.stop, "\(link.boardPin) can't read analog signals while Wi-Fi is on. Use \(others.formatted(.list(type: .or))).", link.index)
            }
            // Libraries use the bus and serial pins without naming them.
            let isBus = buses.contains(link.pin) && [board.sda, board.scl, board.sck, board.mosi, board.miso].contains(link.boardPin)
            let isSerial = serial.contains(link.pin) && (sketch.usesExtraSerialPort || board.avoid[link.boardPin] != nil)
            if isBus || isSerial || sketch.mentions(link.boardPin, on: board) { continue }
            let isEssential = Board.role(ofPin: link.pin) == .power || rule.map { $0.needs.contains { $0.contains(link.pin) } } ?? true
            report(isEssential ? .stop : .caution, "The code doesn't use \(link.boardPin), where \(link.label) on the \(part.name) is connected.", link.index)
        }
        let wired = Set(links.map(\.boardPin))
        for pin in sketch.usedPins(on: board).subtracting(wired).sorted() where pin != board.light {
            report(.caution, "The code uses \(pin), but nothing in the wiring list is connected to it.", nil)
        }
    }

    private static func volts(_ range: ClosedRange<Double>) -> String {
        if range == 3.0...3.6 { return "3.3 V" }
        if range == 5.0...5.5 { return "5 V" }
        func text(_ value: Double) -> String { value == value.rounded() ? String(Int(value)) : String(value) }
        return "\(text(range.lowerBound)) to \(text(range.upperBound)) V"
    }
}
