# BolKey

**Private, 100% offline voice dictation keyboard for iPhone and Android — built for Punjabi Pinglish, Gurmukhi Punjabi, Hinglish, and English.**

No sign-in. No account. No subscription. No cloud servers. No telemetry.  
Download the local models you want once, turn on airplane mode, and dictate directly inside WhatsApp, Messages, Instagram, Notes, or any app.

---

## Features

- **4 instant dictation modes right on the keyboard:**
  - **Pinglish** — Speak Eastern Punjabi (or mixed Punjabi + English), get natural WhatsApp-style Roman Punjabi (`Sat sri akal veere, ki haal hai? Main ajj shaam nu ghar aa reha haan.`)
  - **ਪੰਜਾਬੀ (Gurmukhi)** — 1-tap toggle to output native Gurmukhi script instead (`ਸਤਿ ਸ੍ਰੀ ਅਕਾਲ ਵੀਰੇ, ਕੀ ਹਾਲ ਹੈ?`)
  - **Hinglish** — Speak Hindi + English, get natural Romanized Hinglish directly via Oriserve's `Whisper-Hindi2Hinglish` models
  - **English** — Fast, accurate offline English via NVIDIA NeMo Fast-Conformer
- **Built-in Local Model Manager:** One-tap download, progress bar, cancel, switch active model per language, and delete to reclaim storage.
- **Unified lightweight runtime (`sherpa-onnx`):** Runs AI4Bharat IndicConformer, NVIDIA NeMo Fast-Conformer, Oriserve Hinglish Whisper, and OpenAI Whisper all through one fast C++/ONNX Runtime engine — no bloated frameworks, no Python.
- **Hands-free polish:** Auto-stops after a 1.5s pause, supports spoken punctuation (`new line`, `comma`, `full stop`, `question mark`, `scratch that`), auto-inserts spaces cleanly, and auto-unloads models after 5 minutes idle to save RAM.
- **Zero accounts, zero analytics:** The only network requests ever made are optional, user-triggered model downloads directly from Hugging Face.

---

## Local Model Catalog

All models are open-weight quantized ONNX files downloaded directly from Hugging Face ([`shared/models.json`](shared/models.json)):

| Model | Best For | Engine | Size | License |
| --- | --- | --- | --- | --- |
| **Punjabi · IndicConformer** *(Recommended)* | Eastern Punjabi → **Pinglish** & **ਪੰਜਾਬੀ** | AI4Bharat 120M NeMo CTC | ~198 MB | MIT |
| **Hinglish · Swift** *(Recommended)* | Fast Romanized **Hinglish** + Indian English | Oriserve Whisper Base | ~161 MB | Apache-2.0 |
| **Hinglish · Apex (Turbo)** | Highest-accuracy **Hinglish** | Oriserve Whisper Large-v3 Turbo | ~1.0 GB | Apache-2.0 |
| **English · Fast-Conformer** *(Recommended)* | Ultra-fast offline **English** | NVIDIA NeMo CTC | ~175 MB | CC-BY-4.0 |
| **Multilingual · Whisper Small** | Code-switched Punjabi + English | OpenAI Whisper Small | ~376 MB | Apache-2.0 |
| **Multilingual · Whisper Turbo** | Best code-switched Punjabi + English | OpenAI Whisper Large-v3 Turbo | ~1.0 GB | MIT |

### How Punjabi Pinglish Works

There is currently no dedicated open-source end-to-end "Punjabi-to-Pinglish" ASR checkpoint comparable to Oriserve's `Whisper-Hindi2Hinglish`. BolKey solves this with a fast, 100% offline two-stage pipeline:

