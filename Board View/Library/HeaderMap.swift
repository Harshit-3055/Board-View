import Foundation

/// Physical header positions. Never infer a carrier-board pinout from the chip name alone.
enum HeaderMap {
    case raspberryPi, esp32DevKit

    init?(board: Board) {
        if board.id.hasPrefix("rpi-") { self = .raspberryPi }
        else if board.id == "esp32" { self = .esp32DevKit }
        else { return nil }
    }

    var title: String {
        self == .raspberryPi ? "Raspberry Pi · 40 pins" : "ESP32-DevKitC V4 · 38 pins"
    }
    var orientation: String {
        switch self {
        case .raspberryPi:
            "Top view with the header on your right and HDMI on your left. Circles show physical positions. GPIO numbers are the software identifiers."
        case .esp32DevKit:
            "Example for the ESP32-WROOM-32E on a DevKitC V4. Face the components toward you with USB at the bottom. J2 is on the left, J3 on the right. Check the carrier before using this layout."
        }
    }
    var source: String {
        switch self {
        case .raspberryPi: "https://www.raspberrypi.com/documentation/computers/raspberry-pi.html#gpio"
        case .esp32DevKit: "https://docs.espressif.com/projects/esp-dev-kits/en/latest/esp32/esp32-devkitc/user_guide.html"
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
        }
    }
}
