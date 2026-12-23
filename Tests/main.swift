import CoreGraphics
import Foundation

let data = try Data(contentsOf: URL(fileURLWithPath: "Board View/Resources/Boards.json"))
let profiles = try JSONDecoder().decode([Board].self, from: data)
let labels = ["Arduino-Uno", "Arduino-Uno-Camera-Shield", "Arduino-Uno-WiFi-Shield", "Foreign-Label", "ESP32"]
let catalog = Catalog(profiles: profiles, modelLabels: labels)
var checks = 0
@MainActor func check(_ success: Bool, _ label: String) {
    precondition(success, label)
    checks += 1
}
let allAliases = profiles.flatMap { $0.labels.map(Board.key) }
check(Set(allAliases).count == allAliases.count, "ambiguous aliases")
check(Set(profiles.map(\.id)).count == profiles.count, "duplicate identifiers")
check(catalog.resolve("Arduino-Uno").id == "arduino-uno", "Uno label")
check(catalog.resolve("Uno R3").id == "arduino-uno", "Uno alias")
check(catalog.resolve("Arduino-Uno-Camera-Shield").id != "arduino-uno", "shield identity")
check(catalog.resolve("Arduino-Uno-WiFi-Shield").id != "arduino-uno", "WiFi shield identity")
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
let u = item("Arduino-Uno")
let alias = item("Uno R3")
let esp = item("ESP32", score: 0.81)
var filter = Stabilizer()
check(filter.push([], time: 0) == .searching, "blank")
check(filter.push([item("ESP32", score: 0.4)], time: 0.2) == .uncertain, "weak detection")
check(filter.push([u], time: 0.3) == .confirming, "first")
check(filter.push([alias], time: 0.5) == .confirming, "second")
check(filter.push([u], time: 0.7) == .match(u), "third")
check(filter.push([u, esp], time: 0.8) == .uncertain, "close competitor")
check(filter.push([u, item("Arduino-Uno", box: other)], time: 0.9) == .uncertain, "two objects")
check(filter.push([u], time: 1) == .confirming, "cleared history")
check(filter.push([u], time: 1.15) == .confirming, "second")
check(filter.push([item("Arduino-Uno", box: other)], time: 1.3) == .confirming, "jump reset")
check(filter.push([item("Arduino-Uno", box: other)], time: 1.5) == .confirming, "second after jump")
check(filter.push([item("Arduino-Uno", box: other)], time: 3.0) == .confirming, "stale frame")
check(filter.push([], time: 3.1) == .searching, "lost track")

let modelLabels = try JSONDecoder().decode([String].self,
    from: Data(contentsOf: URL(fileURLWithPath: "Board View/Resources/class_names.json")))
