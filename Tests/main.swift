import CoreGraphics
import Foundation

let data = try Data(contentsOf: URL(fileURLWithPath: "Board View/Resources/Boards.json"))
let profiles = try JSONDecoder().decode([Board].self, from: data)
let labels = ["Uno-Black", "Uno-Green", "Uno Camera Shield", "Uno WiFi Shield", "Foreign-Label", "ESP32"]
let catalog = Catalog(profiles: profiles, modelLabels: labels)
var checks = 0
@MainActor func check(_ success: Bool, _ label: String) {
    precondition(success, label)
    checks += 1
}
let allAliases = profiles.flatMap { $0.labels.map(Board.key) }
check(Set(allAliases).count == allAliases.count, "ambiguous aliases")
check(Set(profiles.map(\.id)).count == profiles.count, "duplicate identifiers")
check(catalog.resolve("Uno-Black").id == "arduino-uno", "Uno alias")
check(catalog.resolve("Uno-Green").id == "arduino-uno", "Uno alias")
check(catalog.resolve("Uno Camera Shield").id != "arduino-uno", "shield identity")
check(catalog.resolve("Uno WiFi Shield").id != "arduino-uno", "WiFi shield identity")
check(catalog.resolve("Foreign-Label").id == "label/Foreign-Label", "raw label fallback")
check(catalog.boards.count == profiles.count + 1, "unmapped label in catalog")
check(Board.key("B+") != Board.key("B"), "plus retained")
check(!catalog.covers(catalog.resolve("Nano")), "no claim of coverage")
check(catalog.covers(catalog.resolve("ESP32")), "ESP32 class coverage")
let rect = CGRect(x: 0.1, y: 0.2, width: 0.3, height: 0.2)
let other = CGRect(x: 0.6, y: 0.7, width: 0.3, height: 0.2)
let ui = Reading.fromVision(rect)
check(abs(ui.minY - 0.6) < 0.00001 && abs(ui.minX - 0.1) < 0.00001, "Vision origin")
func item(_ label: String, score: Float = 0.88, box: CGRect = rect) -> Reading {
    Reading(board: catalog.resolve(label), rawLabel: label, score: score, box: box)
}
let u = item("Uno-Black")
let green = item("Uno-Green")
let esp = item("ESP32", score: 0.81)
var filter = Stabilizer()
check(filter.push([], time: 0) == .searching, "blank")
check(filter.push([item("ESP32", score: 0.4)], time: 0.2) == .uncertain, "weak detection")
check(filter.push([u], time: 0.3) == .confirming, "first")
check(filter.push([green], time: 0.5) == .confirming, "second")
check(filter.push([u], time: 0.7) == .match(u), "third")
check(filter.push([u, esp], time: 0.8) == .uncertain, "close competitor")
check(filter.push([u, item("Uno-Black", box: other)], time: 0.9) == .uncertain, "two objects")
check(filter.push([u], time: 1) == .confirming, "cleared history")
check(filter.push([u], time: 1.15) == .confirming, "second")
check(filter.push([item("Uno-Black", box: other)], time: 1.3) == .confirming, "jump reset")
check(filter.push([item("Uno-Black", box: other)], time: 1.5) == .confirming, "second after jump")
check(filter.push([item("Uno-Black", box: other)], time: 3.0) == .confirming, "stale frame")
check(filter.push([], time: 3.1) == .searching, "lost track")

