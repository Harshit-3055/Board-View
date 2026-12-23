import Foundation

/// Checks for the Build tab: owned parts, wiring rules, built-in projects and AI replies.
@MainActor func checkBuild(_ profiles: [Board], check: (Bool, String) -> Void) async throws {
    let catalog = Catalog(profiles: profiles)
    let projects = try JSONDecoder().decode([Project].self,
        from: Data(contentsOf: URL(fileURLWithPath: "Board View/Resources/Projects.json")))

    // Owned parts
    let domain = "BoardViewTests.\(UUID().uuidString)"
    let defaults = UserDefaults(suiteName: domain)!
    defer { defaults.removePersistentDomain(forName: domain) }
    let kit = Kit(defaults: defaults)
    kit.add("arduino-uno"); kit.add("servo"); kit.add("servo")
    check(kit.count("servo") == 2 && kit.items.map(\.id) == ["servo", "arduino-uno"], "count parts, newest first")
    kit.remove("arduino-uno"); kit.remove("arduino-uno")
    check(kit.count("arduino-uno") == 0 && Kit(defaults: defaults).counts == ["servo": 2], "parts are kept between launches")
    kit.set("servo", to: 1000)
    check(kit.count("servo") == Kit.limit, "sensible maximum")

    // Pin names
    check(catalog["motor-driver"]!.pinNames.isSuperset(of: ["12V", "VS", "IN1", "IN3", "IN4", "ENB", "OUT2"]), "ranges and lists of pins")
    check(catalog["servo"]!.pinNames.isSuperset(of: ["BROWN", "BLACK", "RED", "ORANGE", "WHITE"]), "wire colors")
    let uno = Controller.find("arduino-uno")!, esp = Controller.find("esp32")!, node = Controller.find("esp8266")!
    check(["7", "D7", "~D7", "pin 7"].allSatisfy { uno.pin($0) == "D7" }, "Arduino pin spellings")
    check(uno.pin("SDA") == "A4" && uno.pin("3V3") == "3.3V" && uno.pin("D14") == nil && uno.pin("GND 2") == "GND", "Uno pins")
    check(["GPIO21", "IO21", "D21", "21", "SDA"].allSatisfy { esp.pin($0) == "GPIO21" } && esp.pin("GPIO6") == nil, "ESP32 pins")
    check(node.pin("GPIO5") == "D1" && node.pin("D9") == nil, "NodeMCU pins")
    check(Controller.ids.allSatisfy { Controller.find($0) != nil && catalog[$0] != nil }, "controllers are in the catalog")
    check(ModuleRule.all.allSatisfy { id, rule in
        guard let names = catalog[id]?.pinNames else { return false }
        return rule.outputs.union(rule.analog).union(rule.pwm).allSatisfy(names.contains)
    }, "module rules use the catalog's pin names")

    // Built-in projects
    check(projects.count == 18 && Set(projects.map(\.id)).count == 18, "built-in projects")
    for project in projects {
        let result = WiringCheck(project, catalog: catalog)
        check(result.isSupported && result.stops.isEmpty, "\(project.id) wiring: \(result.stops.map(\.text))")
        check(result.cautions.isEmpty, "\(project.id) cautions: \(result.cautions.map(\.text))")
        check(project.parts.allSatisfy { $0.board == nil || catalog[$0.board!] != nil }, "\(project.id) parts")
        check(Set(project.parts.map(\.ref)).count == project.parts.count && project.steps.count >= 4, "\(project.id) structure")
        check((project.alternatives ?? []).allSatisfy { other in
            let board = Controller.find(other)!
            return project.wires.filter { $0.to == project.controller }.allSatisfy { board.pin($0.toPin) != nil }
        }, "\(project.id) alternatives have the same pins")
        check(project.recognizingBasics() == project, "\(project.id) links its basic parts to the catalog")
        // Moving any signal wire to a free pin must be noticed, so the code and the wiring can't drift apart.
        let board = Controller.find(project.controllerPart?.board)!
        let free = board.digital.subtracting(project.wires.compactMap { board.pin($0.toPin) }).filter { board.avoid[$0] == nil && $0 != board.light }.sorted().first { !Sketch(project.code, language: board.language).mentions($0, on: board) }!
        for index in project.wires.indices where project.wires[index].to == project.controller && !["5V", "3.3V", "GND"].contains(project.wires[index].toPin) {
            var wires = project.wires
            wires[index] = .init(part: wires[index].part, pin: wires[index].pin, to: wires[index].to, toPin: free)
            let changed = Project(id: "x", title: "x", summary: "", level: .beginner, minutes: 1, controller: project.controller, alternatives: nil, parts: project.parts, wires: wires, steps: ["a"], libraries: [], code: project.code)
            check(!WiringCheck(changed, catalog: catalog).issues.isEmpty, "\(project.id) wire \(index) on the wrong pin")
        }
    }

    // Matching parts to projects
    let radar = projects.first { $0.id == "sonar-sweep" }!
    check(radar.missing(from: ["arduino-uno": 1, "hc-sr04": 1, "servo": 1, "jumper-wires": 1]).isEmpty, "ready to build")
    check(radar.missing(from: ["arduino-nano": 1, "hc-sr04": 1, "servo": 1, "jumper-wires": 1]).isEmpty, "a Nano can replace an Uno")
    check(radar.missing(from: ["arduino-uno": 1, "servo": 1, "jumper-wires": 1]) == [.init(id: "hc-sr04", count: 1)], "one part away")
    let robot = projects.first { $0.id == "line-follower" }!
    let car = ["arduino-uno": 1, "motor-driver": 1, "tcrt5000": 1, "dc-motor": 2, "battery-pack": 1, "jumper-wires": 1]
    check(robot.missing(from: car) == [.init(id: "tcrt5000", count: 1)], "two of the same part")
    check(robot.extras.map(\.name) == ["Robot frame with wheels"], "things outside the catalog are still listed")
    let lights = projects.first { $0.id == "pi-traffic-light" }!
    check(lights.missing(from: ["rpi-zero-w": 1, "breadboard": 1, "led": 1, "resistor": 1, "jumper-wires": 1]).isEmpty, "one pack of LEDs is enough, and any Pi works")
    check(lights.missing(from: ["rpi-zero-w": 1]).map(\.id) == ["led", "resistor", "breadboard", "jumper-wires"], "basic parts are counted")
    func named(_ name: String) -> Project.Part { .init(ref: "x", board: nil, name: name, quantity: 1, note: nil) }
    let words = ["Red LED": "led", "LEDs": "led", "10k resistor": "resistor", "Mini breadboard": "breadboard", "Male jumper wires": "jumper-wires", "DC motor": "dc-motor", "9 V battery": "battery-pack", "Push button": "push-button"]
    check(words.allSatisfy { named($0.key).basic == $0.value }, "recognize basic parts by name")
    check(["LED strip", "Stepper motor", "Motor driver board", "Battery charger", "Cardboard box", "Handled cup"].allSatisfy { named($0).basic == nil }, "don't guess at other parts")
    check(robot.matches("line following robot") && robot.matches("I want to build a line follower") && !robot.matches("plant watering"), "search by idea")

    // Wiring mistakes
    func plan(_ controller: String, _ parts: [(String, String?)], _ wires: [(String, String, String, String)], code: String = "") -> WiringCheck {
        let list = [Project.Part(ref: "board", board: controller, name: controller, quantity: 1, note: nil)]
            + parts.map { Project.Part(ref: $0.0, board: $0.1, name: $0.0, quantity: 1, note: nil) }
        return WiringCheck(Project(id: "t", title: "t", summary: "", level: .beginner, minutes: 1, controller: "board", alternatives: nil, parts: list,
            wires: wires.map { .init(part: $0.0, pin: $0.1, to: $0.2, toPin: $0.3) }, steps: ["a"], libraries: [], code: code), catalog: catalog)
    }
    func stops(_ result: WiringCheck, _ text: String) -> Bool { result.stops.contains { $0.text.contains(text) } }
    let power = [("s", "VCC", "board", "5V"), ("s", "GND", "board", "GND")]
    check(plan("arduino-uno", [("s", "hc-sr04")], power + [("s", "Trig", "board", "D9"), ("s", "Echo", "board", "D10")]).issues.isEmpty, "correct wiring passes")
    check(stops(plan("arduino-uno", [("s", "hc-sr04")], power + [("s", "Trig", "board", "D9"), ("s", "Echo", "board", "D9")]), "used 2 times"), "one pin used twice")
    check(stops(plan("arduino-uno", [("s", "hc-sr04")], power + [("s", "Trig", "board", "D42")]), "no pin called D42"), "a pin that doesn't exist")
    check(stops(plan("arduino-uno", [("s", "nrf24l01")], power), "damaged by 5V"), "5 V into a 3.3 V part")
    check(stops(plan("arduino-uno", [("s", "gsm")], power), "damaged by 5V"), "GSM supply")
    check(stops(plan("esp32", [("s", "hc-sr04")], power + [("s", "Echo", "board", "GPIO18")]), "voltage divider"), "5 V signal into a 3.3 V board")
    check(!stops(plan("esp32", [("s", "pir")], power + [("s", "OUT", "board", "GPIO18")]), "voltage divider"), "PIR output is safe")
    check(stops(plan("arduino-uno", [("s", "hc-sr04")], [("s", "VCC", "board", "3.3V"), ("s", "GND", "board", "GND")]), "too low"), "supply too low")
    check(stops(plan("arduino-uno", [("s", "gas-sensor")], power + [("s", "AO", "board", "D4")]), "analog pin"), "analog signal on a digital pin")
    check(stops(plan("arduino-uno", [("s", "dht11")], [("s", "VCC", "board", "5V"), ("s", "DATA", "board", "D2")]), "no ground"), "missing ground")
    check(stops(plan("arduino-uno", [("s", "dht11")], [("s", "GND", "board", "GND"), ("s", "DATA", "board", "D2")]), "no power"), "missing power")
    check(stops(plan("arduino-uno", [("s", "dht11")], [("s", "VCC", "board", "GND")]), "short circuit"), "short circuit")
    check(stops(plan("arduino-uno", [("s", "stepper-motor")], [("s", "Orange", "board", "D8")]), "driver board"), "motor on a board pin")
    check(stops(plan("arduino-uno", [("s", "servo")], [("s", "Red", "board", "D5"), ("s", "Brown", "board", "GND")]), "supply pin"), "servo powered from a signal pin")
    check(stops(plan("esp32", [("s", "servo")], [("s", "Red", "board", "5V"), ("s", "Brown", "board", "GND"), ("s", "Orange", "board", "GPIO34")]), "only read"), "output on an input-only pin")
    check(stops(plan("arduino-uno", [("s", "dht11")], power + [("ghost", "OUT", "board", "D3")]), "isn't in the parts list"), "unknown part")
    check(plan("arduino-uno", [("s", "relay")], power + [("s", "IN", "board", "D4")]).cautions.contains { $0.text.contains("Mains") }, "relay warning")
    check(plan("arduino-uno", [("s", "motor-driver")], [("s", "GND", "board", "GND"), ("s", "12V", "board", "VIN"), ("s", "ENA", "board", "D4")]).cautions.contains { $0.text.contains("PWM") }, "speed needs PWM")
    check(!plan("jetson-nano", [("s", "dht11")], power).isSupported, "unsupported controllers aren't called checked")

    // Mistakes that leave a project dead or unsafe even though every wire looks fine
    let sonar = power + [("s", "Trig", "board", "D9")]
    check(stops(plan("arduino-uno", [("s", "hc-sr04")], sonar), "connected to Echo"), "a missing signal wire")
    check(plan("arduino-uno", [("s", "hc-sr04")], power).stops.count == 2, "power but no signals")
    check(!stops(plan("arduino-uno", [("s", "hc-sr04")], power + [("s", "T", "board", "D9"), ("s", "E", "board", "D10")]), "connected to"), "unfamiliar labels aren't called missing")
    func screen(_ name: String, _ sda: String, _ scl: String) -> [(String, String, String, String)] {
        [(name, "VCC", "board", "3.3V"), (name, "GND", "board", "GND"), (name, "SDA", "board", sda), (name, "SCL", "board", scl)]
    }
    check(stops(plan("arduino-uno", [("s", "ssd1306")], screen("s", "D7", "D8")), "has to go to A4"), "a screen on the wrong pins")
    check(plan("arduino-uno", [("s", "ssd1306")], screen("s", "A4", "A5")).issues.isEmpty, "a screen on the right pins")
    check(stops(plan("esp32", [("s", "ssd1306")], screen("s", "GPIO17", "GPIO16")), "has to go to GPIO21"), "ESP32 screen on other pins")
    check(plan("esp32", [("s", "ssd1306")], screen("s", "GPIO17", "GPIO16"), code: "void setup() { Wire.begin(17, 16); }").issues.isEmpty, "the code can move the ESP32's I2C pins")
    check(plan("pico", [("s", "ssd1306")], screen("s", "GP16", "GP17"), code: "bus = I2C(0, sda=Pin(16), scl=Pin(17))").issues.isEmpty, "and the Pico's")
    let reader = [("s", "3.3V", "board", "3.3V"), ("s", "GND", "board", "GND"), ("s", "SDA", "board", "D10"), ("s", "MOSI", "board", "D11"), ("s", "MISO", "board", "D12"), ("s", "RST", "board", "D9")]
    check(plan("arduino-uno", [("s", "rc522")], reader + [("s", "SCK", "board", "D13")]).issues.isEmpty, "card reader")
    check(stops(plan("arduino-uno", [("s", "rc522")], reader + [("s", "SCK", "board", "D8")]), "has to go to D13"), "SPI on the wrong pin")
    let pair = screen("a", "A4", "A5") + screen("b", "A4", "A5"), both = [("a", "ssd1306"), ("b", "ssd1306")] as [(String, String?)]
    check(stops(plan("arduino-uno", both, pair), "address 0x3C"), "two screens at one address")
    let twice = plan("arduino-uno", both, pair, code: "one.begin(SSD1306_SWITCHCAPVCC, 0x3C); two.begin(SSD1306_SWITCHCAPVCC, 0x3D);")
    check(twice.stops.isEmpty && twice.cautions.contains { $0.text.contains("0x3D") }, "two addresses are fine")
    check(plan("arduino-uno", [("a", "ssd1306"), ("b", "mpu6050")], pair).issues.isEmpty, "different modules share the bus")
    let light = [("LED", "Long leg", "board", "D9"), ("LED", "Short leg", "board", "GND")]
    check(stops(plan("arduino-uno", [("LED", nil)], light), "resistor") && stops(plan("arduino-uno", [("LED", "led")], light), "resistor"), "an LED without a resistor")
    check(plan("arduino-uno", [("LED", "led"), ("r", "resistor")], [("r", "End 1", "board", "D9"), ("r", "End 2", "LED", "Anode"), ("LED", "Cathode", "board", "GND")]).issues.isEmpty, "an LED with one")
    check(plan("arduino-uno", [("LED", "led"), ("r", "resistor")], [("LED", "Anode", "board", "D9"), ("LED", "Cathode", "r", "End 1"), ("r", "End 2", "board", "GND")]).issues.isEmpty, "the resistor can be on either side")
    check(stops(plan("arduino-uno", [("Water pump", nil)], [("Water pump", "+", "board", "D9"), ("Water pump", "-", "board", "GND")]), "driver board"), "a pump on a board pin")
    check(stops(plan("arduino-uno", [("m", "dc-motor")], [("m", "Lead 1", "board", "D9")]), "driver board"), "a motor on a board pin")
    let button = [("s", "Leg 1", "board", "D2"), ("s", "Leg 2", "board", "GND")]
    check(plan("arduino-uno", [("s", "push-button")], button, code: "pinMode(2, INPUT_PULLUP);").issues.isEmpty, "a button")
    check(stops(plan("arduino-uno", [("s", "push-button")], [button[0]]), "connected to Leg 2"), "half a button")

    // The code and the wiring have to agree
    let heat = power + [("s", "DATA", "board", "D2")]
    func code(_ text: String, _ board: String = "arduino-uno", _ wires: [(String, String, String, String)]? = nil, _ part: String = "dht11") -> WiringCheck { plan(board, [("s", part)], wires ?? heat, code: text) }
    check(stops(code("#include <DHT.h>\nDHT dht(3, DHT11); // pin 2"), "doesn't use D2"), "the code uses another pin")
    check(code("const int SENSOR = 2;\nDHT dht(SENSOR, DHT11);").issues.isEmpty, "a named pin")
    check(stops(code("DHT dht(3, DHT11);\nvoid loop() { delay(2); }"), "doesn't use D2"), "a delay isn't a pin")
    check(code("for (int pin = 2; pin < 5; pin++) pinMode(pin, INPUT);").issues.isEmpty, "a loop over pins")
    check(code("DHT dht(2, DHT11); void setup() { pinMode(7, OUTPUT); pinMode(LED_BUILTIN, OUTPUT); }").cautions.map(\.text) == ["The code uses D7, but nothing in the wiring list is connected to it."], "a pin with no wire")
    let nodeWires = [("s", "VCC", "board", "3.3V"), ("s", "GND", "board", "GND"), ("s", "DATA", "board", "D1")]
    check(code("DHT dht(D1, DHT11);", "esp8266", nodeWires).issues.isEmpty && code("DHT dht(5, DHT11);", "esp8266", nodeWires).issues.isEmpty, "NodeMCU pins have two names")
    check(stops(code("DHT dht(1, DHT11);", "esp8266", nodeWires), "doesn't use D1"), "GPIO 1 isn't D1")
    let soil = [("s", "VCC", "board", "3.3V"), ("s", "GND", "board", "GND"), ("s", "AO", "board", "GPIO4")]
    check(stops(code("#include <WiFi.h>\nint v = analogRead(4);", "esp32", soil, "soil-moisture"), "while Wi-Fi is on"), "ESP32 analog pin with Wi-Fi")
    check(code("int v = analogRead(4);", "esp32", soil, "soil-moisture").issues.isEmpty, "the same pin without Wi-Fi")

    // Raspberry Pi and Pico
    let pi = Controller.find("rpi-4-b")!, pico = Controller.find("pico")!
    check(pi.pin("GPIO17") == "GPIO17" && pi.pin("SDA") == "GPIO2" && pi.pin("Pin 11") == nil && pi.pin("VIN") == nil && pi.pin("GPIO28") == nil, "Raspberry Pi pins")
    check(pico.pin("GP15") == "GP15" && pico.pin("A0") == "GP26" && pico.pin("VBUS") == "5V" && pico.pin("GP23") == nil, "Pico pins")
    check(Controller.raspberryPis.allSatisfy { catalog[$0] != nil && HeaderMap(board: catalog[$0]!) == .raspberryPi }, "every Pi is in the catalog")
    check(stops(plan("rpi-4-b", [("s", "hc-sr04")], power + [("s", "Trig", "board", "GPIO23"), ("s", "Echo", "board", "GPIO24")]), "voltage divider"), "5 V into a Raspberry Pi")
    check(stops(plan("rpi-4-b", [("s", "ldr")], [("s", "VCC", "board", "3.3V"), ("s", "GND", "board", "GND"), ("s", "AO", "board", "GPIO4")]), "analog pin"), "a Raspberry Pi has no analog pins")
    check(code("from gpiozero import LED\nled = LED(\"GPIO17\")  # 27", "rpi-4-b", [("s", "Either end", "board", "GPIO17")], "resistor").issues.isEmpty, "pin names in quotes")

    // Saved projects
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent(domain)
    defer { try? FileManager.default.removeItem(at: folder) }
    var file = ProjectFile(url: folder.appendingPathComponent("Projects.json"))
    check(file.load().isEmpty, "nothing saved yet")
    try file.save([radar])
    var entries = try JSONSerialization.jsonObject(with: Data(contentsOf: file.url)) as! [Any]
    entries.append(["id": "future", "title": "From a newer version"])
    try JSONSerialization.data(withJSONObject: entries).write(to: file.url)
    check(file.load() == [radar], "one unreadable project doesn't hide the others")
    try file.save([robot, radar])
    check(String(decoding: try Data(contentsOf: file.url), as: UTF8.self).contains("From a newer version") && file.load() == [robot, radar], "and it isn't erased by the next save")
    try Data("not json".utf8).write(to: file.url)
    check(file.load().isEmpty && (try? Data(contentsOf: folder.appendingPathComponent("Projects.damaged.json"))) == Data("not json".utf8), "a damaged file is set aside")

    // Reading aloud, the code file and help
    check(Speech.spoken("Connect Trig on the Ultrasonic sensor to D9.") == "Connect Trig on the Ultrasonic sensor to D 9.", "pins are read as a letter and a number")
    check(Speech.spoken("Connect VCC on the sensor to 5V.") == "Connect V C C on the sensor to 5 volts.", "voltages are read in full")
    check(Speech.spoken("Connect GND to GND.") == "Connect ground to ground." && Speech.spoken("Use GPIO17.") == "Use G P I O 17.", "ground and GPIO")
    check(Speech.spoken("Connect + on the Battery pack to 12V on the driver.") == "Connect plus on the Battery pack to 12 volts on the driver.", "plus signs")
    check(robot.wireInstructions.count == robot.wires.count && robot.wireInstructions[14].text == "Connect + on the Battery pack, 7 to 9 V to 12V on the L298N motor driver.", "wires as instructions")
    let codeFile = try radar.writeCode(to: folder)
    let written = try String(contentsOf: codeFile, encoding: .utf8)
    check(codeFile.lastPathComponent == "Sweeping_radar.ino" && written == radar.code, "a file for the Arduino IDE")
    check(try projects.first { $0.id == "pico-dimmer" }!.writeCode(to: folder).lastPathComponent == "Dimmer_knob.py", "a file for Thonny")
    let hints = radar.commonChecks(loose: [radar.wires[2]], catalog: catalog)
    check(hints[0].title == "One wire isn't ticked" && hints[0].action.contains("Trig"), "a loose wire comes first")
    check(!radar.commonChecks(loose: radar.wires, catalog: catalog).contains { $0.title.contains("ticked") }, "no ticks at all means they weren't used")
    check(projects.allSatisfy { $0.commonChecks(loose: [], catalog: catalog).count >= 2 }, "every project has something to try")
    check(profiles.allSatisfy { board in PinLayout.find(board.id)?.pins.allSatisfy { !PinRoles.describe($0.name, on: board.id).isEmpty } ?? true }, "every pin has a description")
    check(PinRoles.describe("D9", on: "arduino-uno") == "Digital pin, PWM for dimming and speed.", "what D9 does")
    check(PinRoles.describe("GPIO34", on: "esp32").hasPrefix("Digital input only, analog input."), "what GPIO34 does")

    // Simulator files
    for project in projects {
        guard let simulation = Simulation(project) else { check(["rpi-4-b"].contains(project.controllerPart?.board), "\(project.id) can't be simulated"); continue }
        let diagram = try JSONSerialization.jsonObject(with: Data(simulation.diagram.utf8)) as! [String: Any]
        let ids = Set((diagram["parts"] as! [[String: Any]]).map { $0["id"] as! String })
        let ends = (diagram["connections"] as! [[Any]]).flatMap { [$0[0] as! String, $0[1] as! String] }
        check(ends.allSatisfy { ids.contains(String($0.prefix { $0 != ":" })) } && !ends.isEmpty, "\(project.id) simulator wires")
        check(!simulation.code.contains("DHT11)") || project.controllerPart?.board == "pico", "\(project.id) simulator code")
    }
    let radarFiles = Simulation(radar)!
    check(radarFiles.diagram.contains("\"part1:TRIG\"") && radarFiles.diagram.contains("\"board:11\"") && radarFiles.page.absoluteString.hasSuffix("arduino-uno"), "radar in the simulator")
    check(Simulation(projects.first { $0.id == "room-weather" }!)!.libraries == "DHT sensor library\nAdafruit SSD1306", "library names without the maker")
    check(Simulation(projects.first { $0.id == "plant-alarm" }!)!.notes.contains { $0.contains("knob") }, "say when a part is replaced")
    check(Simulation.ohms("4.7 kΩ resistor") == "4700" && Simulation.ohms("220 Ω resistor for red") == "220", "resistor values")

    // The app's key
    check(GeminiKey.clean("PASTE-YOUR-GEMINI-KEY-HERE") == nil && GeminiKey.clean(" \n") == nil, "placeholder isn't a key")
    check(GeminiKey.clean("  abcdefghijklmnopqrstuvwxyz\n") == "abcdefghijklmnopqrstuvwxyz", "ignore stray spaces around the key")

    // AI replies
    func reply(_ wires: String, build: Bool = true) -> Data {
        let answer = """
        {"can_build":\(build),"reason":"\(build ? "" : "That's a poem.")","title":"Fan","summary":"s","level":"Beginner","minutes":30,"controller":"board",
        "parts":[{"ref":"board","catalog_id":"arduino-uno","name":"Uno","quantity":1,"note":""},{"ref":"temp","catalog_id":"dht11","name":"DHT11","quantity":1,"note":""},{"ref":"fan","catalog_id":"none","name":"Fan","quantity":1,"note":"5 V"}],
        "wires":[\(wires)],"steps":["Connect it."],"libraries":[],"code":"DHT dht(2, DHT11); void setup() {}"}
        """
        let body: [String: Any] = ["status": "completed", "steps": [["type": "thought"], ["type": "model_output", "content": [["type": "text", "text": answer]]]]]
        return try! JSONSerialization.data(withJSONObject: body)
    }
    func wire(_ a: String, _ b: String) -> String { "{\"part\":\"temp\",\"pin\":\"\(a)\",\"to\":\"board\",\"to_pin\":\"\(b)\"}" }
    let good = [wire("VCC", "5V"), wire("GND", "GND"), wire("DATA", "D2")].joined(separator: ",")
    let bad = [wire("VCC", "5V"), wire("GND", "GND"), wire("DATA", "D77")].joined(separator: ",")
    let parsed = try Gemini.project(from: reply(good), idea: "fan", catalog: catalog)
    check(parsed.isGenerated && parsed.parts.map(\.board) == ["arduino-uno", "dht11", nil] && parsed.parts[2].note == "5 V", "read an AI project")
    check((try? Gemini.project(from: Data("{}".utf8), idea: "", catalog: catalog)) == nil, "reject an empty reply")
    do { _ = try Gemini.project(from: reply("", build: false), idea: "", catalog: catalog); check(false, "declined idea") }
    catch let error as GeminiError { check(error == .declined("That's a poem."), "declined idea") }

    final class Server: @unchecked Sendable {
        var replies: [(Int, Data)]; var bodies = [[String: Any]]()
        init(_ replies: [(Int, Data)]) { self.replies = replies }
        func send(_ request: URLRequest) -> (Data, URLResponse) {
            if let body = request.httpBody { bodies.append(try! JSONSerialization.jsonObject(with: body) as! [String: Any]) }
            let next = replies.count > 1 ? replies.removeFirst() : replies[0]
            return (next.1, HTTPURLResponse(url: request.url!, statusCode: next.0, httpVersion: nil, headerFields: nil)!)
        }
    }
    func run(_ replies: [(Int, Data)]) async -> (Result<Project, Error>, Server) {
        let server = Server(replies)
        let gemini = Gemini(key: "k", catalog: catalog, send: { server.send($0) })
        do { return (.success(try await gemini.plan("a fan", kit: ["servo": 2])), server) } catch { return (.failure(error), server) }
    }
    let (plain, one) = await run([(200, reply(good))])
    check((try? plain.get()) != nil && one.bodies.count == 1, "good wiring needs one request")
    check(one.bodies[0]["store"] as? Bool == false && (one.bodies[0]["system_instruction"] as! String).contains("2 x servo"), "nothing stored, owned parts included")
    let (fixed, two) = await run([(200, reply(bad)), (200, reply(good))])
    check(try WiringCheck(fixed.get(), catalog: catalog).stops.isEmpty && two.bodies.count == 2, "mistakes are sent back once")
    check((two.bodies[1]["input"] as! String).contains("no pin called D77"), "the AI is told what is wrong")
    let (stubborn, three) = await run([(200, reply(bad))])
    check(try !WiringCheck(stubborn.get(), catalog: catalog).stops.isEmpty && three.bodies.count == 2, "remaining mistakes stay visible")
    let (moved, four) = await run([(429, Data()), (200, reply(good))])
    check((try? moved.get()) != nil && four.bodies.map { $0["model"] as! String } == Array(Gemini.models.prefix(2)), "try the next model at a limit")
    // Help with a project that doesn't work
    let advice = #"{"summary":"The Echo wire is loose.","checks":[{"title":"Echo","action":"Push the wire into D12.","result":"The distance changes."}]}"#
    let envelope = try JSONSerialization.data(withJSONObject: ["status": "completed", "steps": [["type": "model_output", "content": [["type": "text", "text": advice]]]]] as [String: Any])
    let desk = Server([(503, Data()), (200, envelope)])
    let diagnosis = try await Gemini(key: "k", catalog: catalog, send: { desk.send($0) }).diagnose("It always shows 0", project: radar, unticked: ["Echo to D12"])
    check(diagnosis.checks.count == 1 && desk.bodies.count == 2, "read a diagnosis, trying the next model when one is busy")
    let question = desk.bodies[1]["input"] as! String
    check(question.contains("It always shows 0") && question.contains("Echo to D12") && question.contains("sonar"), "the question includes the project and the loose wires")

    func failure(_ code: Int, _ body: String = "") async -> GeminiError? {
        if case .failure(let error) = await run([(code, Data(body.utf8))]).0 { return error as? GeminiError }; return nil
    }
    let codes = [await failure(400, "[{\"reason\": \"API_KEY_INVALID\"}]"), await failure(403), await failure(429), await failure(503), await failure(400)]
    check(codes == [.badKey, .blocked, .limit, .busy, .unreadable], "clear errors")
}
