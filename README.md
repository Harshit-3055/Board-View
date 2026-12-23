<p align="center">
  <img src="Board%20View/Assets.xcassets/AppIcon.appiconset/AppIcon.png" width="112" alt="Board View app icon">
</p>

<h1 align="center">Board View</h1>

<p align="center">
  Point your iPhone at a board, sensor or module to identify it, then find out what you can build with it.
</p>

<p align="center">
  <img src="https://img.shields.io/badge/iOS-17%2B-6BF8AD?style=flat-square&labelColor=0B0D0F" alt="iOS 17 or later">
  <img src="https://img.shields.io/badge/SwiftUI-Core%20ML%20%2B%20Vision-6BF8AD?style=flat-square&labelColor=0B0D0F" alt="SwiftUI, Core ML and Vision">
  <img src="https://img.shields.io/badge/dependencies-none-6BF8AD?style=flat-square&labelColor=0B0D0F" alt="No dependencies">
</p>

There's also a [website version](https://github.com/Harshit-3055/board-view-web), which scans parts in the browser on phones and computers. Harshit Agrawal made the app and the website, and Shreya Singh trained the recognition model.

**Jump to:** [Features](#features) · [Getting started](#getting-started) · [Scanning](#how-scanning-works) · [Build tab](#how-the-build-tab-works) · [Gemini](#how-gemini-plans-a-project) · [Wiring checker](#the-wiring-checker) · [Accuracy](#accuracy) · [Code](#project-structure)

## The app at a glance

```mermaid
flowchart LR
    A["Scan a part"] --> B["See what it is"]
    B --> C["Tap: I have this"]
    C --> D["My Parts"]
    D --> E["Projects you can build"]
    F["Type any idea"] --> G["Gemini plans it"]
    D --> G
    G --> H["App checks the wiring"]
    H --> I["Map, steps and code"]
    E --> I
```

| Tab | What it's for |
|---|---|
| **Scan** | Identify parts with the camera or a photo |
| **Build** | Keep track of your parts and find projects for them |
| **Catalog** | Look up 72 boards, sensors, modules and basic parts |
| **Saved** | Open your bookmarks |

## Features

- **Live scanning.** A YOLO11s detector recognizes 61 kinds of boards, sensors, modules and motors.
- **Reads the print too.** The app also reads the name on the part, which settles most look-alikes.
- **Pin names over your board.** The app finds the board's edges and direction in a frozen picture, then labels every pin on it.
- **Close-ups.** Zoom from 1× to 5×. iPhones with a macro lens switch to it for small parts.
- **Photo scanning.** Pick a picture and get every part found in it.
- **Recent scans.** The last 50 parts are listed, without their pictures.
- **Honest results.** Strong matches say "Identified". Guesses say "Possible match" and ask you to check the board.
- **Offline catalog.** 72 profiles with specs, project ideas and compatible parts. Search by name, processor or protocol.
- **Connections and pinouts.** Pin names and roles for every module, seven official Arduino PDFs, and interactive Raspberry Pi, Pico and ESP32 header maps.
- **My Parts.** Tap "I have this" after a scan, or pick parts from a list, to fill your workbench.
- **Projects.** 18 built-in projects for Arduino, ESP32, Raspberry Pi and Pico show what's ready to build and what's one part away. Each has a wiring map, steps you can tick off and starter code.
- **Plan any idea with Gemini.** Describe a project and get parts, wiring, steps and code. The app checks the wiring before you build.
- **Read aloud.** Steps and wires in large type, read out one at a time while your hands are busy.
- **Why isn't it working?** Checks worked out on the phone from your wiring and code, and Gemini for a closer look.
- **Try it without parts.** Copy a project into the free [Wokwi](https://wokwi.com) simulator.
- **Questions about a part.** On iPhones with Apple Intelligence, Apple's on-device model answers from the part's catalog page. Nothing is sent anywhere.
- **Private by design.** Frames and photos are never uploaded, and one is only kept if you answer "Is this right?". Bookmarks, parts and projects stay on the iPhone. When you ask Gemini for an idea or for help, your words, your parts list and the project you ask about are sent to Google.

## Getting started

You need a Mac with Xcode 27. There are no packages to install.

1. Clone the repository and open `Board View.xcodeproj`.
2. Select the **Board View** scheme.
3. To run on an iPhone, choose your team under **Signing & Capabilities** and set a unique bundle identifier.
4. Run the app and allow camera access.
5. Optional: [add a Gemini key](#add-a-gemini-key) to plan your own ideas. Everything else works without one.

Hold one part steady in the frame, with its printed name visible if it has one. Tap **Pause scan** to freeze a result or **View details** to open its profile.

The simulator has no rear camera, so the app opens on three pre-labeled sample scans. Use the photo button or **? → Analyze the Uno photo** to run the detector there.

## How scanning works

The app looks at a part in two ways at once: its shape, and the name printed on it.

```mermaid
flowchart LR
    A["Camera or photo"] --> B["Square image"]
    B --> C["Shape<br/>YOLO11s with Core ML"]
    B --> D["Printed name<br/>Apple Vision"]
    C --> E["Merge"]
    D --> E
    E --> F["Stabilizer"]
    F --> G["Catalog profile"]
```

It then decides how sure it is:

```mermaid
flowchart TD
    A["Part found"] --> B{"Name read<br/>from the part?"}
    B -- Yes --> C["Identified"]
    B -- No --> D{"Score of 0.75<br/>or more?"}
    D -- No --> E["Possible match"]
    D -- Yes --> F{"Another part<br/>scored almost the same?"}
    F -- No --> C
    F -- Yes --> E
```

- **The printed name wins.** Many boards look alike, so a name read from a part overrides what the detector thinks it looks like. A module's name, such as ESP8266 on a Wemos board, doesn't rename the board it sits on.
- **Camera.** The detector runs on up to 8 frames per second. Text is read about twice a second until a name is found, trying a different direction each time.
- **Photos.** The whole photo is used, with margins added to make it square. Text is read in all four directions. If nothing clear is found, the detector looks again at the middle.
- **Fast start.** Preparing the model for the Neural Engine can take half a minute on a phone, so scanning starts on the CPU and switches when it's ready. In a check on 27 photos, both gave the same names, with scores within 0.02.
- **No model.** If the model is removed, the app uses printed names only.

| Setting | Value |
|---|---|
| Minimum score, camera | 0.50 |
| Minimum score, photo | 0.40 |
| Score for "Identified" without a printed name | 0.75 |
| Matching camera frames in a row | 3 |
| Longest gap between frames | 0.8 s |
| Minimum box overlap between frames | 0.35 IoU |

These are starting values, not measured on iPhone footage.

### Pin names over the board

```mermaid
flowchart LR
    A["Frozen picture"] --> B["Find the board's<br/>four corners"]
    B --> C["Which way does<br/>the print run?"]
    C --> D["Match the known<br/>pin positions"]
    D --> E["Names on the picture"]
```

Apple Vision finds the board's outline, and the words printed on it show which way round it lies. Makers print the Nano's name in different directions, so there the app uses where the pin labels sit. If it isn't sure, it says so, and you can flip the names or drag the corners.

It knows the Arduino Uno, Leonardo, Mega and Nano, the 38-pin ESP32-DevKitC, the Raspberry Pi Pico and every Raspberry Pi with 40 pins. It works best from straight above. Other versions of a board can have different pins, so compare each name with the print.

## How the Build tab works

Every project uses one format: parts, wires, steps and code. Built-in projects come from [`Projects.json`](Board%20View/Resources/Projects.json) and work offline. Gemini fills in the same format for new ideas, so both kinds go through the same checker and look the same.

```mermaid
flowchart TD
    A["18 built-in projects"] --> C["Project<br/>parts, wires, steps, code"]
    B["Gemini's answer"] --> C
    C --> D["Wiring checker"]
    D --> E["Wiring map"]
    D --> F["Parts list"]
    D --> G["Steps to tick off"]
    D --> H["Starter code"]
    K["My Parts"] --> F
    K --> S["Ready to build, or one part away"]
    A --> S
```

<p align="center">
  <img src="docs/images/wiring-map.png" width="46%" alt="Wiring map of the line follower robot, with an Arduino Uno in the middle">
  &nbsp;
  <img src="docs/images/wire-list.png" width="42%" alt="Wire list for the card-operated lock, with matching wire colors">
</p>
<p align="center"><sub>Drawn by the app's own code: the line follower's wiring map, and the card lock's wire list.</sub></p>

**The map isn't a stored picture.** The app draws it from the parts and wires:

1. The controller goes in the middle, with the other parts on each side.
2. Parts that connect to each other stay on the same side, so no wire seems to go to the wrong place.
3. Each wire becomes a curve. Red is power, gray is ground, and other colors are signals.
4. The board artwork is drawn by code as well.

<details>
<summary><strong>The 18 built-in projects</strong></summary>

| Project | Level | Time | Main parts |
|---|---|---|---|
| Line follower robot | Intermediate | 2 h | Arduino Uno, 2 × TCRT5000, L298N |
| Parking distance alarm | Beginner | 30 min | Arduino Uno, HC-SR04, buzzer |
| Room weather display | Beginner | 40 min | Arduino Uno, DHT11, OLED |
| Thirsty plant alarm | Beginner | 30 min | Arduino Uno, soil moisture sensor, buzzer |
| Motion alarm | Beginner | 25 min | Arduino Uno, PIR sensor, buzzer |
| Automatic night light | Beginner | 25 min | Arduino Uno, light sensor, LED |
| Card-operated lock | Intermediate | 1 h | Arduino Uno, RC522, servo |
| Joystick servo control | Beginner | 25 min | Arduino Uno, joystick, servo |
| Sweeping radar | Intermediate | 50 min | Arduino Uno, HC-SR04, servo |
| Clap switch | Beginner | 25 min | Arduino Uno, sound sensor, LED |
| Digital spirit level | Intermediate | 45 min | Arduino Uno, MPU-6050, OLED |
| Wi-Fi thermometer | Intermediate | 45 min | ESP32, DHT11 |
| Door alarm | Beginner | 30 min | Raspberry Pi, reed switch, buzzer |
| Weather logger | Intermediate | 40 min | Raspberry Pi, BME280 |
| Traffic light | Beginner | 30 min | Raspberry Pi, 3 LEDs |
| Reaction game | Beginner | 30 min | Raspberry Pi Pico, button, LED |
| Dimmer knob | Beginner | 25 min | Raspberry Pi Pico, potentiometer, LED |
| Heat alarm | Beginner | 30 min | Raspberry Pi Pico, DHT11, buzzer |

Their wiring and pin numbers pass the checker, and their code passes a syntax check. They haven't been compiled with the Arduino tools or built on real parts yet, so check each pin before you connect power.

</details>

## How Gemini plans a project

Gemini sends data, never a picture or a screen design. The app checks that data and draws everything.

```mermaid
sequenceDiagram
    actor You
    participant App as Board View
    participant AI as Gemini
    You->>App: Type an idea
    App->>AI: Idea, your parts, pin list, rules and answer format
    AI-->>App: Parts, wires, steps and code as JSON
    App->>App: Check the wiring
    opt Serious mistakes found
        App->>AI: List of mistakes, once
        AI-->>App: Corrected project
        App->>App: Check again
    end
    App->>You: Wiring map, steps, code and any remaining warnings
```

The request includes a strict answer format, so Gemini fills in fields instead of writing a chat message. A shortened answer looks like this:

```json
{
  "title": "Smart dustbin",
  "controller": "board",
  "parts": [
    { "ref": "board", "catalog_id": "arduino-uno", "name": "Arduino Uno", "quantity": 1 },
    { "ref": "sonar", "catalog_id": "hc-sr04", "name": "Ultrasonic sensor", "quantity": 1 }
  ],
  "wires": [
    { "part": "sonar", "pin": "Trig", "to": "board", "to_pin": "D9" }
  ],
  "steps": ["Fix the sensor to the front of the bin."],
  "code": "..."
}
```

`catalog_id` links each part to the app's catalog, which supplies its artwork, details and pin names. If one Gemini model is busy or has reached its limit, the app tries the next one.

### What leaves the iPhone

```mermaid
flowchart LR
    subgraph Phone["Stays on the iPhone"]
        A["Camera frames and photos"]
        B["Bookmarks, saved projects and progress"]
        F["Recent scans and test photos"]
    end
    subgraph Google["Sent to Google, only when you ask for a project or for help"]
        C["The idea you type"]
        D["Your parts list"]
        E["A project you want changed or fixed"]
    end
```

### Add a Gemini key

1. Create a free key in [Google AI Studio](https://aistudio.google.com/apikey), in a project without billing.
2. Save it as the only line in `Board View/Resources/GeminiKey.txt`, then build the app.

Git ignores that file, so a fresh clone has no key and only opens the built-in projects. Before you share the app:

- **The key can be extracted from any copy of the app.** Google advises against shipping keys this way. That's fine for your own phone, but move the key to a server, such as [Firebase AI Logic](https://firebase.google.com/docs/ai-logic), before you give the app to others.
- **Everyone shares one free limit.** If the wiring checker finds a mistake, the app sends one extra request to fix it.
- **Age rule.** Google [requires users to be 18 or older](https://ai.google.dev/gemini-api/terms) and doesn't allow the API in apps likely to be used by younger people.
- **Privacy.** On the free plan, Google may use what people type to improve its products, and people may read it. The app says so under the idea box.

## The wiring checker

The checker uses fixed rules, not AI. It knows the Arduino Uno, Nano, Leonardo and Mega 2560, ESP32, ESP8266 NodeMCU, Wemos D1 mini, Raspberry Pi Pico and every Raspberry Pi with the 40-pin header. For any other controller, the app says the wiring wasn't checked.

| It looks for | Example |
|---|---|
| Pins that don't exist | D42 on an Uno |
| One pin used twice | Two sensors on D9 |
| Too much voltage | 5 V into an nRF24L01 |
| Too little voltage | An HC-SR04 on 3.3 V |
| Signals that can damage the board | A 5 V echo into an ESP32 |
| Missing power or ground | A sensor with no GND wire |
| Missing signals | A distance sensor with no Echo wire |
| Bus wires on the wrong pins | A screen's SDA on D7 of an Uno |
| Two parts at one address | Two screens at 0x3C |
| LEDs without a resistor | An LED straight on D9 |
| Code that uses other pins | The sensor is on D2, but the code reads D3 |
| Analog pins that stop with Wi-Fi on | GPIO4 on an ESP32 |
| Short circuits | VCC joined to GND |
| The wrong kind of pin | An analog reading on a digital pin |
| Motors and pumps without a driver | A motor straight on board pins |

It reads the code for pin numbers but doesn't run it, and it can't find every mistake. Always compare each pin with the labels on your own parts.

## Accuracy

The model scores 0.953 mAP50 on its validation set. Its documentation calls that optimistic, because those photos come from the same sources as the training photos.

An informal check on 59 web photos, many without a supported part, gave a more realistic picture. The app gave 23 confident answers, of which 18 were right and 5 were wrong. Weaker guesses were marked "Possible match".

### Measure it on your own parts

1. Scan a part and answer **Is this right?** under the result. The photo is kept on the iPhone with the right name.
2. Do this for every part you scan, right or wrong. Only answering when it's wrong makes the score look too low.
3. Open **? → Test photos** to see the score, and share the photos to your Mac.
4. Unzip the file and measure any model on the same photos:

```sh
Tools/check.sh --model "Board View/Resources/BoardDetector.mlpackage" --test-set "/path/to/Test photos"
```

It shows how often the right part is found, how often "Identified" is right, results at different scores and which parts get mixed up.

## Known limitations

- **ESP32, NodeMCU and Wemos boards** are often taken for an Arduino Nano or Uno when no printed name is visible, for example from the back.
- **Parts outside the 61 classes** can get a wrong name, sometimes with a high score.
- **Weakest classes:** piezo buzzer, servo motor, TCRT5000, IR sensor, keypad and gas sensor. STM32 had only about 14 training photos.
- **A match names a family, not a revision.** Confirm the printed name before wiring anything. Pin order varies between makers.
- **BME280, MPU-6050 and Raspberry Pi Pico** are in the catalog, but the detector isn't trained on them. The app can still read their printed names. A Pico without a readable name is often taken for a Raspberry Pi 3 A+.
- **Basic parts,** such as LEDs and resistors, have to be added from the list. The scanner can't recognize them.
- **Pin names** are off when the picture is taken at an angle, and don't fit ESP32 boards with 30 pins.

## Project structure

```mermaid
flowchart TD
    subgraph Screens
        A["Scan"]
        B["Build"]
        C["Catalog and Saved"]
    end
    subgraph Logic
        D["Scanner and Detector"]
        E["Workshop and WiringCheck"]
        F["Kit and Bookmarks"]
    end
    subgraph Data
        G["Core ML model"]
        H["Boards.json"]
        I["Projects.json"]
        J["Storage on the iPhone"]
    end
    A --> D --> G
    D --> H
    B --> E --> I
    E --> H
    E --> K["Gemini"]
    B --> F
    A --> F
    C --> F --> J
    C --> H
    E --> J
```

```text
Board View/
├── ContentView.swift    Tabs and navigation
├── Scan/                Camera, detector, text reading, pin names, history and test photos
├── Build/               My Parts, projects, wiring checker, Gemini, help and simulator files
├── Library/             Catalog, search, bookmarks, details, pinouts and part questions
├── Design/              Theme, logo and code-drawn board art
└── Resources/           Core ML model, class names, catalog, projects and PDFs
Tests/                   Logic checks
docs/                    Pictures for this page
Tools/                   Check script, photo checker, accuracy test, model converter and icon generator
```

## Run the checks

Run these from the project root:

```sh
# Logic checks
Tools/check.sh

# Run the full recognizer on photos from your Mac
Tools/check.sh --model "Board View/Resources/BoardDetector.mlpackage" /path/to/board.jpg

# Read printed markings instead
Tools/check.sh /path/to/board.jpg

# Unsigned device build
xcodebuild -project "Board View.xcodeproj" -scheme "Board View" \
  -configuration Release -destination "generic/platform=iOS" \
  CODE_SIGNING_ALLOWED=NO build
```

The 461 logic checks cover recognition, pin positions, the catalog, the wiring checker, the built-in projects, saved files, simulator files and simulated Gemini replies. They run from the command line, because the Xcode project has no test target.

<details>
<summary><strong>What to test on an iPhone</strong></summary>

- Compare the same centered photo in the app and the Mac photo checker.
- Move a board near each edge of the preview, cover it, then remove it.
- Try an empty desk, unrelated objects, two boards at once, low light and different revisions.
- Check that small modules look sharp at 1×, 2× and 3×, and note how close you can hold them.
- Open Pin names from straight above, at an angle and with the board upside down.
- Note how long the first result takes after an install. Xcode's console shows when the detector is ready and when it switches to the Neural Engine.
- Deny camera access, leave the Scan tab, send the app to the background and take a phone call.
- Pause a result and resume it.
- Note the time to a result, misses and wrong names.

</details>

## Replace the model

You need [uv](https://docs.astral.sh/uv/) and a trained YOLO11 detection checkpoint with its list of class names. Only use a checkpoint you trust, because loading one can run code.

```sh
uv run Tools/export_model.py path/to/best.pt path/to/class_names.json
```

The script converts the model, checks its class order and format, and replaces `BoardDetector.mlpackage` and `class_names.json` in [`Board View/Resources`](Board%20View/Resources). Then:

1. Add a profile to [`Boards.json`](Board%20View/Resources/Boards.json) for each new class, with the class name in `labels`. A class with no profile still appears under its raw name.
2. Run `Tools/check.sh`. The class counts in [`Tests/main.swift`](Tests/main.swift) describe the current model, so update them.
3. Rebuild the app.

<details>
<summary><strong>Model and label details</strong></summary>

- The app expects Core ML outputs named `confidence` and `coordinates`. An incompatible model, missing labels or an unexpected class shows an error.
- The model has 80 output columns. The first 61 are trained classes and the rest are padding added by the export.
- Vision's label confidence is a share between classes and always adds up to 1. The app uses the observation's own confidence, which is the model's real score.
- In `Boards.json`, `markings` lists printed names that identify a part. `badges` lists short names, such as "DUE", that count only on a part the detector has found. `carries` lists modules mounted on a board.
- Editing these lists doesn't teach the detector a new class.

</details>

## Credits

- **Model:** IoT Component Recognizer v1, trained by Shreya Singh with [Ultralytics YOLO11](https://github.com/ultralytics/ultralytics).
- **Training data:** [IoTKITs](https://pmc.ncbi.nlm.nih.gov/articles/PMC12149570/) (CC BY 4.0), Microcontroller Boards Damage Detection (Mendeley Data), [rbt22ar047's Arduino+esp+raspberryPI](https://universe.roboflow.com/) (CC BY 4.0) and six more Roboflow Universe projects: sensor-detector, yolo-iotmachine, electronic-component-identifier, componentestcc, detector-de-componentes-electronicos and iot-components-learning.
- **Starter:** the app is based on the BoardLens starter.
- **Arduino Uno photo:** [original](https://commons.wikimedia.org/wiki/File:Arduino-uno-perspective-transparent.png) by Creative Tools, transparent version by JotaCartas, [CC BY 2.0](https://creativecommons.org/licenses/by/2.0/). Bundled unchanged.
- **Arduino pinouts:** [Uno R3](https://docs.arduino.cc/resources/pinouts/A000066-full-pinout.pdf), [Mega](https://docs.arduino.cc/resources/pinouts/A000067-full-pinout.pdf), [Nano](https://docs.arduino.cc/resources/pinouts/A000005-full-pinout.pdf), [Due](https://docs.arduino.cc/resources/pinouts/A000056-full-pinout.pdf), [Leonardo](https://docs.arduino.cc/resources/pinouts/A000057-full-pinout.pdf), [Micro](https://docs.arduino.cc/resources/pinouts/A000053-full-pinout.pdf) and [Zero](https://docs.arduino.cc/resources/pinouts/ABX00003-full-pinout.pdf), [CC BY-SA 4.0](https://creativecommons.org/licenses/by-sa/4.0/). Bundled unchanged.
- **Header maps:** [Raspberry Pi documentation](https://www.raspberrypi.com/documentation/computers/raspberry-pi.html#gpio), [Pinout.xyz](https://pinout.xyz/) and the [Espressif DevKitC V4 guide](https://docs.espressif.com/projects/esp-dev-kits/en/latest/esp32/esp32-devkitc/user_guide.html).

## License

No license has been chosen for this project yet. Third-party material keeps its own terms, listed above. Two points to settle before publishing:

- The model was trained with [Ultralytics](https://ultralytics.com/license) YOLO11s, which is AGPL-3.0.
- The licenses of the Microcontroller Boards Damage Detection set and the six extra Roboflow projects haven't been checked.
