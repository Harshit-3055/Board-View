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
    check(projects.count == 12 && Set(projects.map(\.id)).count == 12, "built-in projects")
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
        // The code must use the pins in the wiring list.
        let pins = project.wires.filter { $0.to == project.controller && Controller.supplies[$0.toPin] == nil && $0.toPin != "GND" }.map(\.toPin)
        check(pins.filter { !["A4", "A5", "D11", "D12", "D13"].contains($0) }.allSatisfy { pin in
            let number = pin.replacingOccurrences(of: "GPIO", with: "").replacingOccurrences(of: "D", with: "")
            return project.code.range(of: "\\b\(number)\\b", options: .regularExpression) != nil
        }, "\(project.id) code matches its wiring")
    }

    // Matching parts to projects
    let radar = projects.first { $0.id == "sonar-sweep" }!
    check(radar.missing(from: ["arduino-uno": 1, "hc-sr04": 1, "servo": 1]).isEmpty, "ready to build")
    check(radar.missing(from: ["arduino-nano": 1, "hc-sr04": 1, "servo": 1]).isEmpty, "a Nano can replace an Uno")
    check(radar.missing(from: ["arduino-uno": 1, "servo": 1]) == [.init(id: "hc-sr04", count: 1)], "one part away")
    let robot = projects.first { $0.id == "line-follower" }!
    check(robot.missing(from: ["arduino-uno": 1, "motor-driver": 1, "tcrt5000": 1]) == [.init(id: "tcrt5000", count: 1)], "two of the same part")
    check(robot.matches("line following robot") && robot.matches("I want to build a line follower") && !robot.matches("plant watering"), "search by idea")

    // Wiring mistakes
    func plan(_ controller: String, _ parts: [(String, String?)], _ wires: [(String, String, String, String)]) -> WiringCheck {
        let list = [Project.Part(ref: "board", board: controller, name: controller, quantity: 1, note: nil)]
            + parts.map { Project.Part(ref: $0.0, board: $0.1, name: $0.0, quantity: 1, note: nil) }
        return WiringCheck(Project(id: "t", title: "t", summary: "", level: .beginner, minutes: 1, controller: "board", alternatives: nil, parts: list,
            wires: wires.map { .init(part: $0.0, pin: $0.1, to: $0.2, toPin: $0.3) }, steps: ["a"], libraries: [], code: ""), catalog: catalog)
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
    check(!plan("rpi-5", [("s", "dht11")], power).isSupported, "unsupported controllers aren't called checked")

    // The app's key
    check(GeminiKey.clean("PASTE-YOUR-GEMINI-KEY-HERE") == nil && GeminiKey.clean(" \n") == nil, "placeholder isn't a key")
    check(GeminiKey.clean("  abcdefghijklmnopqrstuvwxyz\n") == "abcdefghijklmnopqrstuvwxyz", "ignore stray spaces around the key")

    // AI replies
    func reply(_ wires: String, build: Bool = true) -> Data {
        let answer = """
        {"can_build":\(build),"reason":"\(build ? "" : "That's a poem.")","title":"Fan","summary":"s","level":"Beginner","minutes":30,"controller":"board",
        "parts":[{"ref":"board","catalog_id":"arduino-uno","name":"Uno","quantity":1,"note":""},{"ref":"temp","catalog_id":"dht11","name":"DHT11","quantity":1,"note":""},{"ref":"fan","catalog_id":"none","name":"Fan","quantity":1,"note":"5 V"}],
        "wires":[\(wires)],"steps":["Connect it."],"libraries":[],"code":"void setup() {}"}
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
    func failure(_ code: Int, _ body: String = "") async -> GeminiError? {
        if case .failure(let error) = await run([(code, Data(body.utf8))]).0 { return error as? GeminiError }; return nil
    }
    let codes = [await failure(400, "[{\"reason\": \"API_KEY_INVALID\"}]"), await failure(403), await failure(429), await failure(503), await failure(400)]
    check(codes == [.badKey, .blocked, .limit, .busy, .unreadable], "clear errors")
}
