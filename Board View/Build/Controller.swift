import Foundation

/// What each pin on a supported controller can do. Pins use one spelling, such as "D7" or "GPIO21".
struct Controller {
    enum Language: String {
        case arduino = "Arduino", python = "Python", microPython = "MicroPython"
        var fileExtension: String { self == .arduino ? "ino" : "py" }
    }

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
    let sck: String
    let mosi: String
    let miso: String
    var language = Language.arduino
    /// The code can move I²C and SPI to other pins.
    var movesBuses = false
    /// Analog pins that stop working while Wi-Fi is on.
    var analogWithoutWiFi: Set<String> = []
    /// The pin of the light on the board itself.
    var light: String?
    private var hasVIN = true
    private let prefix: String
    /// Other printed names for a pin.
    private var extra: [String: String] = [:]
    /// Other ways to write a pin in code.
    private var codeAliases: [String: Set<String>] = [:]

    /// Every Raspberry Pi with the 40-pin header has the same pins.
    static let raspberryPis = ["rpi-5", "rpi-4-b", "rpi-3-b-plus", "rpi-3-b", "rpi-3-a-plus", "rpi-2-b", "rpi-1-b-plus", "rpi-1-a-plus",
                               "rpi-zero-2-w", "rpi-zero-wh", "rpi-zero-w", "rpi-zero"]
    static let ids = ["arduino-uno", "arduino-nano", "arduino-leonardo", "arduino-mega-2560", "esp32", "esp8266", "wemos", "pico"] + raspberryPis

