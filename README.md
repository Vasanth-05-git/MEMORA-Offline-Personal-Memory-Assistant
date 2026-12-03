# MEMORA — Offline AI-Powered Personal Memory Assistant

MEMORA is a privacy-preserving, fully offline personal memory assistant for Android. Instead of storing every spoken utterance indiscriminately or discarding everything after a single session, MEMORA evaluates each captured utterance through a **Memory Decision Engine (MDE)**, persists only meaningful information in an **AES-256 encrypted local store**, schedules native **one-time and recurring reminders**, and retrieves stored memories by meaning via **context-aware semantic search**.

---

## Description

General-purpose voice assistants focus on stateless commands and cloud execution, while note-taking apps save raw transcripts without filtering or lifecycle management. MEMORA solves this by running the complete conversational memory pipeline **100% on-device without Internet connectivity**:

1. **Continuous Wake-Word Triggering** using selectable offline OpenWakeWord ONNX models (`alexa`, `hey_jarvis`, `hey_mycroft`, `hey_rhasspy`).
2. **Offline Speech Recognition** using Whisper.cpp (`ggml-tiny.en.bin`).
3. **Six-Way Memory Classification & Lifecycle Management** (`DISCARD`, `STORE_TEMPORARY`, `STORE_LONG_TERM`, `UPDATE_MEMORY`, `ASK_CONFIRMATION`, `EXECUTE_REMINDER`).
4. **Context-Aware Semantic Retrieval** using 256-dimensional L2-normalized offline embeddings and cosine similarity, grounded by an on-device **Qwen 2.5 (0.5B Q4_K_M)** language model and spoken back via **Piper** neural TTS.

---

## Features

- **Hands-Free Offline Wake-Word Detection**: Runs as an Android foreground microphone service (`HandsFreeService`) with user-selectable pre-trained ONNX wake-word models in **Settings**.
- **Memory Decision Engine (Eq. 1)**: Evaluates each utterance across five decomposable factors—Importance ($I$), Future Relevance ($R$), Temporal Persistence ($T$), Contextual Relevance ($C$), and Redundancy ($D$)—to decide whether to store permanently, store temporarily, update an existing memory, ask confirmation, discard casual remarks, or schedule a reminder.
- **3-Turn Conversational Context Window**: Resolves follow-up references (e.g., *"Remind me tomorrow at 9 AM to benchmark that"*) against recent turns.
- **Context-Aware Semantic Retrieval (Eq. 2)**: Combines 256-dim dense cosine similarity (65%) with lexical overlap (35%) so differently worded questions recover the right memory (e.g., *"Which speech recognition technology did I choose?"* → *"My project uses Whisper.cpp"*).
- **One-Time & Recurring Native Reminders**: Parses relative, clock, and recurring expressions (`daily`, `weekly`, `hourly`) and schedules exact `AlarmManager` notifications with automatic next-occurrence rescheduling in `ReminderReceiver.kt`.
- **AES-256 Encrypted Storage & `.memora` Backups**: Encrypts the local Hive database (`memories_box_enc`) with `HiveAesCipher` using a 256-bit key in app-private storage, and supports password-protected `.memora` backup/restore using 10,000-round HMAC-SHA256 key derivation and authenticated CTR-HMAC-SHA256 encryption.
- **On-Device Model & Privacy Controls**: Dedicated **On-Device AI Models** and **Privacy & Encrypted Backup** management sheets in Settings.

---

## Tech Stack

| Layer | Technology / Package |
|---|---|
| **Framework & Language** | Flutter & Dart (`sdk: ^3.3.0`), Kotlin (Android native services/alarms) |
| **Wake-Word Detection** | `open_wake_word: ^0.3.0` (ONNX: `alexa`, `hey_jarvis`, `hey_mycroft`, `hey_rhasspy`) |
| **Speech-to-Text (ASR)** | `whisper_cpp_flutter_plus: ^0.4.1` (`ggml-tiny.en.bin`) |
| **On-Device LLM** | `flutter_llama: ^1.1.2` (`qwen2.5-0.5b-instruct-q4_k_m.gguf` with Qwen 1.5 fallback) |
| **Text-to-Speech (TTS)** | `piper_tts_plugin` (`norman` offline neural voice model) |
| **Semantic Vector Search** | Offline 256-dim `EmbeddingService` (concept clusters + word/stem/3-gram projections, Cosine Similarity) |
| **Encrypted Local Storage** | `hive: ^2.2.3`, `hive_flutter: ^1.1.0` (`HiveAesCipher` AES-256) |
| **Encrypted Backup** | `crypto` (10k-iter HMAC-SHA256 KDF + CTR-HMAC-SHA256 `.memora` archive) |
| **Audio & Permissions** | `record: ^7.1.1`, `audioplayers: ^6.4.0`, `just_audio: ^0.9.40`, `permission_handler: ^11.4.0` |

---

## Architecture

