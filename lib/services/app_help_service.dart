/// Offline, zero-API built-in help matcher for Memory Box system, settings,
/// and "how do I..." questions.
///
/// Checked before calling the user's AI provider in Recall Chat, the floating
/// Quick Recall popup, and the Voice Assistant so common app questions get
/// instant, accurate answers even offline or without an API key.
class AppHelpService {
  AppHelpService._();

  static const String builtInFooter = '\n\n*Built-in help · No AI API used.*';

  static final List<_HelpTopic> _topics = [
    _HelpTopic(
      id: 'floating_bubble',
      strongPhrases: [
        'floating bubble',
        'floating button',
        'floating capture',
        'hide bubble',
        'turn off bubble',
        'disable bubble',
        'remove bubble',
        'close bubble',
        'turn on bubble',
        'enable bubble',
        'bubble over other apps',
        'quick note bubble',
        'overlay button',
      ],
      keywords: [
        'floating',
        'bubble',
        'overlay',
        'quick note',
        'quick recall',
        'popup',
      ],
      requireHelpVerb: false,
      answer: '''**Floating Capture Button (Bubble)**

**To turn it off:**
- **Quick way:** Tap the floating bubble → tap **Hide bubble** (this also flips the switch off in Settings).
- **From Settings:** Open **Settings → Capture & Screenshots** → toggle **Floating Capture Button** off.

**To turn it back on:**
- Open **Settings → Capture & Screenshots** → turn on **Floating Capture Button** (grant **Display Over Other Apps** if asked).

**What the bubble can do:**
- **Tap:** Opens **Note** (inline quick note without leaving your app), **Voice**, **Image**, **Recall** (mini chat popup with Expand to full Recall), and **Hide bubble**.
- **Long-press:** Starts the voice assistant (speaks and shows the answer popup).
- **Drag:** Moves the bubble to either screen edge.''',
    ),
    _HelpTopic(
      id: 'universal_screenshot',
      strongPhrases: [
        'screenshot capture',
        'auto screenshot',
        'universal screenshot',
        'detect screenshot',
        'screenshot not working',
        'screenshot permission',
        'crop screenshot',
        'screenshot auto',
        'take a screenshot',
      ],
      keywords: [
        'screenshot',
        'screenshots',
        'auto-capture',
        'crop',
        'photos access',
      ],
      answer: '''**Universal Screenshot Capture**

**To turn it on or off:**
- Open **Settings → Capture & Screenshots** → toggle **Universal Screenshot Capture**.

**If screenshots are not detected from other apps:**
1. Make sure **Photos Access** is set to **Ready** (**Allow all**, not limited).
2. Enable **Display Over Other Apps** so Memory Box can open from any app.
3. Allow **Notifications** for fallback alerts and monitor controls.

**Cropping before AI:**
- Screenshots are not sent straight to AI—you can crop to just the part you want first, then analyze and save.''',
    ),
    _HelpTopic(
      id: 'ai_model_keys',
      strongPhrases: [
        'api key',
        'add key',
        'change model',
        'ai model',
        'ai provider',
        'free ai',
        'free model',
        'free provider',
        'which model',
        'no api',
        'without api',
        'configure ai',
        'gemini key',
        'groq key',
        'openrouter key',
        'setup gemini',
        'setup ollama',
        'setup groq',
      ],
      keywords: [
        'api',
        'key',
        'model',
        'provider',
        'llm',
        'ai',
        'vision',
        'gemini',
        'groq',
        'openrouter',
        'ollama',
        'github',
        'huggingface',
        'grok',
        'xai',
        'openai',
        'deepseek',
        'anthropic',
        'claude',
      ],
      answer: '''**AI Model & API Keys**

**To configure or change your AI provider:**
- Open **Settings → AI Model**.
- Tap **Guide** at the top for step-by-step setup instructions for each provider.

**Supported providers:**
- **Free cloud options:** Google Gemini, Groq (Free Tier — text only, no vision), OpenRouter (`:free` models), GitHub Models, Hugging Face.
- **Local (free, offline):** Local Ollama.
- **Paid API options:** xAI Grok, OpenAI (GPT-4.1), DeepSeek, Anthropic Claude.

Use **Advanced endpoint & custom model** if you need a custom base URL or model ID.''',
    ),
    _HelpTopic(
      id: 'biometric_lock',
      strongPhrases: [
        'biometric lock',
        'app lock',
        'fingerprint',
        'face lock',
        'face id',
        'lock app',
        'unlock vault',
        'vault locked',
        'pin lock',
        'secure app',
      ],
      keywords: [
        'biometric',
        'lock',
        'unlock',
        'vault',
        'fingerprint',
      ],
      answer: '''**Biometric App Lock**

**To turn it on or off:**
- Open **Settings → Security & Privacy** → toggle **Biometric App Lock**.

When enabled, your vault locks when minimized (after a short grace period) and asks for your device's fingerprint, face, or screen lock when you return.''',
    ),
    _HelpTopic(
      id: 'privacy_data_sent',
      strongPhrases: [
        'privacy',
        'what data is sent',
        'data sent',
        'is my data safe',
        'where is data stored',
        'stored locally',
        'private',
        'send to server',
        'who can see',
      ],
      keywords: [
        'privacy',
        'private',
        'secure',
        'encryption',
        'local',
      ],
      answer: '''**Privacy & Where Your Data Goes**

- **Local by default:** All memories stay on your phone in the local database.
- **AI features:** Only the content needed for the action you run (**Recall Chat**, **Photos & Screenshots**, **Voice Transcription**, or **Note Suggestions**) is sent directly to the AI provider you configured.
- **Location & Weather:** If enabled, coordinates go to **Open-Meteo** for weather context.
- **Integrations:** Telegram and Supabase are completely optional and only used if you add your own credentials.

For the full breakdown by feature, open **Settings → Security & Privacy**.''',
    ),
    _HelpTopic(
      id: 'backup_export',
      strongPhrases: [
        'export data',
        'full backup',
        'backup memories',
        'export markdown',
        'export json',
        'export zip',
        'save backup',
        'move to obsidian',
        'obsidian',
      ],
      keywords: [
        'export',
        'backup',
        'zip',
        'markdown',
        'json',
      ],
      answer: '''**Backup & Export**

Open **Settings → Your Data → Backup & Export → Export Memory Vault**, then choose:
- **Full Backup (ZIP with Media):** `.md` files with YAML frontmatter plus a `/media/` folder (importable by Obsidian).
- **Export Markdown:** Text/Markdown export of your memories.
- **Export JSON:** Structured JSON export of your vault.''',
    ),
    _HelpTopic(
      id: 'delete_data_diagnostics',
      strongPhrases: [
        'delete all data',
        'clear all data',
        'wipe vault',
        'erase everything',
        'reset app',
        'diagnostics',
        'debug info',
        'app logs',
      ],
      keywords: [
        'delete all',
        'wipe',
        'diagnostics',
      ],
      answer: '''**Diagnostics & Deleting All Data**

- **Diagnostics:** Open **Settings → Your Data → Diagnostics** (you can also copy diagnostic info to your clipboard).
- **Delete everything:** Open **Settings → Your Data → Delete All Data** (it offers **Export First** before confirming **Delete Everything**).

To delete just one memory, open it from the **Feed** and delete it from its preview page.''',
    ),
    _HelpTopic(
      id: 'notifications_on_this_day',
      strongPhrases: [
        'on this day',
        'daily notification',
        'notification time',
        'turn off notification',
        'disable notification',
        'enable notification',
        'test notification',
        'from your past',
        'rediscover',
      ],
      keywords: [
        'notification',
        'notifications',
        'anniversary',
        'on this day',
        'resurface',
      ],
      answer: '''**On This Day Notifications**

**To turn them on/off or change the time:**
- Open **Settings → Notifications** → toggle **On This Day Reminders**.
- Pick your preferred daily reminder time and tap **Send Test Notification** to preview it.

**Stop one memory from resurfacing:**
- Open the memory preview and enable **Don't resurface** (excludes it from **From your past** and Recall suggestions).''',
    ),
    _HelpTopic(
      id: 'location_weather_map',
      strongPhrases: [
        'location logging',
        'weather logging',
        'turn off location',
        'disable location',
        'enable location',
        'open map',
        'map view',
        'where is map',
        'gps',
        'open-meteo',
      ],
      keywords: [
        'location',
        'weather',
        'map',
        'geotag',
      ],
      answer: '''**Location, Weather & Map View**

**Auto location & weather on save:**
- Open **Settings → Capture & Screenshots** → toggle **Location & Weather Logging**.
- Grant **Location Permission** there if needed. Weather is fetched via **Open-Meteo**.

**Map View:**
- Open the **Map** button from the **Feed** screen to browse your geotagged memories as pins and clusters.''',
    ),
    _HelpTopic(
      id: 'collections_graph',
      strongPhrases: [
        'smart collections',
        'knowledge graph',
        '3d graph',
        'graph view',
        'where is graph',
        'open graph',
        'collections',
        'cluster',
      ],
      keywords: [
        'collections',
        'collection',
        'graph',
        'clusters',
      ],
      answer: '''**Smart Collections & 3D Knowledge Graph**

- Open **Collections** from the **Feed** screen.
- Use the **List** / **Graph** toggle at the top to switch between collection cards and the interactive 3D space graph.
- **Graph controls:** One finger rotates, pinch zooms, two fingers pan, filter chips fade non-matching nodes, and tapping a node focuses it with a bottom card to open it.''',
    ),
    _HelpTopic(
      id: 'voice_capture_assistant',
      strongPhrases: [
        'voice note',
        'voice assistant',
        'voice recall',
        'ask by voice',
        'speak to recall',
        'mic button',
        'voice transcription',
      ],
      keywords: [
        'voice',
        'mic',
        'microphone',
        'transcribe',
        'speech',
      ],
      answer: '''**Voice Notes & Voice Assistant**

- **Save a voice note:** Tap **+** next to search on the **Feed** and pick **Voice**, or tap the floating bubble → **Voice**. Voice notes are transcribed and structured into a summary, bullet points, and action items.
- **Ask by voice:** **Long-press** the floating bubble (or use the mic in **Recall**). The voice assistant searches your memories, displays a rich **Recall Answer** popup with sources and links, and reads the answer aloud.''',
    ),
    _HelpTopic(
      id: 'share_widgets_qs_tile',
      strongPhrases: [
        'share sheet',
        'share from other apps',
        'save from chrome',
        'save from whatsapp',
        'save from instagram',
        'quick settings tile',
        'quick settings',
        'home screen widget',
        'add widget',
      ],
      keywords: [
        'share',
        'widget',
        'widgets',
        'tile',
      ],
      answer: '''**Share Sheet, Widgets & Quick Settings Tile**

- **Save from any app:** Tap Android's **Share** button on text, links, or images and choose **Memory Box**.
- **Home-screen widget:** Long-press your Android home screen → **Widgets** → add **Memory Box** for 1-tap capture and a recent memory preview.
- **Quick Settings tile:** Pull down Android's notification shade → edit tiles → add the **Memory Box** tile.''',
    ),
    _HelpTopic(
      id: 'telegram_bot',
      strongPhrases: [
        'telegram bot',
        'telegram setup',
        'connect telegram',
        'sync inbox',
        'forward from telegram',
      ],
      keywords: [
        'telegram',
      ],
      answer: '''**Telegram Bot Capture**

- Open **Settings → Integrations & Sync → Telegram Bot Capture**.
- Paste your Telegram bot token, save it, then forward messages or photos to your bot and tap **Sync Inbox** to import them into Memory Box.''',
    ),
    _HelpTopic(
      id: 'supabase_cloud_sync',
      strongPhrases: [
        'cloud sync',
        'supabase',
        'sync across devices',
        'multiple devices',
        'table sql schema',
      ],
      keywords: [
        'supabase',
        'sync',
      ],
      answer: '''**Supabase Cloud Sync**

- Open **Settings → Integrations & Sync**.
- Tap **Copy Table SQL Schema** and run it in your Supabase project's SQL editor.
- Enter your **Supabase project URL** and **Supabase anon key**, then tap **Sync Now**.''',
    ),
    _HelpTopic(
      id: 'pin_reminders_reader',
      strongPhrases: [
        'pin memory',
        'favorite memory',
        'set reminder',
        'add reminder',
        'text in image',
        'reader mode',
        'change font size',
        'dark mode reader',
      ],
      keywords: [
        'pin',
        'favorite',
        'reminder',
        'reminders',
        'reader',
        'ocr',
      ],
      answer: '''**Pins, Reminders & Text Reader**

- **Pin a memory:** Open a memory (or card menu) and toggle **Pin** so it stays at the top of the Feed.
- **Add a reminder:** Tap **Add reminder** when creating or editing a memory to schedule a local notification.
- **Text in image reader:** Open any screenshot/photo memory with extracted text to open the Markdown reader—it supports **A- / A+** text size (saved between sessions), **dark mode**, copy, share, and a collapsible thumbnail of the original image.''',
    ),
    _HelpTopic(
      id: 'app_help_overview',
      strongPhrases: [
        'what can you do',
        'how to use',
        'help me',
        'app guide',
        'built in help',
        'list commands',
        'system settings',
        'all settings',
        'where are settings',
      ],
      keywords: [
        'help',
        'faq',
        'guide',
        'settings',
        'tutorial',
      ],
      answer: '''**Built-in Memory Box Help (No API needed)**

You can ask me about app settings and features anytime, for example:
- *"How to turn off floating bubble?"*
- *"How to enable universal screenshot capture?"*
- *"Which free AI models work?"*
- *"How to export or back up my memories?"*
- *"How to turn on biometric lock?"*
- *"Where is the 3D knowledge graph or map?"*
- *"How to set up Telegram bot or Supabase sync?"*
- *"What data is sent for privacy?"*''',
    ),
  ];