let datasetLabels = [
    "Mega 2560 (Yellow)", "Mega 2560 (Black)", "Mega 2560 (Blue)", "Uno (Black)", "Uno (Green)",
    "Uno Camera Shield", "Uno WiFi Shield", "Arduino-Due", "Arduino-leonardo", "Arduino-Micro",
    "Arduino-Nano", "Arduino-Pro Mini", "Arduino-Zero", "ESP32", "ESP8266", "Jetson Nano",
    "Jetson TX2", "Raspberry Pi 1 B+", "Raspberry Pi 3 B+", "Raspberry-Pi-1-A+", "Raspberry-Pi-2-B",
    "Raspberry-Pi-3-A+", "Raspberry-Pi-3-B", "Raspberry-Pi-4-B", "Raspberry-Pi-5", "Raspberry-Pi-Zero",
    "Raspberry-Pi-Zero-2-W", "Raspberry-Pi-Zero-W", "Raspberry-Pi-Zero-WH", "STM32", "TelosB", "Wemos"
]
let published = Catalog(profiles: profiles, modelLabels: datasetLabels)
check(published.boards.count == profiles.count, "every published label resolves")
check(profiles.filter(published.covers).count == 29, "only color variations are grouped")
check(!published.covers(published["dht11"]!), "sensor is not in published detector")
check(published.resolve("Raspberry Pi 3 B+").id != published.resolve("Raspberry Pi 3 B").id, "Pi plus")
check(published.readMark("ESP32-WROOM-32")?.id == "esp32", "printed module code")
check(published.readMark("Arduino UNO R3")?.id == "arduino-uno", "printed board revision")
check(published.readMark("Raspberry Pi 4 Model B Rev 1.1")?.id == "rpi-4-b", "revision suffix")
check(published.readMark("Uno WiFi Shield")?.id == "uno-wifi-shield", "printed shield")
check(published.readMark("Uno R4") == nil, "unknown revision")
check(published.readMark("Arduino") == nil, "manufacturer alone")
check(published.readMark("Arduino Uno camera and many other parts") == nil, "prose is not a label")
check(published.readMark("STM") == nil, "no prefix guesses")
check(published.readMark("IO0") == nil, "no pin matches")
check(u.board.matches("arduino 328p"), "mixed processor and name search")
check(published["bme280"]!.matches("bosch i²c"), "protocol search")
check(published["hc-sr04"]!.matches("hc sr04"), "punctuation search")
check(!u.board.matches("esp32"), "no unrelated results")
let marks = profiles.flatMap { $0.markings.map(Board.key) }
check(Set(marks).count == marks.count, "unambiguous printed identifiers")
check(profiles.allSatisfy { !$0.specs.isEmpty && !$0.projects.isEmpty && !$0.check.isEmpty }, "complete profiles")
check(profiles.allSatisfy { $0.link?.scheme == "https" && ($0.datasheet == nil || $0.datasheet?.scheme == "https") }, "reference links")
check(profiles.flatMap(\.related).allSatisfy { published[$0] != nil }, "all related boards resolve")
let pins = profiles.compactMap(\.pinout)
check(pins.count == 7, "bundled pinouts")
for pin in pins {
    let url = URL(fileURLWithPath: "Board View/Resources/Pinouts/\(pin)-full-pinout.pdf")
    let bytes = try Data(contentsOf: url)
    check(bytes.starts(with: "%PDF".utf8), "\(pin) PDF")
}
check(filter.push([item("ESP32", score: .nan)], time: 4) == .searching, "non-finite score")
check(filter.push([item("ESP32", box: .zero)], time: 4.2) == .searching, "empty box")
check(filter.push([item("ESP32", score: 0.64)], time: 4.4) == .uncertain, "below threshold")
check(filter.push([item("ESP32", score: 0.65)], time: 4.6) == .confirming, "threshold inclusive")
check(filter.push([u], time: 4.8) == .confirming, "changed family")
filter.reset()
check(filter.push([u], time: 5) == .confirming, "reset before a new session")
filter.requiredHits = 1
check(filter.push([esp], time: 5.1) == .match(esp), "still photo")
check(filter.push([esp, u], time: 5.2) == .uncertain, "still photo ambiguity")
check(Reading.fromVision(CGRect(x: 2, y: 2, width: 0.2, height: 0.2)).isEmpty, "outside frame")
let domain = "BoardViewTests.\(UUID().uuidString)"
let defaults = UserDefaults(suiteName: domain)!
defer { defaults.removePersistentDomain(forName: domain) }
let saved = Bookmarks(defaults: defaults)
saved.toggle(esp.board)
saved.toggle(u.board)
check(saved.ids == [u.board.id, esp.board.id], "newest bookmark first")
let restored = Bookmarks(defaults: defaults)
check(restored.contains(esp.board) && restored.contains(u.board), "saved across launches")
restored.toggle(u.board)
check(Bookmarks(defaults: defaults).ids == [esp.board.id], "remove saved item")
let right = Reading.undoRotation(rect, radians: -.pi / 2)
check(abs(right.minX - 0.2) < 0.00001 && abs(right.minY - 0.6) < 0.00001, "clockwise photo rotation")
let left = Reading.undoRotation(right, radians: .pi / 2)
check(abs(left.minX - rect.minX) < 0.00001 && abs(left.minY - rect.minY) < 0.00001, "inverse rotation")
check(HeaderMap.raspberryPi.rows.count == 20, "Pi header size")
check(HeaderMap.raspberryPi.rows[5].0 == "GPIO 17", "Pi physical pin 11")
check(HeaderMap.esp32DevKit.rows.count == 19, "DevKitC V4 header size")
check(HeaderMap.esp32DevKit.rows.last?.1 == "CLK · Flash", "DevKitC J3 pin 19")
check(profiles.filter { $0.pinout != nil || HeaderMap(board: $0) != nil }.count == 20, "pinout coverage")
check(HeaderMap(board: u.board) == nil, "PDFs use their own reference diagrams")
let imageData = try Data(contentsOf: URL(fileURLWithPath: "Board View/Resources/UnoSample.png"))
let sample = try Detector.photo(from: imageData)
check(sample.width == sample.height && sample.width <= 2048, "sample square crop")
do {
    _ = try Detector.photo(from: Data())
    check(false, "reject empty images")
} catch DetectorError.unreadable { check(true, "reject empty images") }
do {
    _ = try Detector(catalog: Catalog(profiles: profiles), modelURL: URL(fileURLWithPath: "/not-a-model"))
    check(false, "missing labels")
} catch DetectorError.labels { check(true, "missing labels") }
print("Passed \(checks) checks across \(profiles.count) profiles.")
