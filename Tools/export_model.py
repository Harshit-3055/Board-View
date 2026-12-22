# /// script
# requires-python = ">=3.11,<3.14"
# dependencies = ["ultralytics[export-coreml]==8.4.246", "coremltools==9.0"]
# ///
"""Convert a trained YOLO checkpoint into the Core ML detector used by Board View.

    uv run Tools/export_model.py path/to/best.pt path/to/class_names.json [output folder]

The output folder defaults to "Board View/Resources". Only open a checkpoint you trust,
because loading a .pt file can run code. Nothing is written until every check passes.
"""
import json
import shutil
import sys
import tempfile
from pathlib import Path

import coremltools as ct
from ultralytics import YOLO

SIZE = 640
CONFIDENCE = 0.25  # The lowest score the model was evaluated at. The app filters further.
IOU = 0.5


def check(package: Path, names: list[str]) -> None:
    """Stop if the export doesn't match what Detector.swift expects."""
    spec = ct.utils.load_spec(str(package))
    images = [i.type.imageType for i in spec.description.input if i.type.WhichOneof("Type") == "imageType"]
    if [(i.width, i.height) for i in images] != [(SIZE, SIZE)]:
        raise SystemExit(f"Expected one {SIZE} x {SIZE} image input.")
    if {o.name for o in spec.description.output} != {"confidence", "coordinates"}:
        raise SystemExit("Expected the outputs confidence and coordinates.")
    last = spec.pipeline.models[-1]
    if last.WhichOneof("Type") != "nonMaximumSuppression":
        raise SystemExit("The export has no built-in non-maximum suppression.")
    embedded = list(last.nonMaximumSuppression.stringClassLabels.vector)
    padding = [str(i) for i in range(len(names), len(embedded))]
    if embedded != names + padding:
        raise SystemExit("The class order in the model differs from class_names.json.")


def main() -> None:
    if len(sys.argv) not in (3, 4):
        raise SystemExit(__doc__)
    checkpoint, labels = Path(sys.argv[1]), Path(sys.argv[2])
    root = Path(__file__).resolve().parent.parent
    output = Path(sys.argv[3]) if len(sys.argv) == 4 else root / "Board View" / "Resources"
    names = json.loads(labels.read_text())
    with tempfile.TemporaryDirectory() as folder:
        model = YOLO(shutil.copy2(checkpoint, Path(folder) / "BoardDetector.pt"))
        if model.task != "detect" or [model.names[i] for i in range(len(model.names))] != names:
            raise SystemExit("The checkpoint and class_names.json don't belong together.")
        package = Path(model.export(format="coreml", imgsz=SIZE, nms=True, quantize=16,
                                    conf=CONFIDENCE, iou=IOU, device="cpu"))
        check(package, names)
        output.mkdir(parents=True, exist_ok=True)
        target = output / "BoardDetector.mlpackage"
        if target.exists():
            shutil.rmtree(target)
        shutil.copytree(package, target)
    (output / "class_names.json").write_text(json.dumps(names, indent=2) + "\n")
    print(f"Saved {len(names)} classes to {output}")


if __name__ == "__main__":
    main()
