<p align="center">
  <img src="Board%20View/Assets.xcassets/AppIcon.appiconset/AppIcon.png" width="112" alt="Board View app icon">
</p>

<h1 align="center">Board View</h1>

<p align="center">
  Point your iPhone at an electronics board to identify it, then see its specs and pinout. Everything runs on the device.
</p>

<p align="center">
  <img src="https://img.shields.io/badge/iOS-17%2B-6BF8AD?style=flat-square&labelColor=0B0D0F" alt="iOS 17 or later">
  <img src="https://img.shields.io/badge/SwiftUI-Core%20ML%20%2B%20Vision-6BF8AD?style=flat-square&labelColor=0B0D0F" alt="SwiftUI, Core ML and Vision">
  <img src="https://img.shields.io/badge/dependencies-none-6BF8AD?style=flat-square&labelColor=0B0D0F" alt="No dependencies">
</p>

## Features

- **Live scanning.** A bundled YOLO11s detector looks for 32 trained classes, covering 29 board and shield families.
- **Photo scanning.** Pick a picture from your library and run the same detector on it.
- **Offline catalog.** Browse 35 boards, sensors and modules with specs, project ideas and compatible parts. Search by name, processor or protocol.
- **Pinouts.** Seven official Arduino PDFs are included, along with interactive Raspberry Pi and ESP32 header maps.
- **Bookmarks.** Save components for quick access.
- **Private by design.** Frames and photos are never uploaded. Only your bookmarks are stored.

## Getting started

You need a Mac with Xcode 27. There are no packages to install and no API keys to set up.

1. Clone the repository and open `Board View.xcodeproj`.
2. Select the **Board View** scheme.
3. To run on an iPhone, choose your team under **Signing & Capabilities** and set a unique bundle identifier.
4. Run the app and allow camera access.

Hold one board steady in the frame. Tap **Pause scan** to freeze a result or **View details** to open its profile.

The simulator has no rear camera, so the app opens on three pre-labeled sample scans. Use the photo button to run the detector there.

## How it works

```mermaid
flowchart LR
    A[Camera or photo] --> B[Centered square crop]
    B --> C{Model bundled?}
    C -- Yes --> D[YOLO11s with Core ML]
    C -- No --> E[Printed text with Vision]
    D --> F[Stabilizer]
    E --> F
    F --> G[Catalog profile]
```

The stabilizer decides when a result is reliable enough to show:

| Setting | Value |
|---|---|
| Minimum score | 0.65 |
| Matching camera frames in a row | 3 |
| Longest gap between frames | 0.55 s |
| Minimum box overlap between frames | 0.35 IoU |
| Sampling rate | Up to 8 fps with the model, 5 fps with text |

A photo needs only one reading. A second strong subject or a close competing family gives "No clear match" instead of a guess. These are starting values, not measured accuracy.

## Known limitations

- **The bundled Uno photo isn't recognized yet.** **Analyze the Uno photo** in the scan guide currently finds no match. When the same photo is placed on a white background, the model labels it an Arduino Leonardo.
- **Accuracy hasn't been measured on real-world photos.** Treat a match as a suggestion and check the markings on the board.
- **A match names a family, not a revision.** Confirm the printed revision before you use a pinout.
- **Six catalog entries are reference only.** The detector isn't trained on the DHT11, BME280, HC-SR04, MPU6050, PIR sensor or SSD1306.

## Project structure

```text
Board View/
├── ContentView.swift    Tabs and navigation
├── Scan/                Camera, detector, stabilizer and scan screen
├── Library/             Catalog, search, bookmarks, details and pinouts
├── Design/              Theme, logo and code-drawn board art
└── Resources/           Core ML model, class names, catalog data and PDFs
Tests/                   Logic checks
Tools/                   Check script, photo checker, icon generator and export notebook
```

## Run the checks

Run these from the project root:

