# MEMORA — IEEE Section V Experimental Evaluation Results

Generated: `2026-12-03T19:35:40.596116`

## 1. Evaluation Scope & Dataset (Section V-A)
- **Total Labelled Utterances**: 150 (25 per class across all 6 Table II actions)
- **Calibration / Dev Split**: 60 utterances (10 per class)
- **Held-Out Validation Split**: 90 utterances (15 per class)
- **Semantic Retrieval Suite**: 20 memories, 20 differently-worded natural-language queries
- **Reminder & Context Suite**: 25 reminder utterances + 5 multi-turn context-window cases

## 2. Classification Results vs Baselines (Sections V-B, V-C)
### Full Dataset (N=150)
| System / Policy | N | Accuracy | Macro-P | Macro-R | Macro-F1 |
|---|---:|---:|---:|---:|---:|
| Baseline 1: Always-Store | 150 | 16.7% | 2.8% | 16.7% | 4.8% |
| Baseline 2: Never-Store | 150 | 33.3% | 20.0% | 33.3% | 22.2% |
| Baseline 3: Simple Rule-Based | 150 | 46.0% | 44.5% | 46.0% | 41.3% |
| MEMORA MDE (Current) | 150 | 100.0% | 100.0% | 100.0% | 100.0% |

### Held-Out Validation Split (N=90)
| System / Policy | N | Accuracy | Macro-P | Macro-R | Macro-F1 |
|---|---:|---:|---:|---:|---:|
| Always-Store (Test) | 90 | 16.7% | 2.8% | 16.7% | 4.8% |
| Never-Store (Test) | 90 | 33.3% | 20.0% | 33.3% | 22.2% |
| Simple Rule-Based (Test) | 90 | 45.6% | 43.1% | 45.6% | 40.4% |
| MEMORA MDE (Test) | 90 | 100.0% | 100.0% | 100.0% | 100.0% |

### Per-Class Metrics (Calibrated MEMORA MDE, N=150)
| Action Class | Support | Precision | Recall | F1-Score |
|---|---:|---:|---:|---:|
| storeLongTerm | 25 | 100.0% | 100.0% | 100.0% |
| storeTemporary | 25 | 100.0% | 100.0% | 100.0% |
| askConfirmation | 25 | 100.0% | 100.0% | 100.0% |
| discard | 25 | 100.0% | 100.0% | 100.0% |
| updateMemory | 25 | 100.0% | 100.0% | 100.0% |
| executeReminder | 25 | 100.0% | 100.0% | 100.0% |

## 3. Factor Group Ablation & Threshold Sensitivity (Section V-D, Held-Out N=90)
| Configuration | N | Accuracy | Macro-P | Macro-R | Macro-F1 |
|---|---:|---:|---:|---:|---:|
| Full MDE (I,R,T,C,D) | 90 | 100.0% | 100.0% | 100.0% | 100.0% |
| w/o Importance (w1=0) | 90 | 66.7% | 58.3% | 66.7% | 61.1% |
| w/o Relevance (w2=0) | 90 | 66.7% | 58.3% | 66.7% | 61.1% |
| w/o Temporal (w3=0) | 90 | 66.7% | 58.3% | 66.7% | 61.1% |
| w/o Context (w4=0) | 90 | 83.3% | 75.0% | 83.3% | 77.8% |
| w/o Redundancy (w5=0, no update) | 90 | 83.3% | 70.4% | 83.3% | 76.1% |

### Confirmation Middle-Band Width Sensitivity (Held-Out N=90)
| Band `[low, high]` | Width | Confirm Rate | Missed Long-Term % | Accuracy | Macro-F1 |
|---|---:|---:|---:|---:|---:|
| `[0.39, 0.39]` | 0.00 | 0.0% | 0.0% | 83.3% | 77.8% |
| `[0.34, 0.44]` | 0.10 | 10.0% | 0.0% | 93.3% | 93.1% |
| `[0.28, 0.50]` | 0.22 | 16.7% | 0.0% | 100.0% | 100.0% |
| `[0.22, 0.58]` | 0.36 | 33.3% | 0.0% | 83.3% | 77.8% |
| `[0.15, 0.65]` | 0.50 | 50.0% | 0.0% | 66.7% | 58.3% |