let published = Catalog(profiles: profiles, modelLabels: modelLabels)
check(modelLabels.count == 61 && Set(modelLabels).count == 61, "model classes")
check(published.boards.count == profiles.count, "every model label has a reviewed profile")
check(Set(modelLabels.map { published.resolve($0).id }).count == 61, "no two classes share a profile")
let unscanned: Set = ["bme280", "mpu6050", "pico", "led", "resistor", "breadboard", "jumper-wires", "push-button", "potentiometer", "dc-motor", "battery-pack"]
check(Set(profiles.filter { !published.covers($0) }.map(\.id)) == unscanned, "reference-only profiles")
check(published.readMark("Raspberry Pi Pico W")?.id == "pico" && published.readMark("Raspberry Pi Pico WH ©2022")?.id == "pico", "a Pico can still be read by name")
check(published.readMark("PICO") == nil && published.readBadge("Pico")?.id == "pico", "its short name needs a detected part")
check(Board.basics.allSatisfy { published[$0]?.kind == Board.basicKind } && Board.packs.allSatisfy { published[$0] != nil }, "basic parts are in the catalog")
check(published.resolve("Raspberry-Pi-3-B-Plus").id == "rpi-3-b-plus", "Pi plus")
check(published.resolve("Raspberry-Pi-3-B").id == "rpi-3-b", "Pi without plus")
check(published.readMark("ESP32-WROOM-32")?.id == "esp32", "printed module code")
check(published.readMark("Arduino UNO R3")?.id == "arduino-uno", "printed board revision")
check(published.readMark("Raspberry Pi 4 Model B Rev 1.1")?.id == "rpi-4-b", "revision suffix")
check(published.readMark("Uno WiFi Shield")?.id == "uno-wifi-shield", "printed shield")
check(published.readMark("Uno R4") == nil, "unknown revision")
check(published.readMark("Arduino") == nil, "manufacturer alone")
check(published.readMark("Arduino Uno camera and many other parts") == nil, "prose is not a label")
check(published.readMark("STM") == nil, "no prefix guesses")
check(published.readMark("IO0") == nil, "no pin matches")
check(published.readMark("RFID-RC522")?.id == "rc522", "printed module name")
check(published.readMark("D1 min1")?.id == "wemos", "characters often confused by text recognition")
check(published.readMark("ÜNO")?.id == "arduino-uno", "stray accents")
check(published.readMark("DUE") == nil, "a common word needs a detected part")
check(published.readBadge("DUE")?.id == "arduino-due", "short name on a part")
check(published.readBadge("OO MEGA")?.id == "arduino-mega-2560", "logo read as letters")
check(published.readBadge("AT UNO") == nil, "other words beside a short name")
check(published.readBadge("ZERO CARBON FOOTPRINT") == nil, "a slogan isn't a board name")
check(published.readBadge("ANALOG IN") == nil, "header labels")
check(u.board.matches("arduino 328p"), "mixed processor and name search")
check(published["bme280"]!.matches("bosch i²c"), "protocol search")
check(published["hc-sr04"]!.matches("hc sr04"), "punctuation search")
check(!u.board.matches("esp32"), "no unrelated results")
let owners = profiles.flatMap { board in
    Set((board.markings + (board.badges ?? [])).map(Board.printKey)).map { ($0, board.id) }
}
check(Set(owners.map(\.0)).count == owners.count, "unambiguous printed identifiers")
check(profiles.flatMap { $0.carries ?? [] }.allSatisfy { published[$0] != nil }, "carried modules resolve")
check(profiles.compactMap(\.pins).flatMap { $0 }.allSatisfy { !$0.name.isEmpty && !$0.role.isEmpty }, "complete pins")
let boardKinds = ["Microcontroller", "Single-board computer", "Add-on board"]
check(profiles.filter { !boardKinds.contains($0.kind) && !["telosb", "breadboard", "jumper-wires"].contains($0.id) }.allSatisfy { $0.pins != nil }, "every module lists its pins")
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
check(filter.push([item("ESP32", score: 0.49)], time: 4.4) == .uncertain, "below threshold")
check(filter.push([item("ESP32", score: 0.5)], time: 4.6) == .confirming, "threshold inclusive")
check(filter.push([u], time: 4.8) == .confirming, "changed family")
filter.reset()
check(filter.push([u], time: 5) == .confirming, "reset before a new session")
filter.reset()
let middle = CGRect(x: 0.35, y: 0.35, width: 0.3, height: 0.3)
check(filter.push([u, item("ESP32", box: middle)], time: 5.1) == .confirming, "the centered part wins")

// Photos list every separate part.
check(Stabilizer.still([]) == .searching, "empty photo")
check(Stabilizer.still([item("ESP32", score: 0.3)]) == .uncertain, "weak photo")
check(Stabilizer.still([esp]) == .match(esp), "one part")
let far = item("ESP32", score: 0.6, box: other)
check(Stabilizer.still([far, u]) == .several([u, far]), "two parts, strongest first")
var disputed = u
disputed.contested = true
check(Stabilizer.still([esp, u]) == .match(disputed) && !disputed.isSure && u.isSure, "a close rival makes a match unsure")
check(!item("ESP32", score: 0.6).isSure, "a middling score is only possible")

