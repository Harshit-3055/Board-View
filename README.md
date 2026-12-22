# Board View

An offline SwiftUI scanner and electronics catalog for iPhone, targeting iOS 17 or later in portrait. This project uses Apple frameworks. It requires no API keys, server or Swift packages.

## Run the app

1. Open `Board View.xcodeproj` in Xcode. This project uses the Xcode 27 project format.
2. Select the **Board View** scheme. For a physical iPhone, choose your team under **Signing & Capabilities** and a unique bundle identifier if needed. The original template identifier is still in the project.
3. Run on an iPhone and allow camera access. Hold one board in focus. Use the pause button to freeze a result, then tap **View details**. Tap the bookmark to save the family on this device.
4. Without a rear camera the app opens a labeled sample carousel. To run actual inference on a bundled image, go to **Scan → ? → Analyze the Uno photo**. Use the photo button for a picture from your library.

**The trained YOLO11s detector is bundled.** The live camera and photo picker use the 640 × 640 Core ML export in `Board View/Resources/BoardDetector.mlpackage` with its original ordered `class_names.json`. Xcode compiles it automatically. No separate import or download is required.

The 32 [IoTKITs classes](https://pmc.ncbi.nlm.nih.gov/articles/PMC12149570/) map to 29 profiles. Uno and Mega colors share their family profiles. A trailing dash in four Raspberry Pi labels represents the plus variant. The final 48 columns of the model's 80-column output are padding. Six additional catalog entries are reference only. Confirm the printed revision before using a pinout.

If the model is removed, Apple Vision can still read supported printed markings. The sample carousel is pre-labeled. Use **Analyze the Uno photo** to run inference.

Neither mode uploads photos or video. Only bookmarked identifiers persist. The catalog, seven Arduino PDFs and interactive Raspberry Pi and ESP32 header maps work offline. Links to manufacturer documentation and datasheets open external websites. A photo stored only in iCloud may require a download by the system picker.

## Replace the model after future training

1. Finish training and evaluation in your existing notebook. Run the supplied [export notebook](Tools/IoTKITs_iOS_Export.ipynb) against your own trusted `best.pt`. It exports a 640 × 640 Core ML detector with embedded non-maximum suppression and a matching ordered label list.
2. Unzip the export. Place both `BoardDetector.mlpackage` and `class_names.json` in [Board View/Resources](Board%20View/Resources), beside `Boards.json`. Keep the package intact. The synchronized Xcode folder includes the files automatically. Rebuild and confirm the scan guide says **Board detection**.
3. Check the exported label spellings against `labels` in [Boards.json](Board%20View/Resources/Boards.json). Unknown classes remain visible by their raw name. `markings` is the separate allowlist for OCR. Editing these strings does not train a new object class.

The detector expects Vision object observations and Core ML outputs called `confidence` and `coordinates`. An incompatible package, missing labels or an unexpected class raises an error. Remove the pair and rebuild to return to printed labels.

## Verify

From the project root, run the logic checks, the photo checker or an unsigned device build.

```sh
export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
Tools/check.sh
Tools/check.sh "Board View/Resources/UnoSample.png"
Tools/check.sh --model "Board View/Resources/BoardDetector.mlpackage" /path/to/board.jpg
xcodebuild -project "Board View.xcodeproj" -scheme "Board View" \
  -configuration Release -destination "generic/platform=iOS" \
  CODE_SIGNING_ALLOWED=NO build
```

The camera samples up to eight frames per second in detector mode and five in label mode. A result needs three consecutive observations with a score of at least 0.65, a gap of at most 0.55 seconds and 0.35 intersection over union. A second strong subject or a close competing family can block a result. Still images use one observation and retain the ambiguity checks. These are starting settings, not measured accuracy.

For device validation, compare the same centered photo in the app and Mac checker. Move a board near every edge of the square preview, cover it, then remove it. Check empty desks, unrelated objects, two boards, low light and different board revisions. Check permission denial, leaving Scan, backgrounding the app, a phone interruption and resuming a paused result. Use the export’s `phone_checks.csv` for device timing, misses and false positives.

## Credits

- Based on the supplied BoardLens starter and export notebook. The local catalog includes a documentation URL for each reference.
- [Arduino Uno photo](https://commons.wikimedia.org/wiki/File:Arduino-uno-perspective-transparent.png) by Creative Tools, transparent version by JotaCartas, [CC BY 2.0](https://creativecommons.org/licenses/by/2.0/). The source PNG is bundled unchanged.
- Original Arduino diagrams for [Uno R3](https://docs.arduino.cc/resources/pinouts/A000066-full-pinout.pdf), [Mega](https://docs.arduino.cc/resources/pinouts/A000067-full-pinout.pdf), [Nano](https://docs.arduino.cc/resources/pinouts/A000005-full-pinout.pdf), [Due](https://docs.arduino.cc/resources/pinouts/A000056-full-pinout.pdf), [Leonardo](https://docs.arduino.cc/resources/pinouts/A000057-full-pinout.pdf), [Micro](https://docs.arduino.cc/resources/pinouts/A000053-full-pinout.pdf) and [Zero](https://docs.arduino.cc/resources/pinouts/ABX00003-full-pinout.pdf) are bundled unchanged under [CC BY-SA 4.0](https://creativecommons.org/licenses/by-sa/4.0/).
- Header assignments follow [Raspberry Pi hardware documentation](https://www.raspberrypi.com/documentation/computers/raspberry-pi.html#gpio), [Pinout.xyz](https://pinout.xyz/) and the [Espressif DevKitC V4 guide](https://docs.espressif.com/projects/esp-dev-kits/en/latest/esp32/esp32-devkitc/user_guide.html). The catalog’s artwork is illustrative.
