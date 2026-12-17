<p align="center">
  <img src="docs/images/banner.png" alt="Memory Box — Local-first multimodal AI second brain for Android" width="100%" />
</p>

<p align="center">
  <a href="https://github.com/Shubham-Bhayaje/MEMORY-BOX/releases/latest">
    <img src="https://img.shields.io/badge/Download-Release%20APK-0E6F64?style=for-the-badge&logo=android&logoColor=white" alt="Download Release APK" />
  </a>
  <img src="https://img.shields.io/badge/Flutter-3.27%2B-02569B?style=for-the-badge&logo=flutter&logoColor=white" alt="Flutter 3.27+" />
  <img src="https://img.shields.io/badge/Dart-3.6%2B-0175C2?style=for-the-badge&logo=dart&logoColor=white" alt="Dart 3.6+" />
  <img src="https://img.shields.io/badge/Android-API%2024--36-3DDC84?style=for-the-badge&logo=android&logoColor=white" alt="Android API 24-36" />
  <img src="https://img.shields.io/badge/Storage-Local--First%20SQLite-14212B?style=for-the-badge&logo=sqlite&logoColor=white" alt="Local-First SQLite" />
</p>

<p align="center">
  <strong>Capture anything in a second. Recall everything in plain language.</strong><br/>
  A local-first, multimodal personal knowledge vault built with Flutter and pluggable AI providers.
</p>

---

## Overview

**Memory Box** turns fleeting notes, voice clips, photos, screenshots, and shared links into a connected, searchable knowledge base stored directly on your device. Every memory stays private in local SQLite, while optional Vision and LLM providers extract clean text, structure transcripts, link related memories, and answer conversational Recall questions with verifiable source citations.

### Highlights

- **Zero lock-in, local-first vault** — All memories, media paths, embeddings, and chat history live on-device in SQLite with full ZIP backup export (Markdown + YAML frontmatter + media).
- **Capture from anywhere on Android** — Global floating bubble with inline Quick Note & Quick Recall, universal background screenshot detection, Share Sheet receiver, Home Screen widget, Quick Settings tile, and optional Telegram bot intake.
- **One synced Recall experience** — Ask questions in the floating bubble's **Quick Recall** popup or in the full **Recall** tab; both read and write the exact same SQLite chat state.
- **Built-in zero-API help** — Common app and settings questions (e.g., *"how to turn off floating bubble"*) are answered instantly inside Recall without calling any external AI API.
- **Bring your own AI (10 providers)** — Use free cloud tiers (Google Gemini, Groq, OpenRouter), local offline Ollama, or GitHub Models, Hugging Face, xAI Grok, OpenAI, DeepSeek, and Anthropic Claude.

---

## Download (Android)