// The printed name settles look-alikes.
func mark(_ text: String, box: CGRect = CGRect(x: 0.2, y: 0.26, width: 0.1, height: 0.05), alone: Bool = true) -> Mark {
    Mark(board: published.readBadge(text)!, text: text, score: 1, box: box, standsAlone: alone)
}
func shape(_ label: String, score: Float = 0.8, box: CGRect = rect) -> Reading {
    Reading(board: published.resolve(label), rawLabel: label, score: score, box: box)
}
let renamed = Reading.merge([shape("Arduino-Leonardo")], with: [mark("OO MEGA", alone: false)])
check(renamed.map(\.board.id) == ["arduino-mega-2560"] && renamed[0].evidence == .print && renamed[0].box == rect, "print beats shape")
check(Reading.merge([shape("Wemos")], with: [mark("ESP8266MOD")]).map(\.board.id) == ["wemos"], "a module doesn't rename its board")
check(Reading.merge([shape("Arduino-Nano")], with: [mark("ESP8266MOD"), mark("D1 mini")]).map(\.board.id) == ["wemos"], "the board's name beats its module's")
check(Reading.merge([shape("Arduino-Nano")], with: [mark("L298N"), mark("HC-05")]).map(\.board.id) == ["arduino-nano"], "conflicting names are ignored")
check(Reading.merge([shape("Arduino-Nano"), shape("Arduino-Micro")], with: [mark("LEONARDO")]).count == 1, "the look-alike is dropped")
let tiny = CGRect(x: 0.2, y: 0.26, width: 0.02, height: 0.006)
check(Reading.merge([shape("ESP32")], with: [mark("UNO", box: tiny)]).map(\.board.id) == ["esp32"], "a tiny pin label isn't a board name")
check(Reading.merge([shape("Arduino-Uno")], with: [mark("UNO", box: tiny)])[0].evidence == .print, "a tiny name can still agree")
check(Reading.merge([], with: [mark("RFID-RC522")]).map(\.board.id) == ["rc522"], "a full name works without a shape")
check(Reading.merge([], with: [mark("DUE", alone: false)]).isEmpty, "a short name doesn't")
check(Reading.merge([], with: [mark("RFID-RC522")])[0].isLettering && !renamed[0].isLettering, "know when a box covers only the name")

// A name stays with its part between text readings.
var names = NameTracker()
let nano = shape("Arduino-Nano")
check(names.wantsText(at: 0, hasObjects: true), "read text at once")
names.learn([nano], from: [nano], at: 0)
check(names.turn == 1 && !names.wantsText(at: 0.2, hasObjects: true) && names.wantsText(at: 0.5, hasObjects: true), "try the next direction")
names.learn(Reading.merge([nano], with: [mark("ESP32-WROOM-32")]), from: [nano], at: 0.5)
check(names.turn == 1 && !names.wantsText(at: 1.5, hasObjects: true), "keep a direction that works")
let moved = shape("Arduino-Nano", box: rect.offsetBy(dx: 0.03, dy: 0))
check(names.apply(to: [moved], at: 0.8).map(\.board.id) == ["esp32"] && names.apply(to: [moved], at: 0.8)[0].box == moved.box, "the name follows its part")
check(names.apply(to: [shape("Arduino-Nano", box: other)], at: 0.9).map(\.board.id) == ["arduino-nano"], "another part keeps its own label")
check(names.apply(to: [], at: 1).isEmpty, "a missing part isn't shown")
check(names.apply(to: [moved], at: 1.6).map(\.board.id) == ["arduino-nano"], "the name expires with its part")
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
let history = History(defaults: defaults)
history.add("servo", isSure: true); history.add("esp32", isSure: false); history.add("servo", isSure: true)
check(history.items.map(\.id) == ["servo", "esp32"] && History(defaults: defaults).items == history.items, "recent scans without repeats")
history.remove("servo"); history.clear()
check(History(defaults: defaults).items.isEmpty, "clear recent scans")

