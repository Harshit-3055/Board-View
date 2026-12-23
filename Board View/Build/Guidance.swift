import Foundation

extension Project {
    var language: Controller.Language { Controller.find(controllerPart?.board)?.language ?? .arduino }

    /// One thing to do, ready to read aloud. The key matches the tick in the wiring or steps list.
    struct Instruction: Equatable {
        let key: String
        let title: String
        let text: String
    }

    var stepInstructions: [Instruction] {
        steps.enumerated().map { Instruction(key: "step-\($0.offset)", title: "Step \($0.offset + 1) of \(steps.count)", text: $0.element) }
    }

    var wireInstructions: [Instruction] {
        wires.enumerated().map { Instruction(key: "wire-\($0.offset)", title: "Wire \($0.offset + 1) of \(wires.count)", text: "Connect \(describe($0.element)).") }
    }

    /// The program as a file the Arduino IDE or Thonny can open.
    func writeCode(to folder: URL) throws -> URL {
        let letters = title.folding(options: .diacriticInsensitive, locale: nil).map { $0.isASCII && ($0.isLetter || $0.isNumber) ? $0 : "_" }
        let name = String(letters).split(separator: "_").joined(separator: "_").prefix(40)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        // A sketch's name can't start with a digit.
        let safe = name.isEmpty ? "project" : name.first!.isNumber ? "project_\(name)" : String(name)
        let file = folder.appendingPathComponent("\(safe).\(language.fileExtension)")
        try Data(code.utf8).write(to: file, options: .atomic)
        return file
    }

    /// Checks that solve most problems, worked out on the phone from this project's wiring and code.
    func commonChecks(loose: [Wire], catalog: Catalog) -> [Diagnosis.Check] {
        var checks = [Diagnosis.Check]()
        let sketch = Sketch(code, language: language)
        for issue in WiringCheck(self, catalog: catalog).stops {
            checks.append(.init(title: "Fix the wiring", action: issue.text, result: "This has to be right before anything else can work."))
        }
        if !loose.isEmpty, loose.count < wires.count {
            let names = loose.prefix(3).map(describe).joined(separator: "; ")
            checks.append(.init(title: loose.count == 1 ? "One wire isn't ticked" : "\(loose.count) wires aren't ticked",
                                action: "Connect \(names)\(loose.count > 3 ? "; and \(loose.count - 3) more" : "").", result: "A single missing wire is the most common reason a project does nothing."))
        }
        checks.append(.init(title: "Push every wire in", action: "Unplug the power, then pull each wire gently. Check that GND on every part reaches GND on the board.",
                            result: "Loose wires cause readings that jump around or stop."))
        if parts.contains(where: { $0.board == "led" }) {
            checks.append(.init(title: "Turn the LED round", action: "The longer leg goes toward the pin, through the resistor. Swap the legs if it stays dark.", result: "A reversed LED stays dark but isn't damaged by it."))
        }
        switch language {
        case .arduino:
            if let speed = code.range(of: #"Serial\.begin\s*\(\s*\d+"#, options: .regularExpression).map({ code[$0].filter(\.isNumber) }) {
                checks.append(.init(title: "Read the messages", action: "Open the Serial Monitor in the Arduino IDE and set it to \(speed) baud.", result: "The messages show whether the sensor answers. Strange symbols mean the speed is wrong."))
            }
            checks.append(.init(title: "Upload again", action: "Choose your board and port under Tools\(libraries.isEmpty ? "" : ", check that \(libraries.formatted(.list(type: .and))) is installed") and upload the code again.",
                                result: "The IDE says “Done uploading” when it works."))
        case .python:
            checks.append(.init(title: "Read the error", action: "Run the program from the terminal and read the last line it prints.", result: "“No module named” means a library is missing. “Permission denied” or “busy” means another program is using the pin."))
        case .microPython:
            checks.append(.init(title: "Read the error", action: "Run the code in Thonny and read the messages at the bottom.", result: "An OSError usually means the sensor doesn't answer, so check its wires."))
        }
        if sketch.usesWiFi {
            checks.append(.init(title: "Check the Wi-Fi", action: "Look for your network's name and password in the code. Most of these boards only join 2.4 GHz networks.", result: "The board prints an address once it's connected."))
        }
        return checks
    }
}

/// Turns labels into words that sound right when read aloud.
enum Speech {
    static func spoken(_ text: String) -> String {
        var words = text
        let changes = [
            (#"\bGND\b"#, "ground"), (#"(\d+(?:\.\d+)?)\s*V\b"#, "$1 volts"), (#"\bVCC\b"#, "V C C"), (#"\bVIN\b"#, "V in"),
            (#"\bGPIO\s*(\d+)"#, "G P I O $1"), (#"\bGP(\d+)"#, "G P $1"), (#"\b([DA])(\d+)\b"#, "$1 $2"), (#"\bI²?2?C\b"#, "I 2 C"),
            (#"\b(SDA|SCL|SCK|MOSI|MISO|RST|ENA|ENB|DO|AO|IN|OUT)(\d*)\b"#, "$1 $2"), (#"(^|\s)\+(?=\s|$)"#, "$1plus"), (#"(^|\s)[-−](?=\s|$)"#, "$1minus"),
            (#"Ω"#, " ohm"), (#"(\d)\s*cm\b"#, "$1 centimeters"), (#"(\d)\s*mm\b"#, "$1 millimeters"), (#"\s{2,}"#, " ")
        ]
        for (pattern, replacement) in changes {
            words = words.replacingOccurrences(of: pattern, with: replacement, options: .regularExpression)
        }
        for (label, sound) in ["SDA": "S D A", "SCL": "S C L", "SCK": "S C K", "RST": "reset", "DO ": "D O ", "AO ": "A O ", "MOSI": "mosey", "MISO": "meeso"] {
            words = words.replacingOccurrences(of: label, with: sound)
        }
        return words.replacingOccurrences(of: #" +([.,;])"#, with: "$1", options: .regularExpression)
    }
}
