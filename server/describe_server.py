# RailSetu photo-description server (standalone)
# Install once:  pip3 install fastapi uvicorn ultralytics python-multipart pillow easyocr edge-tts
# Run:           python3 -m uvicorn describe_server:app --host 0.0.0.0 --port 8001
import io

from pathlib import Path
import hashlib

from fastapi import FastAPI, File, UploadFile
from fastapi.responses import FileResponse, Response
from fastapi.middleware.cors import CORSMiddleware
from PIL import Image

app = FastAPI()
app.add_middleware(CORSMiddleware, allow_origins=["*"],
                   allow_methods=["*"], allow_headers=["*"])

# Words the model should look for. This list is the "training": add or remove
# names here and restart the server - no retraining needed (YOLO-World reads
# the names as text).
CLASSES = [
    "person", "bench", "chair", "backpack", "suitcase", "handbag", "bicycle",
    "train", "bottle", "dog", "air conditioner", "ceiling fan", "laptop",
    "cell phone", "water filter", "door", "stairs", "exit sign", "food stall",
    "trash can", "pillar", "television", "clock",
]

MODE = "open-vocabulary"
try:
    from ultralytics import YOLOWorld
    yolo = YOLOWorld("yolov8s-worldv2.pt")  # downloads ~50 MB the first time
    yolo.set_classes(CLASSES)
except Exception as e:  # CLIP not installable, no internet, etc.
    print("YOLO-World unavailable, falling back to basic YOLO:", e)
    from ultralytics import YOLO
    yolo = YOLO("yolo11n.pt")
    MODE = "basic"


@app.get("/")
def home():
    try:
        import edge_tts  # noqa: F401
        voice = "natural (edge-tts)"
    except Exception:
        voice = "not installed (pip3 install edge-tts)"
    return {"status": "RailSetu describe server running", "mode": MODE, "voice": voice}


@app.post("/describe")
async def describe(file: UploadFile = File(...)):
    img = Image.open(io.BytesIO(await file.read())).convert("RGB")
    width, _ = img.size
    result = yolo(img, conf=0.15, verbose=False)[0]

    found = {}
    for box, cls in zip(result.boxes.xyxy.tolist(), result.boxes.cls.tolist()):
        name = result.names[int(cls)]
        cx = (box[0] + box[2]) / 2 / width
        side = "left" if cx < 0.33 else ("right" if cx > 0.67 else "center")
        found.setdefault(name, {"label": name, "left": 0, "center": 0, "right": 0})
        found[name][side] += 1

    objects = sorted(found.values(),
                     key=lambda o: (o["label"] != "person", -(o["left"] + o["center"] + o["right"])))
    print("detected:", [(o["label"], o["left"], o["center"], o["right"]) for o in objects])
    return {"objects": objects[:6]}


# ---------------------------------------------------------------
# Read signs aloud (OCR). English + Hindi + Marathi.
# The first call downloads the reading models (~100 MB) and can take a
# minute; after that it is fast.
# ---------------------------------------------------------------
_reader = None


@app.post("/read-sign")
async def read_sign(file: UploadFile = File(...)):
    global _reader
    try:
        import numpy as np
        import easyocr

        if _reader is None:
            _reader = easyocr.Reader(["en", "hi", "mr"], gpu=False)
        img = Image.open(io.BytesIO(await file.read())).convert("RGB")
        found = _reader.readtext(np.array(img))
        # keep confident text, read top-to-bottom
        found = [f for f in found if f[2] >= 0.3 and f[1].strip()]
        found.sort(key=lambda f: (f[0][0][1], f[0][0][0]))
        text = ". ".join(f[1].strip() for f in found)[:220]
        print("sign text:", text)
        return {"text": text}
    except Exception as e:
        print("read-sign failed:", e)
        return {"text": "", "error": str(e)}


# ---------------------------------------------------------------
# Natural voice (English India, Hindi, Marathi). The app calls
#   GET /speak?lang=hi&text=...   and plays the returned MP3.
# Needs internet on this computer. Sentences are cached, so repeats are
# instant. If this fails, the app falls back to the phone's own voice.
# ---------------------------------------------------------------
VOICES = {
    "en": "en-IN-NeerjaNeural",
    "hi": "hi-IN-SwaraNeural",
    "mr": "mr-IN-AarohiNeural",
}
CACHE = Path(__file__).parent / "tts_cache"
CACHE.mkdir(exist_ok=True)


@app.get("/speak")
async def speak(text: str, lang: str = "en"):
    text = text.strip()[:600]
    if not text:
        return Response(status_code=400)
    voice = VOICES.get(lang, VOICES["en"])
    key = hashlib.md5(f"{voice}|{text}".encode()).hexdigest()
    path = CACHE / f"{key}.mp3"
    if not path.exists():
        try:
            import edge_tts

            await edge_tts.Communicate(text, voice, rate="-5%").save(str(path))
        except Exception as e:
            print("speak failed:", e)
            if path.exists():
                path.unlink()
            return Response(status_code=503)
    return FileResponse(path, media_type="audio/mpeg")


# ---------------------------------------------------------------
# Railway news (Google News RSS). Needs internet on the Mac.
# ---------------------------------------------------------------
import re
import time
import urllib.parse
import urllib.request
import xml.etree.ElementTree as ET

_news_cache = {}


def _parse_news(xml_bytes, limit=5):
    root = ET.fromstring(xml_bytes)
    items = []
    for it in root.iter("item"):
        t = (it.findtext("title") or "").strip()
        t = re.sub(r"\s+-\s+[^-]{2,40}$", "", t)  # drop " - Source name"
        if t and t not in items:
            items.append(t)
        if len(items) >= limit:
            break
    return items


@app.get("/news")
def news(q: str = "", lang: str = "en"):
    """Top railway headlines. q = extra words, e.g. 'Mumbai Vapi train delay'."""
    base = "Indian Railways" if not q.strip() else q.strip()
    if "rail" not in base.lower() and "train" not in base.lower():
        base += " Indian Railways"
    loc = {
        "en": ("en-IN", "IN:en"),
        "hi": ("hi", "IN:hi"),
        "mr": ("mr", "IN:mr"),
    }.get(lang, ("en-IN", "IN:en"))
    url = (
        "https://news.google.com/rss/search?q="
        + urllib.parse.quote(base)
        + f"&hl={loc[0]}&gl=IN&ceid={loc[1]}"
    )
    key = (url,)
    hit = _news_cache.get(key)
    if hit and time.time() - hit[0] < 600:
        return {"items": hit[1], "cached": True}
    try:
        req = urllib.request.Request(url, headers={"User-Agent": "Mozilla/5.0"})
        with urllib.request.urlopen(req, timeout=10) as r:
            items = _parse_news(r.read())
    except Exception as e:
        return Response(status_code=503, content=str(e)[:200])
    _news_cache[key] = (time.time(), items)
    return {"items": items, "cached": False}