// Labeled photos
let testFolder = FileManager.default.temporaryDirectory.appendingPathComponent(domain + "-photos")
defer { try? FileManager.default.removeItem(at: testFolder) }
let testSet = TestSet(folder: testFolder)
let blank = CGContext(data: nil, width: 40, height: 40, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!.makeImage()!
try testSet.add(blank, u, truth: "arduino-uno")
try testSet.add(blank, esp, truth: LabeledPhoto.other)
check(testSet.accuracy == 0.5 && TestSet(folder: testFolder).photos.map(\.id) == testSet.photos.map(\.id), "labeled photos are kept")
let zip = try testSet.export()
check(try Data(contentsOf: zip).starts(with: "PK".utf8), "share labeled photos as one zip file")
testSet.delete(testSet.photos[0])
let left = try FileManager.default.contentsOfDirectory(atPath: testFolder.path)
check(testSet.accuracy == 1 && left.count == 2, "delete one photo")
testSet.deleteAll()
check(testSet.photos.isEmpty && !FileManager.default.fileExists(atPath: testFolder.path), "delete every photo")

// Pin names over a board
for id in ["arduino-uno", "arduino-leonardo", "arduino-mega-2560", "arduino-nano", "esp32", "pico", "rpi-4-b", "rpi-3-a-plus", "rpi-zero"] {
    let layout = PinLayout.find(id)!, board = Controller.find(id)!
    check(layout.pins.allSatisfy { (0...1).contains($0.x) && (0...1).contains($0.y) }, "\(id) pins are on the board")
    check(Set(layout.pins.map { "\($0.x) \($0.y)" }).count == layout.pins.count, "\(id) pins don't overlap")
    let named = Set(layout.pins.compactMap { board.pin($0.name) })
    check(board.digital.union(board.analog).subtracting(named).isEmpty, "\(id) has every pin the wiring checker knows")
}
check(PinLayout.find("servo") == nil, "no pin positions for other parts")
let flat = BoardPose(box: CGRect(x: 0.2, y: 0.3, width: 0.4, height: 0.2))
check(abs(flat.point(0.5, 0.5).x - 0.4) < 1e-9 && abs(flat.point(1, 0).y - 0.3) < 1e-9 && abs(flat.aspect - 2) < 1e-9, "positions on a flat board")
var turned = flat
turned.turn()
check(turned.corners[0] == flat.corners[3] && abs(turned.point(0, 0).x - 0.2) < 1e-9 && abs(turned.point(0, 0).y - 0.5) < 1e-9, "a quarter turn")
let tilted = BoardPose(corners: [CGPoint(x: 0.3, y: 0.2), CGPoint(x: 0.7, y: 0.2), CGPoint(x: 0.9, y: 0.8), CGPoint(x: 0.1, y: 0.8)])
check(tilted.point(0.5, 0.5).x == 0.5 && tilted.point(0.5, 0.5).y < 0.5 && abs(tilted.point(1, 1).x - 0.9) < 1e-9, "the far half of a tilted board looks smaller")
let square = PoseFinder.smallestRectangle(around: [CGPoint(x: 0.5, y: 0.1), CGPoint(x: 0.9, y: 0.5), CGPoint(x: 0.5, y: 0.9), CGPoint(x: 0.1, y: 0.5)])!
check(abs(hypot(square[0].x - square[1].x, square[0].y - square[1].y) - 0.5657) < 0.01, "a rotated outline")
let right = Reading.undoRotation(rect, radians: -.pi / 2)
check(abs(right.minX - 0.2) < 0.00001 && abs(right.minY - 0.6) < 0.00001, "clockwise photo rotation")
let restoredBox = Reading.undoRotation(right, radians: .pi / 2)
check(abs(restoredBox.minX - rect.minX) < 0.00001 && abs(restoredBox.minY - rect.minY) < 0.00001, "inverse rotation")
check(HeaderMap.raspberryPi.rows.count == 20, "Pi header size")
check(HeaderMap.raspberryPi.rows[5].0 == "GPIO 17", "Pi physical pin 11")
check(HeaderMap.esp32DevKit.rows.count == 19, "DevKitC V4 header size")
check(HeaderMap.esp32DevKit.rows.last?.1 == "CLK · Flash", "DevKitC J3 pin 19")
check(HeaderMap.pico.rows.count == 20 && HeaderMap.pico.number(0, left: false) == 40 && HeaderMap.pico.number(19, left: false) == 21, "Pico pins run down one side and up the other")
check(HeaderMap.raspberryPi.number(5, left: true) == 11 && HeaderMap.raspberryPi.number(5, left: false) == 12, "Pi pins alternate sides")
check(profiles.filter { $0.pinout != nil || HeaderMap(board: $0) != nil }.count == 21, "pinout coverage")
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
try await checkBuild(profiles) { check($0, $1) }
print("Passed \(checks) checks across \(profiles.count) profiles.")