  static final List<RegExp> _helpIntentPatterns = [
    RegExp(r'\b(how\s+(to|do|can|should)|where\s+(is|are|do|can)|what\s+is\s+the)\b'),
    RegExp(r'\b(turn|switch)\s+(off|on)\b'),
    RegExp(r'\b(disable|enable|hide|unhide|remove|stop|close|toggle|setup|set\s+up|configure|change|fix|reset|wipe|erase)\b'),
    RegExp(r'\b(not\s+working|doesnt\s+work|cant\s+|why\s+(is|does|isnt|dont)|troubleshoot)\b'),
    RegExp(r'\b(help|guide|faq|tutorial|settings|permission|permissions|backup|export|obsidian|supabase|telegram)\b'),
    RegExp(r'\b(free\s+(ai|model|models|provider|providers)|which\s+(ai|model|provider)|no\s+api|without\s+api|what\s+data|is\s+my\s+data)\b'),
  ];

  static final List<RegExp> _personalMemoryPatterns = [
    RegExp(r'\b(did\s+i\s+save|i\s+saved|have\s+i\s+saved|when\s+did\s+i)\b'),
    RegExp(r'\b(find|search|show|tell\s+me\s+about|summarize|recall|look\s+up)\s+(me\s+)?(my|that|the)\s+(note|notes|photo|photos|screenshot|screenshots|voice|memory|memories|image|images)\b'),
    RegExp(r'\bmy\s+(note|notes|photo|photos|screenshot|screenshots|voice|memory|memories|saved)\s+(about|from|with|on|of|in)\b'),
  ];

