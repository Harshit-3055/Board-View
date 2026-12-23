import Foundation

/// What a named pin does on a board, in plain words.
enum PinRoles {
    static func describe(_ name: String, on id: String) -> String {
        let fixed = [
            "GND": "Ground. Every part in a project shares it.", "5V": "Gives 5 V while the board is powered.", "3.3V": "Gives 3.3 V for low-voltage parts.",
            "VIN": "Input for an outside supply. Check the board's voltage limits.", "VBUS": "5 V straight from the USB port.", "VSYS": "Main supply, 1.8 to 5.5 V in.",
            "RESET": "Restarts the program when joined to GND.", "RUN": "Restarts the Pico when joined to GND.", "EN": "Turns the board off when joined to GND.", "3V3EN": "Turns the 3.3 V supply off when joined to GND.",
            "AREF": "Reference voltage for analog readings. Usually left empty.", "VREF": "Reference voltage for analog readings. Usually left empty.", "IOREF": "Tells shields which voltage the pins use.",
            "TX": "Sends serial data. It's used for uploading code.", "RX": "Receives serial data. It's used for uploading code.", "SDA": "I²C data.", "SCL": "I²C clock."
        ]
        if let text = fixed[name] { return text }
        guard let board = Controller.find(id), let pin = board.pin(name) else { return "Reserved for the board's own memory. Leave it empty." }
        var roles = [String]()
        if board.digital.contains(pin) { roles.append(board.inputOnly.contains(pin) ? "Digital input only" : "Digital pin") }
        if board.analog.contains(pin) { roles.append("analog input") }
        if board.pwm.contains(pin), board.language != .python { roles.append("PWM for dimming and speed") }
        for (bus, label) in [(board.sda, "I²C data (SDA)"), (board.scl, "I²C clock (SCL)"), (board.sck, "SPI clock (SCK)"), (board.mosi, "SPI data out (MOSI)"), (board.miso, "SPI data in (MISO)")] where bus == pin {
            roles.append(label)
        }
        let list = roles.joined(separator: ", ")
        var text = list.prefix(1).uppercased() + list.dropFirst() + "."
        if let reason = board.avoid[pin] { text += " Best avoided, because \(reason)." }
        if board.logic < 4 { text += " Takes 3.3 V at most." }
        return text
    }
}
