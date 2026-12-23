import Foundation

/// Physical header positions. Never infer a carrier-board pinout from the chip name alone.
enum HeaderMap {
    case raspberryPi, esp32DevKit, pico

    init?(board: Board) {
        if board.id.hasPrefix("rpi-") { self = .raspberryPi }
        else if board.id == "esp32" { self = .esp32DevKit }
        else if board.id == "pico" { self = .pico }
        else { return nil }
    }

    var title: String {
        switch self {
        case .raspberryPi: "Raspberry Pi · 40 pins"
        case .esp32DevKit: "ESP32-DevKitC V4 · 38 pins"
        case .pico: "Raspberry Pi Pico · 40 pins"
        }
    }
    var orientation: String {
        switch self {
        case .raspberryPi:
            "Top view with the header on your right and HDMI on your left. Circles show physical positions. GPIO numbers are the software identifiers."
        case .esp32DevKit:
            "Example for the ESP32-WROOM-32E on a DevKitC V4. Face the components toward you with USB at the bottom. J2 is on the left, J3 on the right. Check the carrier before using this layout."
        case .pico:
            "Top view with the USB port at the top. The Pico, Pico W and Pico 2 share this layout. GP numbers are the software identifiers."
        }
    }
    var source: String {
        switch self {
        case .raspberryPi: "https://www.raspberrypi.com/documentation/computers/raspberry-pi.html#gpio"
        case .esp32DevKit: "https://docs.espressif.com/projects/esp-dev-kits/en/latest/esp32/esp32-devkitc/user_guide.html"
        case .pico: "https://datasheets.raspberrypi.com/pico/Pico-R3-A4-Pinout.pdf"
        }
    }

    var note: String {
        switch self {
        case .raspberryPi: "Pins 27 and 28 are reserved for add-on board identification."
        case .esp32DevKit: "The pins marked Flash are reserved for internal memory."
        case .pico: "VSYS also accepts 1.8 to 5.5 V from a battery. Every other pin takes 3.3 V at most."
        }
    }

    /// Printed position of a pin in a row.
    func number(_ row: Int, left: Bool) -> Int {
        switch self {
        case .raspberryPi: row * 2 + (left ? 1 : 2)
        case .esp32DevKit: row + 1
        case .pico: left ? row + 1 : 40 - row
        }
    }

    // Ordered pairs run down the header. Each label optionally includes a common function.
    var rows: [(String, String)] {
        switch self {
        case .raspberryPi:
            [
                ("3.3V", "5V"), ("GPIO 2 · SDA", "5V"), ("GPIO 3 · SCL", "GND"),
                ("GPIO 4", "GPIO 14 · TX"), ("GND", "GPIO 15 · RX"), ("GPIO 17", "GPIO 18"),
                ("GPIO 27", "GND"), ("GPIO 22", "GPIO 23"), ("3.3V", "GPIO 24"),
                ("GPIO 10 · MOSI", "GND"), ("GPIO 9 · MISO", "GPIO 25"), ("GPIO 11 · SCLK", "GPIO 8 · CE0"),
                ("GND", "GPIO 7 · CE1"), ("GPIO 0 · ID", "GPIO 1 · ID"), ("GPIO 5", "GND"),
                ("GPIO 6", "GPIO 12"), ("GPIO 13", "GND"), ("GPIO 19", "GPIO 16"),
                ("GPIO 26", "GPIO 20"), ("GND", "GPIO 21")
            ]
        case .esp32DevKit:
            [
                ("3.3V", "GND"), ("EN · Reset", "IO23"), ("VP · IO36", "IO22"),
                ("VN · IO39", "TX · IO1"), ("IO34", "RX · IO3"), ("IO35", "IO21"),
                ("IO32", "GND"), ("IO33", "IO19"), ("IO25", "IO18"), ("IO26", "IO5"),
                ("IO27", "IO17"), ("IO14", "IO16"), ("IO12", "IO4"), ("GND", "IO0 · Boot"),
                ("IO13", "IO2"), ("D2 · Flash", "IO15"), ("D3 · Flash", "D1 · Flash"),
                ("CMD · Flash", "D0 · Flash"), ("5V", "CLK · Flash")
            ]
        case .pico:
            [
                ("GP0 · TX", "5V · VBUS"), ("GP1 · RX", "VSYS"), ("GND", "GND"), ("GP2", "3V3 EN"), ("GP3", "3.3V"),
                ("GP4 · SDA", "ADC VREF"), ("GP5 · SCL", "GP28 · A2"), ("GND", "GND"), ("GP6", "GP27 · A1"), ("GP7", "GP26 · A0"),
                ("GP8", "RUN · Reset"), ("GP9", "GP22"), ("GND", "GND"), ("GP10", "GP21"), ("GP11", "GP20"),
                ("GP12", "GP19 · MOSI"), ("GP13", "GP18 · SCK"), ("GND", "GND"), ("GP14", "GP17"), ("GP15", "GP16 · MISO")
            ]
        }
    }
}
