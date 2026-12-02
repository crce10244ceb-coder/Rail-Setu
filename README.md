# RailSetu

A voice-first smartphone app that helps blind and visually impaired passengers move around Indian railway platforms safely.

Final-year BE Computer Engineering major project, Fr. Conceicao Rodrigues College of Engineering, Mumbai.

## What it does

- Voice-first control: speak to the app and it answers aloud (English, Hindi, Marathi)
- Scene description: take a photo and the server describes what is ahead using YOLO object detection
- Sign reading: reads platform and station signs aloud
- Journey guidance: pick a route and get spoken steps from the entrance to the train
- Next-stop alerts while on the train, including a warning before your destination
- Battery and network warnings, spoken aloud
- Emergency help: quick access to the railway and emergency helplines (182, 139, 112, 108)
- Phone number sign-in with Firebase

The timetable in the app is a demo Western Line timetable, not live railway data.

## Project structure

| Folder | What is inside |
|---|---|
| `app/` | Flutter app (main code in `app/lib/main.dart`) |
| `server/` | FastAPI server (`describe_server.py`) for scene description, sign reading and speech |

## How to run

### 1. Server

```
cd server
pip install fastapi uvicorn ultralytics
python3 -m uvicorn describe_server:app --host 0.0.0.0 --port 8001
```

Install any other packages listed in the imports at the top of `describe_server.py`. The YOLO model files download automatically on first run. When it is running you should see `Uvicorn running on http://0.0.0.0:8001`.

### 2. App

```
cd app
flutter pub get
flutter run -d chrome
```

Set the server address in the app to your computer's IP address. Allow microphone and camera access in the browser.

## Status

This is an academic project in progress. It has been tested on a laptop in Chrome and has not yet been tested on a real railway platform.

Planned next steps: Bluetooth beacons for exact position on the platform, an Android app, real train data, and calling or messaging for emergencies.

## Team

- Chris Fernandes (group leader)
- Shreya Mishra
- Jack Sequeira
- Neil Lobo

Guide: Prof. Kalpana Sagvekar, Assistant Professor, Department of Computer Engineering
