import Foundation

/// A light reading of a program: which pins it mentions and uses. It doesn't run or compile the code.
struct Sketch {
    let language: Controller.Language
    /// The code without comments or messages.
    let text: String
    /// Every name and whole number, except waiting times and serial speeds.
    private let words: Set<String>
    private let loops: [ClosedRange<Int>]
    private let constants: [String: String]

    var isEmpty: Bool { text.allSatisfy(\.isWhitespace) }

    init(_ code: String, language: Controller.Language) {
        self.language = language
        text = Self.clean(code, language: language)
        let timing = Self.replace(#"\b(?:delay\w*|sleep\w*|\w*Serial\w*\.begin|setTimeout|wait)\s*\([^()]*\)"#, in: text)
        words = Set(Self.matches(#"[A-Za-z_]\w*|0[xX][0-9A-Fa-f]+|\d+(?:\.\d+)?"#, in: timing).map(\.[0]))
        loops = Self.matches(#"for\s*\(\s*(?:\w+\s+)*\w+\s*=\s*(\d+)\s*;\s*\w+\s*(<=?)\s*(\d+)"#, in: text).compactMap { match in
            guard let low = Int(match[1]), var high = Int(match[3]) else { return nil }
            if match[2] == "<" { high -= 1 }
            return low <= high && high < 60 ? low...high : nil
        }
        var values = [String: String]()
        for match in Self.matches(#"\b([A-Za-z_]\w*)\s*=\s*([A-Za-z]*\d+|LED_BUILTIN)\b"#, in: text) + Self.matches(#"#define\s+(\w+)\s+(\w+)"#, in: text) {
            values[match[1]] = match[2]
        }
        constants = values
    }

    /// The code refers to this pin, directly or in a loop over several pins.
    func mentions(_ pin: String, on board: Controller) -> Bool {
        let names = board.codeNames(pin)
        if !words.isDisjoint(with: names) { return true }
        // MicroPython can also open an analog input by its channel.
        if board.language == .microPython, board.analog.contains(pin), let number = Int(pin.dropFirst(2)), found(#"\bADC\s*\(\s*\#(number - 26)\s*\)"#) { return true }
        return names.compactMap(Int.init).contains { number in loops.contains { $0.contains(number) } }
    }

    func mentions(address: String) -> Bool {
        words.contains { $0.caseInsensitiveCompare(address) == .orderedSame }
    }

    /// Pins the code switches or reads, when they can be worked out for certain.
    func usedPins(on board: Controller) -> Set<String> {
        let calls = switch language {
        case .arduino: "pinMode|digitalWrite|digitalRead|analogWrite|analogRead|tone|noTone|pulseIn|touchRead|ledcAttach|ledcAttachPin"
        case .python: "LED|PWMLED|Button|Buzzer|TonalBuzzer|MotionSensor|LightSensor|Servo|AngularServo|OutputDevice|DigitalOutputDevice|PWMOutputDevice|InputDevice|DigitalInputDevice|GPIO\\.setup|GPIO\\.output|GPIO\\.input"
        case .microPython: "Pin"
        }
        return pins(passedTo: calls, on: board)
    }

    func analogPins(on board: Controller) -> Set<String> {
        pins(passedTo: language == .arduino ? "analogRead|analogReadMilliVolts" : "ADC", on: board)
    }

    private func pins(passedTo calls: String, on board: Controller) -> Set<String> {
        Set(Self.matches(#"\b(?:\#(calls))\s*\(\s*(\w+)\s*[,)]"#, in: text).compactMap { match in
            board.pin(inCode: constants[match[1]] ?? match[1])
        })
    }

    var usesWiFi: Bool { found(#"\b(?:WiFi\w*|ESPAsync\w*|esp_now\w*|esp_wifi\w*|HTTPClient|Blynk\w*|network\.WLAN)\b"#) }
    var usesSoftwareBus: Bool { found(#"\b(?:SW_I2C|SoftwareWire|SoftWire|SW_SPI|SoftSPI|SoftI2C)\b"#) }
    /// Sets its own I²C pins, as in `Wire.begin(17, 16)`.
    var movesI2C: Bool { found(#"\bWire\d?\.(?:begin|setPins)\s*\(\s*\w+\s*,|\bI2C\s*\([^)]*\bPin\b"#) }
    var movesSPI: Bool { found(#"\bSPI\.begin\s*\(\s*\w+\s*,|\bSPI\s*\([^)]*\bPin\b"#) }
    /// Uses positions on the Raspberry Pi header instead of GPIO numbers.
    var usesHeaderNumbers: Bool { found(#"\bGPIO\.BOARD\b"#) }
    var usesExtraSerialPort: Bool { found(#"\bSerial[1-3]\b"#) }

    func found(_ pattern: String) -> Bool { text.range(of: pattern, options: .regularExpression) != nil }

    /// Drop comments and quoted text, but keep pin names in quotes, such as LED("GPIO17").
    private static func clean(_ code: String, language: Controller.Language) -> String {
        let comment = language == .arduino ? #"//[^\n]*|/\*[\s\S]*?\*/"# : #"#[^\n]*|\"\"\"[\s\S]*?\"\"\"|'''[\s\S]*?'''"#
        let quoted = #""(?:\\.|[^"\\\n])*"|'(?:\\.|[^'\\\n])*'"#
        guard let expression = try? NSRegularExpression(pattern: "\(comment)|\(quoted)") else { return code }
        var result = "", end = code.startIndex
        expression.enumerateMatches(in: code, range: NSRange(code.startIndex..., in: code)) { match, _, _ in
            guard let match, let range = Range(match.range, in: code) else { return }
            result += code[end..<range.lowerBound]
            let inside = code[range].trimmingCharacters(in: CharacterSet(charactersIn: "\"'"))
            result += inside.range(of: #"^(?:GPIO|BCM|GP)\d+$"#, options: .regularExpression) != nil ? inside : " "
            end = range.upperBound
        }
        return result + code[end...]
    }

    private static func replace(_ pattern: String, in text: String) -> String {
        text.replacingOccurrences(of: pattern, with: " ", options: .regularExpression)
    }

    /// Each match with its groups. Groups that didn't take part are empty.
    private static func matches(_ pattern: String, in text: String) -> [[String]] {
        guard let expression = try? NSRegularExpression(pattern: pattern) else { return [] }
        return expression.matches(in: text, range: NSRange(text.startIndex..., in: text)).map { match in
            (0..<match.numberOfRanges).map { Range(match.range(at: $0), in: text).map { String(text[$0]) } ?? "" }
        }
    }
}