```sh
# Logic checks
Tools/check.sh

# Run the detector on a photo from your Mac
Tools/check.sh --model "Board View/Resources/BoardDetector.mlpackage" /path/to/board.jpg

# Read printed markings instead
Tools/check.sh /path/to/board.jpg

# Unsigned device build
xcodebuild -project "Board View.xcodeproj" -scheme "Board View" \
  -configuration Release -destination "generic/platform=iOS" \
  CODE_SIGNING_ALLOWED=NO build
```

The checks run from the command line. The Xcode project has no test target.

<details>
<summary><strong>What to test on an iPhone</strong></summary>

- Compare the same centered photo in the app and the Mac photo checker.
- Move a board near each edge of the preview, cover it, then remove it.
- Try an empty desk, unrelated objects, two boards at once, low light and different revisions.
- Deny camera access, leave the Scan tab, send the app to the background and take a phone call.
- Pause a result and resume it.
- Record timing, misses and false positives in the `phone_checks.csv` file from the model export.

</details>

## Replace the model

1. Train a detector, then run the [export notebook](Tools/IoTKITs_iOS_Export.ipynb) on your own trusted `best.pt`. It creates a 640 × 640 Core ML model with built-in non-maximum suppression and a matching label list.
2. Put `BoardDetector.mlpackage` and `class_names.json` in [`Board View/Resources`](Board%20View/Resources). Always replace both together.
3. Compare the exported labels with `labels` in [`Boards.json`](Board%20View/Resources/Boards.json). A label with no match still appears under its raw name.
4. Rebuild and confirm that the scan guide says **Board detection**.

<details>
<summary><strong>Model and label details</strong></summary>

- The app expects Core ML outputs named `confidence` and `coordinates`. An incompatible model, missing labels or an unexpected class shows an error.
- The model has 80 output columns. The first 32 are trained classes and the other 48 are padding.
- Color variants of the Uno and Mega share one profile.
- A trailing dash in four Raspberry Pi labels stands for the plus variant, so `Raspberry Pi 3 B-` means 3 B+.
- `markings` in `Boards.json` lists the printed names that text recognition accepts. Editing it doesn't teach the detector a new class.
- To use text recognition only, remove both files and rebuild.

</details>

## Credits

- **Classes:** [IoTKITs dataset paper](https://pmc.ncbi.nlm.nih.gov/articles/PMC12149570/).
- **Starter:** the app is based on the BoardLens starter and export notebook.
- **Arduino Uno photo:** [original](https://commons.wikimedia.org/wiki/File:Arduino-uno-perspective-transparent.png) by Creative Tools, transparent version by JotaCartas, [CC BY 2.0](https://creativecommons.org/licenses/by/2.0/). Bundled unchanged.
- **Arduino pinouts:** [Uno R3](https://docs.arduino.cc/resources/pinouts/A000066-full-pinout.pdf), [Mega](https://docs.arduino.cc/resources/pinouts/A000067-full-pinout.pdf), [Nano](https://docs.arduino.cc/resources/pinouts/A000005-full-pinout.pdf), [Due](https://docs.arduino.cc/resources/pinouts/A000056-full-pinout.pdf), [Leonardo](https://docs.arduino.cc/resources/pinouts/A000057-full-pinout.pdf), [Micro](https://docs.arduino.cc/resources/pinouts/A000053-full-pinout.pdf) and [Zero](https://docs.arduino.cc/resources/pinouts/ABX00003-full-pinout.pdf), [CC BY-SA 4.0](https://creativecommons.org/licenses/by-sa/4.0/). Bundled unchanged.
- **Header maps:** [Raspberry Pi documentation](https://www.raspberrypi.com/documentation/computers/raspberry-pi.html#gpio), [Pinout.xyz](https://pinout.xyz/) and the [Espressif DevKitC V4 guide](https://docs.espressif.com/projects/esp-dev-kits/en/latest/esp32/esp32-devkitc/user_guide.html).

## License

No license has been chosen for this project yet. Third-party material keeps its own terms, listed above. The bundled model was trained with [Ultralytics](https://ultralytics.com/license) YOLO11s, and its metadata declares AGPL-3.0.