  static const Map<String, String> _typoFixes = {
    'tun': 'turn',
    'trun': 'turn',
    'of': 'off', // handled carefully below only after turn/switch
    'floting': 'floating',
    'floaing': 'floating',
    'flotting': 'floating',
    'bubbel': 'bubble',
    'buble': 'bubble',
    'bubbl': 'bubble',
    'screnshot': 'screenshot',
    'screenshort': 'screenshot',
    'screnshots': 'screenshots',
    'screenshorts': 'screenshots',
    'biometrc': 'biometric',
    'fingrprint': 'fingerprint',
    'notifcation': 'notification',
    'notificaton': 'notification',
    'notifs': 'notifications',
    'expot': 'export',
    'bakup': 'backup',
    'deleet': 'delete',
    'colections': 'collections',
    'colletions': 'collections',
    'wether': 'weather',
    'locaton': 'location',
    'loction': 'location',
    'remider': 'reminder',
    'remidner': 'reminder',
    'grah': 'graph',
    'widgt': 'widget',
    'telegrm': 'telegram',
    'supabse': 'supabase',
    'quition': 'question',
    'qution': 'question',
    'settng': 'setting',
    'setings': 'settings',
    'seting': 'setting',
    'privcy': 'privacy',
    'gmini': 'gemini',
    'gemni': 'gemini',
    'openroter': 'openrouter',
    'olama': 'ollama',
    'disble': 'disable',
    'enble': 'enable',
    'hy': 'how',
    'whre': 'where',
  };