    static func find(_ id: String?) -> Controller? {
        guard let id else { return nil }
        let serial = ["D0": "it's used for uploading code", "D1": "it's used for uploading code"]
        let boot = "it affects how the board starts"
        func d(_ range: ClosedRange<Int>) -> Set<String> { Set(range.map { "D\($0)" }) }
        func a(_ range: ClosedRange<Int>) -> Set<String> { Set(range.map { "A\($0)" }) }
        /// Arduino code can also use a plain number for an analog pin.
        func numbered(_ count: Int, from first: Int) -> [String: Set<String>] {
            Dictionary(uniqueKeysWithValues: (0..<count).map { ("A\($0)", ["\(first + $0)"]) })
        }
        switch id {
        case "arduino-uno", "arduino-nano":
            return Controller(name: id == "arduino-uno" ? "Arduino Uno" : "Arduino Nano", logic: 5,
                              digital: d(0...13).union(a(0...5)), analog: a(0...(id == "arduino-uno" ? 5 : 7)),
                              pwm: ["D3", "D5", "D6", "D9", "D10", "D11"], avoid: serial, sda: "A4", scl: "A5",
                              sck: "D13", mosi: "D11", miso: "D12", light: "D13", prefix: "D", codeAliases: numbered(8, from: 14))
        case "arduino-leonardo":
            return Controller(name: "Arduino Leonardo", logic: 5, digital: d(0...13).union(a(0...5)), analog: a(0...5),
                              pwm: ["D3", "D5", "D6", "D9", "D10", "D11", "D13"], sda: "D2", scl: "D3",
                              sck: "ICSP", mosi: "ICSP", miso: "ICSP", light: "D13", prefix: "D", codeAliases: numbered(6, from: 18))
        case "arduino-mega-2560":
            return Controller(name: "Arduino Mega 2560", logic: 5, digital: d(0...53).union(a(0...15)), analog: a(0...15),
                              pwm: d(2...13).union(d(44...46)), avoid: serial, sda: "D20", scl: "D21",
                              sck: "D52", mosi: "D51", miso: "D50", light: "D13", prefix: "D", codeAliases: numbered(16, from: 54))
        case "esp32":
            let pins = Set([0, 2, 4, 5, 12, 13, 14, 15, 16, 17, 18, 19, 21, 22, 23, 25, 26, 27, 32, 33].map { "GPIO\($0)" })
            let inputs: Set = ["GPIO34", "GPIO35", "GPIO36", "GPIO39"]
            let busy = Set([0, 2, 4, 12, 13, 14, 15, 25, 26, 27].map { "GPIO\($0)" })
            let names = [0: 36, 3: 39, 4: 32, 5: 33, 6: 34, 7: 35, 10: 4, 11: 0, 12: 2, 13: 15, 14: 13, 15: 12, 16: 14, 17: 27, 18: 25, 19: 26]
            return Controller(name: "ESP32", logic: 3.3, digital: pins.union(inputs),
                              analog: busy.union(inputs).union(["GPIO32", "GPIO33"]), pwm: pins, inputOnly: inputs,
                              avoid: ["GPIO0": boot, "GPIO2": boot, "GPIO12": boot, "GPIO15": boot],
                              sda: "GPIO21", scl: "GPIO22", sck: "GPIO18", mosi: "GPIO23", miso: "GPIO19", movesBuses: true,
                              analogWithoutWiFi: busy, light: "GPIO2", prefix: "GPIO", extra: ["VP": "GPIO36", "VN": "GPIO39"],
                              codeAliases: Dictionary(uniqueKeysWithValues: names.map { ("GPIO\($0.value)", ["A\($0.key)"]) }))
        case "esp8266", "wemos":
            let gpio = [16: "D0", 5: "D1", 4: "D2", 0: "D3", 2: "D4", 14: "D5", 12: "D6", 13: "D7", 15: "D8"]
            return Controller(name: id == "wemos" ? "Wemos D1 mini" : "ESP8266 NodeMCU", logic: 3.3,
                              digital: d(0...8), analog: ["A0"], pwm: d(1...8),
                              avoid: ["D3": boot, "D4": boot, "D8": boot], sda: "D2", scl: "D1",
                              sck: "D5", mosi: "D7", miso: "D6", movesBuses: true, light: "D4", prefix: "D",
                              extra: Dictionary(uniqueKeysWithValues: gpio.map { ("GPIO\($0.key)", $0.value) }),
                              codeAliases: Dictionary(uniqueKeysWithValues: gpio.map { ($0.value, ["\($0.key)"]) }))
        case "pico":
            let analog: Set = ["GP26", "GP27", "GP28"]
            let pins = Set((0...22).map { "GP\($0)" }).union(analog)
            return Controller(name: "Raspberry Pi Pico", logic: 3.3, digital: pins, analog: analog, pwm: pins,
                              sda: "GP4", scl: "GP5", sck: "GP18", mosi: "GP19", miso: "GP16", language: .microPython, movesBuses: true,
                              prefix: "GP", extra: ["VSYS": "VIN", "3V3(OUT)": "3.3V", "3V3OUT": "3.3V", "ADC0": "GP26", "ADC1": "GP27", "ADC2": "GP28",
                                                    "A0": "GP26", "A1": "GP27", "A2": "GP28"],
                              codeAliases: ["GP26": ["A0"], "GP27": ["A1"], "GP28": ["A2"]])
        case _ where raspberryPis.contains(id):
            let console = "it's used for the serial console", hat = "it's reserved for add-on boards"
            let pins = Set((0...27).map { "GPIO\($0)" })
            return Controller(name: "Raspberry Pi", logic: 3.3, digital: pins, analog: [], pwm: pins,
                              avoid: ["GPIO0": hat, "GPIO1": hat, "GPIO14": console, "GPIO15": console],
                              sda: "GPIO2", scl: "GPIO3", sck: "GPIO11", mosi: "GPIO10", miso: "GPIO9", language: .python, hasVIN: false, prefix: "GPIO")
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
        if key == "VIN" { return hasVIN ? "VIN" : nil }
        if key == "SDA" { return sda }
        if key == "SCL" { return scl }
        if key.hasPrefix("ICSP") { return sck == "ICSP" ? "ICSP" : nil }
        if let bus = ["SCK": sck, "MOSI": mosi, "MISO": miso][key] { return bus }
        if let known = extra[key] { return known }
        // "Pin 11" on a Raspberry Pi usually means a position on the header, which isn't GPIO 11.
        if language == .python, key.hasPrefix("PIN") { return nil }
        for start in ["GPIO", "PIN", "IO", "BCM"] where key.hasPrefix(start) { key.removeFirst(start.count); break }
        if prefix == "GPIO", key.hasPrefix("D") || key.hasPrefix("G") { key.removeFirst() }
        if let number = Int(key) { key = "\(prefix)\(number)" }
        return digital.contains(key) || analog.contains(key) ? key : nil
    }

    /// Every way the code might write this pin.
    func codeNames(_ pin: String) -> Set<String> {
        var names: Set = [pin]
        let number = pin.drop { !$0.isNumber }
        // A bare number means a GPIO on ESP8266 boards, not the "D" number printed on them.
        if !pin.hasPrefix("A"), !(prefix == "D" && codeAliases[pin] != nil) { names.insert(String(number)) }
        if prefix == "GPIO" { names.formUnion(["GPIO_NUM_\(number)", "BCM\(number)"]) }
        if pin == light { names.insert("LED_BUILTIN") }
        return names.union(codeAliases[pin] ?? [])
    }

    /// The pin a piece of code refers to, such as "7", "A0" or "GPIO17".
    func pin(inCode word: String) -> String? {
        digital.union(analog).first { codeNames($0).contains(word) }
    }
}