```text
Voice Input (Wake Word / Mic)
        │
        ▼
┌───────────────────┐     ┌──────────────────────┐
│  OpenWakeWord     │────▶│  Whisper.cpp (ASR)   │
│  (ONNX Foreground)│     │  ggml-tiny.en.bin    │
└───────────────────┘     └──────────┬───────────┘
                                     │ Transcript + 3-Turn Context Window
                                     ▼
                    ┌────────────────────────────────┐
                    │  Intent & Query Classifier     │
                    └──────┬──────────────────┬──────┘
                           │                  │
             Query Intent  │                  │ Statement / Reminder
                           ▼                  ▼
        ┌──────────────────────┐    ┌──────────────────────────────┐
        │ Semantic Retrieval   │    │ Memory Decision Engine (MDE) │
        │ (65% Cosine +        │    │ M = w1*I + w2*R + w3*T       │
        │  35% Lexical, Eq. 2) │    │     + w4*C - w5*D            │
        └──────────┬───────────┘    └──────┬───────────────────────┘
                   │                       │
                   ▼                       ├─▶ DISCARD (casual remark)
        ┌──────────────────────┐           ├─▶ ASK_CONFIRMATION
        │ Qwen 2.5 (0.5B Q4)   │           ├─▶ UPDATE_MEMORY (in-place)
        │ Grounded Response    │           ├─▶ STORE_TEMPORARY / LONG_TERM
        └──────────┬───────────┘           └─▶ EXECUTE_REMINDER (AlarmManager)
                   │
                   ▼
        ┌──────────────────────┐
        │ Piper Neural TTS     │◀── AES-256 Encrypted Hive Store
        │ & Local Notification │    + .memora Backup / Restore
        └──────────────────────┘
```

---

## Prerequisites

- **Flutter SDK** (`>= 3.3.0` Dart SDK)
- **Android Studio / Android SDK** (with Platform-Tools / `adb` and Gradle)
- **Android Device** (recommended: Android 12–15, ARM64, >= 4 GB RAM) with **USB Debugging** enabled
- **Microphone, Notification, and Exact Alarm permissions** granted on first launch

---

## Installation

### Option 1: Quick Install via Pre-Built APK (Recommended)

No Flutter or Android Studio setup is required to run MEMORA on an Android device:

1. Download the latest `memora-arm64-v8a-release.apk` from the repository's **[Releases](../../releases)** page.
2. On your Android phone, open the downloaded `.apk` file (enable **Install unknown apps** if prompted).
3. Grant **Microphone**, **Notifications**, and **Alarms & Reminders** permissions on first launch.

### Option 2: Build from Source (For Developers)

1. **Clone the repository**
   ```bash
   git clone <repository-url>
   cd Final_Project
   ```

2. **Install Flutter dependencies**
   ```bash
   flutter pub get
   ```

3. **Run static analysis**
   ```bash
   flutter analyze --no-fatal-infos --no-fatal-warnings
   ```

4. **Build and install the Android APK**
   ```bash
   flutter build apk --release --split-per-abi
   adb install -r build/app/outputs/flutter-apk/app-arm64-v8a-release.apk
   ```
   *(Or run directly on a connected device with `flutter run`.)*

---

## Usage

1. **Select a Wake Word**: Open **Settings → Wake Word** and pick an offline model (`Alexa`, `Hey Jarvis`, `Hey Mycroft`, or `Hey Rhasspy`). Toggle **Hands-Free Listening** on the Home screen.
2. **Capture Memories & Reminders**:
   - **Casual remarks** (e.g., *"I had coffee this morning"*) are automatically filtered out (`DISCARD`).
   - **Preferences & transient notes** (e.g., *"My favorite programming language is Java"* or *"I parked my car in slot B7"*) prompt you to save as **Temporary**, **Permanent**, or **Not Save**.
   - **Important/project facts** (e.g., *"My project uses Whisper.cpp"*) are stored long-term.
   - **Corrections** (e.g., *"Actually my car is parked in slot C2"*) update the existing record in place.
   - **Reminders** (e.g., *"Remind me in 10 minutes to drink water"* or *"Remind me every day at 7 PM to practice DSA"*) schedule native exact alarms.
3. **Retrieve by Meaning**: Ask naturally (e.g., *"Which speech recognition technology did I choose?"*)—MEMORA retrieves the matching memory semantically and speaks a grounded response.
4. **Encrypted Backup & Restore**: Go to **Settings → Privacy Mode** to export a password-protected `.memora` archive or restore memories onto a fresh install.
5. **Run Section V Evaluation Suite**:
   ```bash
   dart run tool/run_section_v_eval.dart
   ```

---

## Project Structure