  /// Returns a built-in Markdown answer if [rawQuery] is an app help/settings
  /// question, or `null` if it should be answered by the AI memory search.
  static String? matchQuery(String rawQuery) {
    final normalized = _normalize(rawQuery);
    if (normalized.isEmpty) return null;

    // Never hijack genuine searches over the user's saved memories.
    for (final pattern in _personalMemoryPatterns) {
      if (pattern.hasMatch(normalized)) return null;
    }

    final hasHelpIntent =
        _helpIntentPatterns.any((pattern) => pattern.hasMatch(normalized));

    _HelpTopic? bestTopic;
    int bestScore = 0;

    for (final topic in _topics) {
      int score = 0;
      for (final phrase in topic.strongPhrases) {
        if (normalized.contains(phrase)) {
          score += 5 + phrase.split(' ').length;
        }
      }
      for (final keyword in topic.keywords) {
        if (RegExp('\\b${RegExp.escape(keyword)}\\b').hasMatch(normalized)) {
          score += 2;
        }
      }
      if (score == 0) continue;

      // Require clear app-help intent for general topics so a bare word like
      // "Gemini" or "map" doesn't hijack a memory lookup.
      if (topic.requireHelpVerb && !hasHelpIntent) {
        continue;
      }
      if (hasHelpIntent) {
        score += 2;
      }

      if (score > bestScore) {
        bestScore = score;
        bestTopic = topic;
      }
    }

    if (bestTopic == null || bestScore < 4) return null;
    return '${bestTopic.answer}$builtInFooter';
  }