Download the latest **`Memory Box.apk`** from the [Releases](https://github.com/Shubham-Bhayaje/MEMORY-BOX/releases/latest) page and install it on Android 7.0+ (API 24–36).

> **Note:** Release APKs are currently signed with a development key for direct sideloading, so Android may prompt to allow installing unknown apps. Enable **Display over other apps** and **All Photos access** in **Settings → Capture & Screenshots** if you want the floating bubble and universal screenshot detection.

---

## Screenshots

| Floating Bubble Menu | Quick Recall Popup | Synced Recall Tab |
| :---: | :---: | :---: |
| <img src="docs/screenshots/bubble-menu.png" alt="Floating capture bubble menu" width="250" /> | <img src="docs/screenshots/quick-recall.png" alt="Quick Recall popup over Settings" width="250" /> | <img src="docs/screenshots/recall.png" alt="Synced full Recall tab" width="250" /> |
| **Settings Hub** | **AI Model & Providers** | **Capture & Screenshots** |
| <img src="docs/screenshots/settings.png" alt="Modular Settings hub" width="250" /> | <img src="docs/screenshots/ai-model.png" alt="AI Model configuration" width="250" /> | <img src="docs/screenshots/capture-settings.png" alt="Capture and Screenshots settings" width="250" /> |

<p align="center">
  <sub>Captured on device with personal data, notification bar, and API keys excluded.</sub>
</p>

---

## Key Features

### 1. Multimodal Capture & Ingestion
- **Notes** — Fast text capture with automatic short subject titles and tagging.
- **Voice Notes** — Audio recording and playback with transcription and AI structuring (summary, key bullets, action items).
- **Unified Image Capture** — Single **Image** flow that auto-detects screenshots vs. photos, includes an in-app **crop dialog** before AI analysis, and keeps both **AI summary** and **Text in image** fully editable.
- **Universal Screenshot Monitor** — Android foreground service (`ScreenshotMonitorService`) that detects screenshots taken in any app and queues them into the review sheet.
- **System-Wide Share Receiver** — Share text, URLs, or images straight from Chrome, Instagram, WhatsApp, or any app into Memory Box.
- **Widgets & Tiles** — Android home screen widget and Quick Settings tile for one-tap capture.
- **Telegram Bot Capture** — Optional forwarding bot integration for saving messages and media from chat.

### 2. Clean Vision OCR & Reader
- **Noise-filtered extraction** — Vision prompts and sanitizer strip status bars, navigation chrome, engagement counters, and truncated audio tickers from social screenshots.
- **Structured `TextReaderPage`** — Renders extracted image text as Markdown with balanced serif typography (`Newsreader`), tappable source domain, `A-` / `A+` remembered font sizing, dark mode, copy/share, and a collapsible original thumbnail.

### 3. Conversational Recall & Voice Assistant
- **Semantic Grounding & Citations** — Grounded answers with clickable source cards, inline links, and multi-photo inspection galleries.
- **Bubble ↔ App Sync** — Conversations started in the floating bubble's **Quick Recall** popup persist to SQLite (`recall_chat_state`) and continue seamlessly when expanded or reopened in the Recall tab.
- **Floating Voice Assistant** — Hands-free STT dictation with spoken TTS replies and a formatted answer popup.
- **Instant Built-In Help** — Offline keyword/typo-tolerant answers for 16 app/settings topics with zero API calls.
- **Vector Search (RAG)** — Embedding-backed semantic recall across your saved memories.

### 4. Floating Capture Bubble
- Compact `54×54` draggable edge-snapping overlay with auto-dim when idle.
- Tap to open the quick-action menu (**Note**, **Voice**, **Image**, **Recall**, **Hide**).
- Inline **Quick Note** saves directly to SQLite without leaving the current app.
- Inline **Quick Recall** answers over any app with Enter-to-send, Markdown rendering, source chips, and one-tap **Expand** into the full app.
- Native Android `MethodChannel` bridge (`com.memorybox.memorybox/overlay_bridge`) reliably handles app launches, deep links, memory opens, and Recall expansion across isolates.

### 5. Organization, Discovery & Privacy
- **Smart Collections & 3D Knowledge Graph** — Automatic topic/tag/place clusters rendered as both a list and an interactive 3D force-directed orb graph (orbit, pinch zoom, pan, node focus, filter fade).
- **Episodic Context & Map View** — Optional GPS location, place name, and weather tags per memory with an interactive map explorer.
- **Memory Resurfacing** — Time-aware **"From your past"** highlights, daily **"On This Day"** notifications, and a per-memory **"Don't resurface"** toggle.
- **Reminders, Links & Share Cards** — Follow-up reminders with local notifications, auto-linked related memories, pinning, and styled typographic Share Cards.
- **Security & Privacy** — Optional biometric app lock (with a 5-second background grace period), platform-encrypted API key storage (`flutter_secure_storage`), and modular **Settings** subpages:
  - AI & Providers · Capture & Screenshots · Notifications & Reminders · Security & Privacy · Integrations & Sync · Data & Diagnostics.

---

## Architecture

```mermaid
flowchart TB
    subgraph Triggers["Android Entry Points"]
        Share["Share Sheet Intent"]
        Shot["ScreenshotMonitorService"]
        Bubble["Floating Overlay Bubble<br/>(overlayMain isolate)"]
        Widget["Home Widget / QS Tile"]
        Main["MainActivity (Flutter UI)"]
    end

    Bridge["Native MethodChannel Bridge<br/>com.memorybox.memorybox/overlay_bridge"]

    subgraph Core["Shared Local-First Core"]
        DB["SQLite (DBHelper)<br/>memories · memory_vectors ·<br/>smart_collections · recall_chat_state"]
        Sec["SecureStorage<br/>(EncryptedSharedPreferences / Keychain)"]
        Help["AppHelpService<br/>(Zero-API built-in Q&A)"]
        RAG["VectorRagService &<br/>MemoryResurfacer"]
    end

    subgraph AI["Pluggable AI Layer (LLMService)"]
        Cloud["Gemini · Groq · OpenRouter · Grok ·<br/>GitHub · Hugging Face · OpenAI · DeepSeek · Claude"]
        Local["Ollama / Custom OpenAI-compatible"]
    end

    Share --> Main
    Shot --> Main
    Widget --> Main
    Bubble <--> Bridge
    Bridge <--> Main
    Bubble --> DB
    Bubble --> Help
    Bubble --> AI
    Main --> DB
    Main --> Sec
    Main --> Help
    Main --> RAG
    Main --> AI
    AI --> Cloud
    AI --> Local
```

---

## Supported AI Providers

Configured in **Settings → AI & Providers** (`lib/screens/settings/settings_providers.dart`). Each provider supports custom endpoints and model IDs.

| Provider | Default Model | Vision | Audio STT | API Key | Notes |
| :--- | :--- | :---: | :---: | :---: | :--- |
| **Google Gemini** | `gemini-3.5-flash-lite` | Yes | Yes | Required | Free cloud tier; large context & OCR |
| **Groq** | `openai/gpt-oss-120b` | No | No | Required | Fast free cloud tier (text-only) |
| **OpenRouter** | `openrouter/free` | Yes | No | Required | Auto-picks `:free` models as backup |
| **Local Ollama** | `qwen2.5:14b` | Optional (`llava`) | Yes | Not needed | Offline & unlimited on your PC/LAN |
| **GitHub Models** | `openai/gpt-4o-mini` | Yes | No | Required | Hosted via GitHub PAT |
| **Hugging Face** | `meta-llama/Llama-3.3-70B-Instruct` | Yes | Yes | Required | Open-source models via HF router |
| **xAI Grok** | `grok-3` | Yes | No | Required | Promo credits / pay-as-you-go |
| **OpenAI** | `gpt-4.1-mini` | Yes | Yes | Required | Paid API + Whisper transcription |
| **DeepSeek** | `deepseek-chat` | No | No | Required | Low-cost paid API (text-only) |
| **Anthropic Claude** | `claude-sonnet-4-20250514` | Yes | No | Required | Paid API for chat and vision |

---

## Project Structure

```text
lib/
├── main.dart                          # App entry point & overlayMain entry point
├── database/
│   └── db_helper.dart                 # SQLite schema, CRUD, vectors, recall_chat_state
├── models/
│   └── memory.dart                    # Memory, AIAnalysis, and type definitions
├── screens/
│   ├── home_screen.dart               # Root scaffold, nav, lifecycle & bridge routing
│   ├── memory_feed.dart               # Timeline feed, search bar, filters, resurfacing
│   ├── chat_screen.dart               # Full Recall chat synced via SQLite
│   ├── add_memory_sheet.dart          # Capture/edit modal with editable AI summary & OCR
│   ├── screenshot_review_sheet.dart   # Auto-captured screenshot review & edit sheet
│   ├── memory_preview_page.dart       # Full preview, links, related memories, actions
│   ├── text_reader_page.dart          # Markdown OCR reader with font & theme controls
│   ├── collections_page.dart          # Smart Collections (List + 3D Knowledge Graph)
│   ├── map_view_page.dart             # Geo-spatial memory explorer
│   ├── share_card_page.dart           # Styled typographic share cards
│   ├── overlay_bubble.dart            # Global floating bubble, Quick Note & Quick Recall
│   ├── floating_assistant.dart        # Voice assistant popup with TTS & sources
│   └── settings/                      # Modular settings subpages & provider registry
├── services/
│   ├── llm_service.dart               # Unified client across 10 AI providers
│   ├── app_help_service.dart          # Zero-API built-in help Q&A
│   ├── vector_rag_service.dart        # Embeddings & semantic retrieval
│   ├── screenshot_detector_service.dart
│   ├── share_receiver_service.dart
│   ├── location_context_service.dart
│   ├── reminder_service.dart
│   ├── on_this_day_notification_service.dart
│   ├── home_widget_service.dart
│   ├── cloud_sync_service.dart
│   └── telegram_bot_service.dart
├── widgets/
│   ├── collections_knowledge_graph.dart
│   ├── image_crop_dialog.dart
│   ├── memory_context_chips.dart
│   └── memory_list_sheet.dart
├── theme/
│   └── app_theme.dart                 # Archival Slate & Teal theme (Newsreader + Inter)
└── utils/                             # Text cleanup, resurfacing, graph layout, security
android/app/src/main/kotlin/com/memorybox/memorybox/
├── MainActivity.kt                    # Overlay MethodChannel bridge & intent routing
├── ScreenshotMonitorService.kt        # Universal background screenshot watcher
├── LocationContextHelper.kt           # Native location resolution
├── MemoryBoxWidgetProvider.kt         # Home screen widget
├── MemoryBoxTileService.kt            # Quick Settings tile
├── OnThisDayNotificationReceiver.kt   # Daily resurfacing alarm receiver
└── ReminderNotificationReceiver.kt    # Memory reminder notification receiver
```

---

## Build From Source

### Prerequisites
- Flutter SDK `3.27.0+` (Dart `3.6.0+`)
- Android SDK API `36` (`minSdk 24`)

### Steps

```bash
git clone https://github.com/Shubham-Bhayaje/MEMORY-BOX.git
cd MEMORY-BOX
flutter pub get

# Optional: copy .env.example to .env, or configure keys inside Settings → AI & Providers
cp .env.example .env

# Run analyzer & tests (21 test files)
flutter analyze --no-fatal-infos
flutter test

# Run on a connected device
flutter run

# Build a release APK
flutter build apk --release
```

The release APK is written to `build/app/outputs/flutter-apk/app-release.apk`.

---

## Android Permissions

| Permission | Purpose |
| :--- | :--- |
| `SYSTEM_ALERT_WINDOW` | Displays the floating capture bubble & Quick Recall over other apps |
| `RECORD_AUDIO` | Records voice notes and drives on-device speech-to-text |
| `READ_MEDIA_IMAGES` / `READ_MEDIA_AUDIO` | Imports screenshots, photos, and audio clips |
| `POST_NOTIFICATIONS` / exact alarms | Delivers memory reminders and daily "On This Day" alerts |
| `ACCESS_COARSE_LOCATION` / `ACCESS_FINE_LOCATION` | Optional episodic place/weather tagging |
| `USE_BIOMETRIC` | Optional biometric app lock |
| `INTERNET` | Connects only to the AI provider(s) you configure |

---

## Privacy

<table>
  <tr>
    <td valign="top">
      Memory Box stores your memories locally on-device in SQLite and keeps API keys inside platform-encrypted storage (<code>flutter_secure_storage</code>). Network requests are made <strong>only</strong> when you explicitly invoke an AI feature (analysis, Recall, embeddings, transcription, or optional sync/Telegram), sending the relevant prompt or image strictly to the provider you configured.
      <br/><br/>
      The in-app <strong>Security &amp; Privacy</strong> screen lists the exact payload sent for each feature (Recall Chat, Photos &amp; Screenshots, Voice Transcription, Note Suggestions, and optional Location &amp; Weather).
    </td>
    <td align="center" width="240">
      <img src="docs/screenshots/security-privacy.png" alt="Security and Privacy transparency screen" width="210" />
    </td>
  </tr>
</table>

---

## License

This project is open-source software under the MIT License.