1. **On-device Punjabi ASR:** AI4Bharat's `IndicConformer` Punjabi model (~15% WER, ~15× faster than real time on mobile CPU) — or Whisper Multilingual for heavy English code-switching — transcribes your voice into Gurmukhi.
2. **Instant Gurmukhi → Casual Pinglish Engine** ([Android](android/app/src/main/java/com/bolkey/app/text/GurmukhiToPinglish.kt) / [iOS](ios/Shared/GurmukhiToPinglish.swift)): Converts Gurmukhi into natural everyday Pinglish (<1 ms) with addak gemination (`ਪੱਕਾ` → `pakka`), context-aware nasalization (`ਕੰਮ` → `kamm`, `ਪਿੰਡ` → `pind`), Punjabi schwa deletion (`ਮਿਲਦੇ` → `milde`), Gurmukhi digits (`੧੦` → `10`), and a curated colloquial lexicon — while leaving English words untouched.

---

## Building from Source

### Android (Linux / macOS / Windows)

Requirements: JDK 17+, Android SDK (API 35), Gradle 8.8+. No Android NDK needed — Gradle automatically fetches the official `sherpa-onnx` static-link AAR on first build.

```bash
cd android
gradle testDebugUnitTest assembleDebug
```

The installable APK is written to:
```
android/app/build/outputs/apk/debug/app-debug.apk
```

Install on a connected phone via `adb install android/app/build/outputs/apk/debug/app-debug.apk`, open **BolKey**, download **Punjabi · IndicConformer**, allow Microphone, and enable **BolKey Voice Keyboard** in Android keyboard settings.

### iPhone / iOS (macOS + Xcode 16+)

Requirements: macOS with Xcode 16+ and [XcodeGen](https://github.com/yonaskolb/XcodeGen) (`brew install xcodegen`).

```bash
cd ios
bash scripts/fetch_sherpa_ios.sh
xcodegen generate
open BolKey.xcodeproj
```

Select your Apple ID team in Xcode Signing & Capabilities for both `BolKey` and `BolKeyKeyboard`, then press **Run** onto your iPhone.

> **Why iOS opens BolKey briefly when tapping 🎤 on the keyboard:**  
> Apple prohibits custom iOS keyboard extensions from directly accessing the microphone and caps keyboard extension memory around 60–70 MB. Just like Bolkit and Wispr Flow, tapping 🎤 opens the companion `BolKey` app via `bolkey://dictate?mode=pinglish`, records and transcribes locally on-device, saves the text to the shared App Group + clipboard, and shows a 1-tap **Insert** bar when you swipe back.

### Automated Builds via GitHub Actions

Push this repo to GitHub and the included [`.github/workflows/build.yml`](.github/workflows/build.yml) workflow automatically runs all tests and builds both:
- `bolkey-android-apk` (`app-debug.apk` & `app-release-unsigned.apk`)
- `bolkey-ios-ipa` (`BolKey-unsigned.ipa`, sideloadable via AltStore / SideStore / TrollStore)

---

## Credits & Open-Source Licenses

BolKey is released under the [MIT License](LICENSE).

- **[AI4Bharat](https://ai4bharat.iitm.ac.in/)** (IIT Madras) — IndicConformer Punjabi ASR (MIT)
- **[Oriserve](https://huggingface.co/Oriserve)** — `Whisper-Hindi2Hinglish` Swift & Apex (Apache-2.0)
- **[NVIDIA NeMo](https://github.com/NVIDIA/NeMo)** & **[OpenAI Whisper](https://github.com/openai/whisper)** — English & multilingual ASR
- **[k2-fsa / sherpa-onnx](https://github.com/k2-fsa/sherpa-onnx)** — Cross-platform on-device ONNX speech runtime
- **[parismitaglobalsolutions/indicconformer-sherpa-onnx](https://huggingface.co/parismitaglobalsolutions/indicconformer-sherpa-onnx)** — Quantized mobile ONNX exports hosted on Hugging Face
- **[Bolkit](https://github.com/kumard3/scribe)** (MIT) — Architectural inspiration for local-first Hinglish dictation and clean dark mobile keyboards
