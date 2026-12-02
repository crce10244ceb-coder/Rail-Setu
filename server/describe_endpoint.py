# ---------------------------------------------------------------
# Add this to your existing FastAPI main.py (the one with /train-status)
#
# One-time install (in the same terminal/venv you run uvicorn from):
#   pip install ultralytics python-multipart pillow
#
# Also make sure CORS is on, after `app = FastAPI()`:
#   from fastapi.middleware.cors import CORSMiddleware
#   app.add_middleware(CORSMiddleware, allow_origins=["*"],
#                      allow_methods=["*"], allow_headers=["*"])
# ---------------------------------------------------------------
import io

from fastapi import File, UploadFile
from PIL import Image
from ultralytics import YOLO

# Pretrained on the COCO dataset (knows person, bench, chair, backpack, train...).
# The weights file (~6 MB) downloads automatically the first time.
yolo = YOLO("yolo11n.pt")


@app.post("/describe")
async def describe(file: UploadFile = File(...)):
    img = Image.open(io.BytesIO(await file.read())).convert("RGB")
    width, _ = img.size

    result = yolo(img, conf=0.35, verbose=False)[0]

    found = {}
    for box, cls in zip(result.boxes.xyxy.tolist(), result.boxes.cls.tolist()):
        name = result.names[int(cls)]
        centre_x = (box[0] + box[2]) / 2 / width
        side = "left" if centre_x < 0.33 else ("right" if centre_x > 0.67 else "center")
        found.setdefault(name, {"label": name, "left": 0, "center": 0, "right": 0})
        found[name][side] += 1

    # People first (most important for a pedestrian), then the most frequent objects
    objects = sorted(
        found.values(),
        key=lambda o: (o["label"] != "person", -(o["left"] + o["center"] + o["right"])),
    )
    return {"objects": objects[:5]}