  /// Strips the built-in footer markdown before passing the reply to TTS.
  static String stripForSpeech(String text) {
    return text
        .replaceAll(builtInFooter, '')
        .replaceAll(RegExp(r'\[([^\]]+)\]\([^\)]+\)'), r'$1')
        .replaceAll(RegExp(r'[*`#→]'), ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
  }

  static String _normalize(String input) {
    final lowered = input
        .toLowerCase()
        .replaceAll("'", '')
        .replaceAll('’', '')
        .replaceAll(RegExp(r'[^a-z0-9\s\-]'), ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    if (lowered.isEmpty) return '';

    final tokens = lowered.split(' ');
    final fixed = <String>[];
    for (var i = 0; i < tokens.length; i++) {
      final token = tokens[i];
      if (token == 'of') {
        final prev = fixed.isNotEmpty ? fixed.last : '';
        if (prev == 'turn' || prev == 'switch') {
          fixed.add('off');
        } else {
          fixed.add(token);
        }
      } else {
        fixed.add(_typoFixes[token] ?? token);
      }
    }
    return fixed.join(' ');
  }
}

class _HelpTopic {
  final String id;
  final List<String> strongPhrases;
  final List<String> keywords;
  final String answer;
  final bool requireHelpVerb;

  const _HelpTopic({
    required this.id,
    required this.strongPhrases,
    required this.keywords,
    required this.answer,
    this.requireHelpVerb = true,
  });
}