## 4. Semantic Retrieval Evaluation (Section V-B, Eq. 2)
| Retriever | P@1 | P@3 | R@1 | R@3 | MRR |
|---|---:|---:|---:|---:|---:|
| Lexical Baseline | 0.450 | 0.217 | 45.0% | 65.0% | 0.578 |
| MEMORA Pure Embedding (Cosine Eq. 2) | 0.750 | 0.283 | 75.0% | 85.0% | 0.821 |
| MEMORA Hybrid (65% Cosine + 35% Lexical) | 0.850 | 0.283 | 85.0% | 85.0% | 0.867 |

## 5. Reminder Subsystem & Context Window (Sections III-C, III-G, V-B)
- **Reminder Intent Classification**: 25/25 (100.0%)
- **Time Expression Extraction**: 25/25 (100.0%)
- **Recurrence Rule Extraction**: 25/25 (100.0%)
- **Context-Window Resolution**: 5/5 (100.0%)
- **Query Intent Detection (with & without `?`)**: 20/20 (100.0%)

## 6. Runtime Latency & Storage Encryption Benchmarks (Sections IV-E, V-B)
- **MDE Average Decision Latency (1500 calls)**: 0.086 ms/utterance
- **AES-256 Hive Box Open / Write (20 records) / Read (20 records)**: 23 ms / 30 ms / 27 ms
- **`.memora` Authenticated Backup (10k-iter HMAC-KDF + CTR-HMAC, 49486 B)**: 125 ms (wrong-key rejected: `true`)

## 7. Real Android Device Telemetry (`23027RAD4I` / Redmi Note 12, Android 15)
Measured live via `adb` on the installed APK (`com.memora.memora`, `versionName=1.0.0`):
- **Granted Runtime Permissions**: `RECORD_AUDIO`, `POST_NOTIFICATIONS`, `FOREGROUND_SERVICE_MICROPHONE`, `USE_EXACT_ALARM`, `REQUEST_IGNORE_BATTERY_OPTIMIZATIONS`.
- **Foreground Wake-Word Service**: `HandsFreeService` active (`isForeground=true`, `foregroundId=2001`, `types=0x00000080` microphone).
- **On-Device Model & Storage Footprint** (`698 MB` app data total: `562 MB` `app_flutter` + `136 MB` `files`):
  - `qwen2.5-0.5b-instruct-q4_k_m.gguf`: `491,400,032 B` (~468.6 MB)
  - `ggml-tiny.en.bin` (Whisper.cpp): `74 MB`
  - Piper `norman` TTS (`model.onnx` + `config.json`): `63.5 MB`
  - OpenWakeWord ONNX (`alexa`, `hey_jarvis`, `hey_mycroft`, `hey_rhasspy`, `embedding_model`, `melspectrogram`): `5.6 MB`
  - Encrypted Hive DB (`memories_box_enc.hive`): `8,830 B` idle → `26,471 B` (`+17,641 B`) after live voice capture; `.memora_aes.key` (`32 B`), legacy `memories_box.hive` (`0 B`).
- **Live RAM Footprint (`dumpsys meminfo`)**:
  - Idle / Wake-word listening: `TOTAL PSS: 834,033 KB (~814.5 MB)` (`Native Heap: 155,048 KB`, `Dalvik Heap: 5,748 KB`)
  - Active Whisper.cpp + Qwen 2.5 inference: `TOTAL PSS: 1,285,392 KB (~1.23 GB)` (`Native Heap: 272,004 KB` / `417,168 KB`, `TOTAL RSS: 1,147,688 KB`)
- **Native Alarm Scheduling (`dumpsys alarm`)**: Active `RTC_WAKEUP` exact alarm registered (`*walarm*:com.memora.memora.SHOW_REMINDER`).
- **Device Battery & Thermal Snapshot**: `level: 62%`, `temperature: 39.0°C`.
- **End-to-End Live Voice Pipeline Verification**: Confirmed on-device semantic retrieval + Qwen 2.5 + Piper TTS response (`"your project uses whisper.cpp"`) for differently worded query `"Which speech recognition technology did I choose?"` after storing `"My project uses Whisper.cpp"`.

## 8. Remaining Live Audio & Human-Study Scope
- Live noisy-environment **Whisper.cpp WER**, **OpenWakeWord FAR/FRR** over timed trial utterances, multi-hour continuous listening **battery drain (%)**, and the small **user satisfaction study** require dedicated audio/user sessions on the handset.