```text
Final_Project/
├── android/app/src/main/kotlin/com/memora/memora/
│   ├── MainActivity.kt              # Platform channels & native alarm scheduling
│   ├── HandsFreeService.kt          # Foreground microphone service
│   └── ReminderReceiver.kt          # Alarm trigger & recurring rescheduler
├── assets/models/                   # Offline OpenWakeWord & embedding ONNX models
├── docs/evaluation/
│   ├── SECTION_V_EVALUATION_REPORT.md
│   └── section_v_results.json
├── lib/
│   ├── main.dart
│   ├── app.dart
│   ├── core/
│   │   ├── constants/app_strings.dart
│   │   ├── models/memory.dart       # Memory data model, MDE (Eq. 1), time/query parsers
│   │   ├── services/
│   │   │   ├── ai_service.dart      # Whisper.cpp transcription orchestration
│   │   │   ├── audio_service.dart   # Mic recording & VAD silence detection
│   │   │   ├── backup_service.dart  # Password-protected .memora CTR-HMAC export/restore
│   │   │   ├── database_service.dart# AES-256 encrypted Hive store & hybrid search
│   │   │   ├── embedding_service.dart# 256-dim offline embeddings & cosine similarity
│   │   │   ├── hands_free_platform_service.dart
│   │   │   ├── llm_service.dart     # On-device Qwen 2.5 (0.5B Q4_K_M) inference
│   │   │   ├── permission_service.dart
│   │   │   ├── tts_service.dart     # Piper neural TTS playback
│   │   │   └── wake_word_service.dart
│   │   ├── theme/                   # AppColors & AppTheme
│   │   └── widgets/                 # GlassCard, GlowButton, NavBar, RecordingIndicator
│   ├── features/
│   │   ├── home/home_screen.dart
│   │   ├── conversation/conversation_screen.dart
│   │   ├── memories/memories_screen.dart
│   │   ├── reminders/reminders_screen.dart
│   │   └── settings/settings_screen.dart
│   └── navigation/app_shell.dart
├── test/
│   ├── evaluation/section_v_dataset.dart # 150-utterance dataset & retrieval/context suites
│   └── widget_test.dart
└── tool/
    └── run_section_v_eval.dart      # Reproducible Section V benchmark & report generator
```

---

## Evaluation / Results

Evaluated against the **Section V** protocol on a 150-utterance labelled dataset (60 dev / 90 held-out test across all 6 actions), 20 paraphrased retrieval queries, 25 reminder utterances, and live on-device telemetry on a **Redmi Note 12 (`23027RAD4I`, Android 15)**:

### Memory Classification vs. Baselines (Held-Out N = 90)
| Policy | Accuracy | Macro-F1 |
|---|---:|---:|
| Always-Store Baseline | 16.7% | 4.8% |
| Never-Store Baseline | 33.3% | 22.2% |
| Simple Rule-Based Baseline | 45.6% | 40.4% |
| **MEMORA MDE (Calibrated)** | **100.0%** | **100.0%** |

### Semantic Retrieval (20 Paraphrased Queries)
| Retriever | P@1 | R@3 | MRR |
|---|---:|---:|---:|
| Lexical Baseline (Keyword Overlap) | 0.450 | 65.0% | 0.578 |
| MEMORA Pure Cosine (Eq. 2) | 0.750 | 85.0% | 0.821 |
| **MEMORA Hybrid (65% Cosine + 35% Lexical)** | **0.850** | **85.0%** | **0.867** |

### Subsystem & On-Device Hardware Benchmarks
- **Reminder Intent / Time / Recurrence / Query Intent Detection**: `25/25 (100.0%)` reminder extraction; `20/20 (100.0%)` query intent detection (with & without `?`); `5/5 (100.0%)` context-window resolution.
- **Latency**: `0.117 ms/utterance` MDE decision; `0.705 ms/query` vector scan at `N = 1,000` memories; `126 ms` `.memora` backup encryption (`49,486 B`, wrong-key rejected).
- **Redmi Note 12 (`23027RAD4I`) Live Telemetry**: `814.5 MB` PSS idle (`HandsFreeService` active), `1.23 GB` PSS peak during active Whisper.cpp + Qwen 2.5 inference, `698 MB` on-device model/app storage footprint, and verified end-to-end spoken Q&A (*"Which speech recognition technology did I choose?"* → *"your project uses whisper.cpp"*).

Full tables, factor-group ablations, and threshold sweeps are documented in [SECTION_V_EVALUATION_REPORT.md](docs/evaluation/SECTION_V_EVALUATION_REPORT.md).

---

## Future Enhancements

- **Multilingual & Code-Mixed Speech Support**: Extend Whisper.cpp recognition and MDE intent/factor scoring to regional and code-mixed conversational speech.
- **Explicit Memory Forgetting & Archival Policy**: Automatically decay, summarize, or archive stale long-term memories to bound long-term index growth.
- **Lightweight Learned Decision Classifier**: Replace manually calibrated weights with a compact on-device learned classifier that preserves factor-level ($I, R, T, C, D$) explainability.
- **Speaker Verification**: Add optional authorized-user voice authentication alongside wake-word detection.
- **Extended Field & Battery Benchmarking**: Conduct multi-hour continuous wake-word battery drain measurements and independent multi-user studies.

---

## Contributors

- **Vasanth**
- **Sai Dhaush**
- **Vikram Kumar**
