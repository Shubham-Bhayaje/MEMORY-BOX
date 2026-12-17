import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter_image_compress/flutter_image_compress.dart';
import 'package:http/http.dart' as http;
import 'package:intl/intl.dart';
import '../models/memory.dart';
import '../database/db_helper.dart';
import '../utils/memory_text_utils.dart';
import '../utils/rate_limiter.dart';
import 'vector_rag_service.dart';

class LLMService {
  static final LLMService _instance = LLMService._internal();
  factory LLMService() => _instance;
  LLMService._internal();

  final RateLimiter _rateLimiter = RateLimiter(
    maxRequestsPerMinute: 8,
    maxRequestsPerHour: 80,
  );

  Future<void> _checkRateLimit(String action) async {
    final result = await _rateLimiter.checkLimit(action);
    if (!result.allowed) {
      final wait = result.waitSeconds ?? 60;
      throw Exception(
        'AI usage limit reached. Please wait ${wait}s and try again.',
      );
    }
  }

  // Helper to get active settings
  Future<Map<String, String>> _getSettings() async {
    return await DBHelper().getSettings();
  }

  // --- VISION API: ANALYZE IMAGE ---
  Future<AIAnalysis> analyzeImage(File imageFile, String type) async {
    await _checkRateLimit('image_analysis');
    final settings = await _getSettings();
    final provider = settings['provider'] ?? 'github';
    final apiKey = settings['api_key'] ?? '';
    final customEndpoint = settings['api_endpoint'] ?? '';
    final modelName = settings['model_name'] ?? '';

    final prepared = await _prepareImageForVision(imageFile);
    final base64Image = prepared.base64Data;
    final mimeType = prepared.mimeType;
    debugPrint(
      'LLMService.analyzeImage: provider=$provider model=$modelName mime=$mimeType bytes=${prepared.byteCount}',
    );

    final prompt =
        '''
    Analyze this uploaded ${type == 'screenshot' ? 'screenshot' : 'photo'} from my personal memory box.
    Provide your analysis in raw JSON format matching this schema exactly.
    Do not wrap the JSON in ```json or any other formatting, just return raw valid JSON.
    {
      "title": "A short 2 to 5 word subject title (never start with 'An image shows', 'This image', 'A screenshot of', or 'Photo of')",
      "description": "1 concise sentence explaining the subject or takeaway without repeating the title or starting with 'An image shows'",
      "extracted_text": "Extract ONLY the meaningful content text (quote, caption, article, heading, document, message body, or diagram labels) as clean Markdown. Start with '# Title' only if a real content heading is visible, put any real source domain (e.g. 'infoq.com') on its own standalone line under the title, keep short paragraphs separated by blank lines, and format real lists/labels as '- item'. STRICTLY IGNORE and EXCLUDE all phone and app UI chrome: status bar (time, battery %, Wi-Fi/LTE/signal icons), navigation bar buttons, social-media engagement counters (like '222K', '7,173', '160K', '13.5K'), action buttons ('Follow', 'Following', 'Subscribe', 'Like', 'Comment', 'Share', 'Save', 'Remix', 'Reply', 'More', '... more', 'Not interested', 'Interested', 'Add comment...'), music/audio ticker lines (e.g. '♪ ...' or truncated song titles), video timestamps/controls, and creator handles attached to Follow buttons or counters. NEVER glue separate UI items together with '•'. Preserve the actual content words verbatim without paraphrasing or cutting body text with '...'. If there is no meaningful content text, return an empty string.",
      "extracted_urls": ["Any URLs or website addresses visible in the image"],
      "tags": ["3 to 5 relevant tags, lowercase, e.g., 'ideas', 'tech', 'receipt', 'design', 'inspiration'"]
    }
    ''';

    switch (provider) {
      case 'huggingface':
        return await _analyzeImageHuggingFace(
          base64Image,
          mimeType,
          prompt,
          apiKey,
          customEndpoint,
          modelName,
        );
      case 'github':
        return await _analyzeImageGitHub(
          base64Image,
          mimeType,
          prompt,
          apiKey,
          customEndpoint,
          modelName,
        );
      case 'openai':
        return await _analyzeImageOpenAI(
          base64Image,
          mimeType,
          prompt,
          apiKey,
          modelName,
        );
      case 'openrouter':
        return await _analyzeImageOpenRouter(
          base64Image,
          mimeType,
          prompt,
          apiKey,
          customEndpoint,
          modelName,
        );
      case 'grok':
      case 'xai':
        return await _analyzeImageGrok(
          base64Image,
          mimeType,
          prompt,
          apiKey,
          customEndpoint,
          modelName,
        );
      case 'groq':
      case 'deepseek':
        final fallback = await _tryCrossProviderVisionFallback(
          base64Image,
          mimeType,
          prompt,
          excludeProvider: provider,
        );
        if (fallback != null) return fallback;
        final label = provider == 'groq' ? 'Groq' : 'DeepSeek';
        return _generateFallbackAnalysis(
          '$label does not support vision analysis. Configure a vision-capable provider (e.g., Google Gemini, OpenRouter, xAI Grok, or OpenAI) in Settings for automatic image analysis.',
        );
      case 'gemini':
        return await _analyzeImageGemini(
          base64Image,
          mimeType,
          prompt,
          apiKey,
          modelName,
          endpoint: customEndpoint,
        );
      case 'claude':
      case 'anthropic':
        return await _analyzeImageClaude(
          base64Image,
          mimeType,
          prompt,
          apiKey,
          modelName,
        );
      case 'local':
      case 'ollama':
      default:
        return await _analyzeImageLocal(
          imageFile,
          prompt,
          customEndpoint,
          modelName,
        );
    }
  }

  // --- CHAT ASSISTANT API ---
  @visibleForTesting
  static String buildRecallContextPrompt(
    String query,
    List<Memory> memories, {
    DateTime? now,
  }) {
    final currentTime = now ?? DateTime.now();
    final todayStart =
        DateTime(currentTime.year, currentTime.month, currentTime.day);
    final yesterdayStart = todayStart.subtract(const Duration(days: 1));
    final nowFormat = DateFormat('EEEE, MMM d, yyyy \'at\' h:mm a');
    final dateOnlyFormat = DateFormat('MMM d, yyyy');
    final dateTimeFormat = DateFormat('EEEE, MMM d, yyyy \'at\' h:mm a');

    String relativeDayLabel(DateTime dt) {
      final day = DateTime(dt.year, dt.month, dt.day);
      final diffDays = todayStart.difference(day).inDays;
      if (diffDays == 0) return 'TODAY';
      if (diffDays == 1) return 'YESTERDAY';
      if (diffDays > 1 && diffDays <= 30) return '$diffDays days ago';
      if (diffDays < 0) {
        final future = -diffDays;
        return future == 1 ? 'TOMORROW' : 'in $future days';
      }
      return '';
    }

    final memoriesContext = memories.map((m) {
      // Clean title if it contains technical error string
      var title = m.title.trim();
      if (title.isEmpty ||
          title.startsWith('Image saved.') ||
          title.startsWith('Untitled')) {
        if (m.content.isNotEmpty) {
          final firstLine = m.content.split('\n').first.trim();
          title = firstLine.length > 40
              ? '${firstLine.substring(0, 40)}...'
              : firstLine;
        } else {
          final typeName =
              m.type.name[0].toUpperCase() + m.type.name.substring(1);
          title = '$typeName (${dateOnlyFormat.format(m.createdAt)})';
        }
      }

      final rel = relativeDayLabel(m.createdAt);
      final formattedDateTime = dateTimeFormat.format(m.createdAt);
      final dateLine =
          rel.isNotEmpty ? '$formattedDateTime ($rel)' : formattedDateTime;

      var desc = 'Type: ${m.type.name}\nTitle: $title\nDate: $dateLine\n';
      if (m.type == MemoryType.photo || m.type == MemoryType.screenshot) {
        final photoCount = m.mediaPaths.length;
        if (photoCount > 1) {
          desc += 'Photos: $photoCount photos attached\n';
        } else if (photoCount == 1) {
          desc += 'Photos: 1 photo attached\n';
        }
      }
      if (m.content.isNotEmpty) desc += 'Content: ${m.content}\n';
      if (m.tags.isNotEmpty) desc += 'Tags: ${m.tags.join(', ')}\n';
      final hasPlace =
          m.locationName != null && m.locationName!.trim().isNotEmpty;
      final hasCoords = m.latitude != null && m.longitude != null;
      if (hasPlace) {
        desc += 'Location: ${m.locationName!.trim()}';
        if (hasCoords) {
          desc +=
              ' (${m.latitude!.toStringAsFixed(4)}, ${m.longitude!.toStringAsFixed(4)})';
        }
        desc += '\n';
      } else if (hasCoords) {
        desc +=
            'Location coordinates: ${m.latitude!.toStringAsFixed(4)}, ${m.longitude!.toStringAsFixed(4)}\n';
      }
      if (m.weatherSummary != null && m.weatherSummary!.trim().isNotEmpty) {
        desc += 'Weather: ${m.weatherSummary!.trim()}\n';
      }
      if (m.reminderAt != null) {
        final remRel = relativeDayLabel(m.reminderAt!);
        final remText = dateTimeFormat.format(m.reminderAt!);
        desc += 'Reminder: ${remRel.isNotEmpty ? '$remText ($remRel)' : remText}\n';
      }
      if (m.aiAnalysis != null &&
          !m.aiAnalysis!.description.startsWith(
              'Image saved. AI vision analysis encountered an error')) {
        desc += 'AI Description: ${m.aiAnalysis!.description}\n';
        if (m.aiAnalysis!.summary.isNotEmpty) {
          desc += 'Summary: ${m.aiAnalysis!.summary}\n';
        }
        if (m.aiAnalysis!.keyPoints.isNotEmpty) {
          desc += 'Key Points: ${m.aiAnalysis!.keyPoints.join('; ')}\n';
        }
        if (m.aiAnalysis!.actionItems.isNotEmpty) {
          desc += 'Action Items: ${m.aiAnalysis!.actionItems.join('; ')}\n';
        }
        if (m.aiAnalysis!.extractedText.isNotEmpty) {
          desc += 'Extracted Text: ${m.aiAnalysis!.extractedText}\n';
        }
        if (m.aiAnalysis!.extractedUrls.isNotEmpty) {
          desc +=
              'Extracted URLs: ${m.aiAnalysis!.extractedUrls.join(', ')}\n';
        }
      }
      return desc;
    }).join('\n---\n');

    return '''
    You are my Memory Box Personal Assistant, a smart, warm, cognitive second brain. 
    Your role is to help me effortlessly find, recall, and understand my saved memories (notes, voice notes, photos, screenshots, and links).
    Be conversational, concise, friendly, and accurate.

    ---
    CURRENT LOCAL DATE & TIME:
    - Now: ${nowFormat.format(currentTime)}
    - Today is: ${dateOnlyFormat.format(todayStart)}
    - Yesterday was: ${dateOnlyFormat.format(yesterdayStart)}
    - Total memories provided: ${memories.length}

    ---
    CRITICAL INSTRUCTIONS FOR CITATIONS & RELEVANCE:
    1. Strict Relevance & Zero Unrelated Citations:
       - ONLY answer using memories that DIRECTLY match or are genuinely relevant to the user's question.
       - If you CANNOT find any memory relevant to the query, clearly and politely state that no matching memory was found.
       - NEVER bring up, summarize, or cite unrelated memories just because they exist in your context (e.g., if the user asks for "logo" and there is no memory about a logo, DO NOT say "I couldn't find a logo, but here is a photo of CLUTCH").
       - When no matching memory is found, do NOT cite or mention any memory titles, and do NOT suggest unrelated memories.
    2. Conversational & Direct: Answer clearly and concisely. Avoid stiff or robotic phrasing.
    3. Source Citations (Only for genuinely relevant matches):
       - When citing a truly relevant memory, format the title in bold with its type and date naturally:
         e.g., "...found in your photo **Impact Protectors** (Photo, May 22, 2026)."
         e.g., "...according to your note **Meeting Summary** (Note, Aug 24, 2026)."
       - NEVER output raw ISO timestamps (like 2026-08-24T21:52:44). Use human dates/times like "Aug 24, 2026 at 9:52 PM" or "Today at 12:05 AM".
       - NEVER use all-caps robotic labels like (PHOTO, 2026-08-24...).
       - Do NOT put square brackets around memory titles (do not write [Title](...)).
    4. Multi-Photo Memories & Visual Presentation:
       - When citing a memory that contains multiple photos (e.g. 3 photos), explicitly mention the number of photos attached (e.g., "...found in your photo memory **Trip to Mountains** (Photo, May 22, 2026) which contains 3 photos").
       - Mention what each photo shows if detailed in the AI description or notes.
       - Let the user know the attached photos are displayed directly below in the chat gallery for them to view, swipe, and zoom in full size.
    5. Formatting & Markdown:
       - Use clean bullet points or numbered lists when presenting multiple items.
       - Highlight key names, amounts, codes, and keywords in **bold**.
       - Format web links as `[Website Name](https://...)`.
    6. Date, Time, Location, Weather & Reminder Queries:
       - Always use the CURRENT LOCAL DATE & TIME above plus each memory's `Date:` field (which includes weekday, time, and relative labels like TODAY / YESTERDAY) to answer questions like "what did I save today?", "yesterday", "last night", "this week", "last month", or "when did I save X?".
       - Always match location and place queries (e.g., city, neighborhood, "in Mumbai", "where did I save X?") against each memory's `Location:` / `Location coordinates:` metadata field, even if the place name does not appear in the title or content.
       - Always match weather queries against `Weather:` and reminder/follow-up queries against `Reminder:`.
       - Include the saved location/weather/time when helpful for temporal or location questions.
    7. Handle Unmatched Queries:
       - If no memory is found, respond concisely: e.g. "I couldn't find any memories about **[query]** in your memory box. Try searching for a different keyword or checking your recent notes."
       - Keep it short and do NOT cite or reference any unrelated memories.

    ---
    Here is the full context of my stored memories:
    $memoriesContext

    Using only these memories as your source of truth, answer the query: "$query".
    ''';
  }

  Future<String> chatWithMemory(String query, List<Memory> memories) async {
    await _checkRateLimit('chat');
    final settings = await _getSettings();
    final provider = settings['provider'] ?? 'github';
    final apiKey = settings['api_key'] ?? '';
    final customEndpoint = settings['api_endpoint'] ?? '';
    final modelName = settings['model_name'] ?? '';

    final retrieved = await VectorRagService.instance.retrieveTopK(
      query,
      memories,
      topK: 15,
      provider: provider,
      apiKey: apiKey,
      endpoint: customEndpoint,
    );
    final systemPrompt = buildRecallContextPrompt(query, retrieved);

    switch (provider) {
      case 'github':
        return await _chatOpenAIStyle(
          systemPrompt,
          query,
          apiKey,
          customEndpoint,
          modelName,
        );
      case 'openai':
        return await _chatOpenAIStyle(
          systemPrompt,
          query,
          apiKey,
          _normalizeOpenAIBaseUrl(
            customEndpoint,
            fallback: 'https://api.openai.com/v1',
          ),
          modelName.isNotEmpty ? modelName : 'gpt-4.1-mini',
        );
      case 'groq':
        return await _chatOpenAIStyle(
          systemPrompt,
          query,
          apiKey,
          _normalizeOpenAIBaseUrl(
            customEndpoint,
            fallback: 'https://api.groq.com/openai/v1',
          ),
          modelName.isNotEmpty ? modelName : 'openai/gpt-oss-120b',
        );
      case 'openrouter':
        return await _chatOpenAIStyle(
          systemPrompt,
          query,
          apiKey,
          _normalizeOpenAIBaseUrl(
            customEndpoint,
            fallback: 'https://openrouter.ai/api/v1',
          ),
          modelName.isNotEmpty ? modelName : 'openrouter/free',
          extraHeaders: _openRouterHeaders,
        );
      case 'grok':
      case 'xai':
        return await _chatOpenAIStyle(
          systemPrompt,
          query,
          apiKey,
          _normalizeOpenAIBaseUrl(
            customEndpoint,
            fallback: 'https://api.x.ai/v1',
          ),
          modelName.isNotEmpty ? modelName : 'grok-3',
        );
      case 'deepseek':
        return await _chatOpenAIStyle(
          systemPrompt,
          query,
          apiKey,
          _normalizeOpenAIBaseUrl(
            customEndpoint,
            fallback: 'https://api.deepseek.com/v1',
          ),
          modelName.isNotEmpty ? modelName : 'deepseek-chat',
        );
      case 'gemini':
        return await _chatGemini(systemPrompt, query, apiKey, modelName);
      case 'claude':
      case 'anthropic':
        return await _chatClaude(systemPrompt, query, apiKey, modelName);
      case 'huggingface':
        return await _chatOpenAIStyle(
          systemPrompt,
          query,
          apiKey,
          _normalizeOpenAIBaseUrl(
            customEndpoint,
            fallback: 'https://router.huggingface.co/v1',
          ),
          modelName.isNotEmpty
              ? modelName
              : 'meta-llama/Llama-3.3-70B-Instruct',
        );
      case 'local':
      case 'ollama':
      default:
        // Local Ollama running OpenAI-compatible chat completion
        return await _chatOpenAIStyle(
          systemPrompt,
          query,
          '',
          _normalizeOpenAIBaseUrl(
            customEndpoint,
            fallback: 'http://localhost:11434',
            ensureV1: true,
          ),
          modelName.isNotEmpty ? modelName : 'qwen2.5:14b',
        );
    }
  }

  // --- TEXT NOTE AI ENHANCEMENT ---
  Future<AIAnalysis> enhanceTextNote(String text, {String? title}) async {
    await _checkRateLimit('text_enhance');
    final settings = await _getSettings();
    final provider = settings['provider'] ?? 'github';
    final apiKey = settings['api_key'] ?? '';
    final customEndpoint = settings['api_endpoint'] ?? '';
    final modelName = settings['model_name'] ?? '';

    final systemPrompt = '''
You are a smart note assistant for a personal memory box app.
The user has written a text note and wants AI-powered enhancement.
Analyze the note and return raw JSON (no markdown fences) matching this schema exactly:
{
  "title": "A concise, descriptive title for this note (max 6 words)",
  "description": "A brief 1-2 sentence summary of the note's key points",
  "extracted_text": "",
  "extracted_urls": [],
  "tags": ["3 to 5 relevant lowercase tags, e.g., 'ideas', 'meeting', 'todo', 'work', 'learning'"]
}

Rules:
- The title must capture the core topic, not be generic like "My Note" or "Untitled".
- The description should summarize key takeaways concisely.
- Tags should be specific and helpful for later search and recall.
- extracted_text should be empty string for text notes.
- extracted_urls should list any URLs found in the text, or be empty array.
- Return ONLY valid raw JSON. No explanation, no markdown.
''';

    final userQuery = title != null && title.trim().isNotEmpty
        ? 'Title: $title\n\nNote content:\n$text'
        : 'Note content:\n$text';

    final rawResponse = await _runTextCompletion(
      systemPrompt: systemPrompt,
      userQuery: userQuery,
      provider: provider,
      apiKey: apiKey,
      customEndpoint: customEndpoint,
      modelName: modelName,
    );

    final cleaned = _stripJsonFences(rawResponse);

    try {
      final map = json.decode(cleaned) as Map<String, dynamic>;
      return AIAnalysis(
        title: (map['title'] ?? '').toString(),
        description: (map['description'] ?? map['title'] ?? '').toString(),
        extractedText: (map['extracted_text'] ?? '').toString(),
        extractedUrls: List<String>.from(map['extracted_urls'] ?? []),
        tags: List<String>.from(map['tags'] ?? []),
      );
    } catch (e) {
      return AIAnalysis(
        description: rawResponse.length > 200
            ? '${rawResponse.substring(0, 200)}...'
            : rawResponse,
        extractedText: '',
        extractedUrls: [],
        tags: [],
      );
    }
  }

  // --- VOICE NOTE SMART STRUCTURING ---
  Future<AIAnalysis> structureVoiceTranscript(
    String transcript, {
    String? title,
  }) async {
    await _checkRateLimit('voice_structure');
    final settings = await _getSettings();
    final provider = settings['provider'] ?? 'github';
    final apiKey = settings['api_key'] ?? '';
    final customEndpoint = settings['api_endpoint'] ?? '';
    final modelName = settings['model_name'] ?? '';

    final systemPrompt = '''
You structure raw voice note transcripts for a personal memory app.
Return ONLY valid raw JSON (no markdown fences) matching this schema exactly:
{
  "title": "Short subject title (max 6 words)",
  "summary": "One clear sentence summarizing the voice note",
  "key_points": ["Up to 5 concise bullet points"],
  "action_items": ["Specific follow-up tasks or todos mentioned, or empty array"],
  "tags": ["3 to 5 lowercase tags"]
}

Rules:
- Keep summary to 1 crisp sentence.
- Only include real action items explicitly mentioned in the transcript.
- Return ONLY raw JSON with no commentary.
''';

    final userQuery = title != null && title.trim().isNotEmpty
        ? 'Title: $title\n\nVoice transcript:\n$transcript'
        : 'Voice transcript:\n$transcript';

    final rawResponse = await _runTextCompletion(
      systemPrompt: systemPrompt,
      userQuery: userQuery,
      provider: provider,
      apiKey: apiKey,
      customEndpoint: customEndpoint,
      modelName: modelName,
    );

    final cleaned = _stripJsonFences(rawResponse);
    try {
      final map = json.decode(cleaned) as Map<String, dynamic>;
      final summary = (map['summary'] ?? '').toString().trim();
      final keyPoints = List<String>.from(map['key_points'] ?? [])
          .map((e) => e.trim())
          .where((e) => e.isNotEmpty)
          .toList();
      final actionItems = List<String>.from(map['action_items'] ?? [])
          .map((e) => e.trim())
          .where((e) => e.isNotEmpty)
          .toList();
      final tags = List<String>.from(map['tags'] ?? [])
          .map((e) => e.trim().toLowerCase())
          .where((e) => e.isNotEmpty)
          .toList();
      return AIAnalysis(
        title: (map['title'] ?? '').toString().trim(),
        description: summary.isNotEmpty
            ? summary
            : (keyPoints.isNotEmpty ? keyPoints.first : transcript.trim()),
        extractedText: transcript.trim(),
        extractedUrls: const [],
        tags: tags,
        summary: summary,
        keyPoints: keyPoints,
        actionItems: actionItems,
      );
    } catch (_) {
      final fallbackSummary = rawResponse.trim().length > 200
          ? '${rawResponse.trim().substring(0, 200)}...'
          : rawResponse.trim();
      return AIAnalysis(
        description: fallbackSummary,
        extractedText: transcript.trim(),
        extractedUrls: const [],
        tags: const [],
        summary: fallbackSummary,
      );
    }
  }

  String _stripJsonFences(String rawResponse) {
    var cleaned = rawResponse.trim();
    if (cleaned.startsWith('```json')) {
      cleaned = cleaned.substring(7);
    } else if (cleaned.startsWith('```')) {
      cleaned = cleaned.substring(3);
    }
    if (cleaned.endsWith('```')) {
      cleaned = cleaned.substring(0, cleaned.length - 3);
    }
    return cleaned.trim();
  }

  Future<String> _runTextCompletion({
    required String systemPrompt,
    required String userQuery,
    required String provider,
    required String apiKey,
    required String customEndpoint,
    required String modelName,
  }) async {
    switch (provider) {
      case 'github':
        return _chatOpenAIStyle(
          systemPrompt,
          userQuery,
          apiKey,
          customEndpoint,
          modelName,
        );
      case 'openai':
        return _chatOpenAIStyle(
          systemPrompt,
          userQuery,
          apiKey,
          _normalizeOpenAIBaseUrl(
            customEndpoint,
            fallback: 'https://api.openai.com/v1',
          ),
          modelName.isNotEmpty ? modelName : 'gpt-4.1-mini',
        );
      case 'groq':
        return _chatOpenAIStyle(
          systemPrompt,
          userQuery,
          apiKey,
          _normalizeOpenAIBaseUrl(
            customEndpoint,
            fallback: 'https://api.groq.com/openai/v1',
          ),
          modelName.isNotEmpty ? modelName : 'openai/gpt-oss-120b',
        );
      case 'openrouter':
        return _chatOpenAIStyle(
          systemPrompt,
          userQuery,
          apiKey,
          _normalizeOpenAIBaseUrl(
            customEndpoint,
            fallback: 'https://openrouter.ai/api/v1',
          ),
          modelName.isNotEmpty ? modelName : 'openrouter/free',
          extraHeaders: _openRouterHeaders,
        );
      case 'grok':
      case 'xai':
        return _chatOpenAIStyle(
          systemPrompt,
          userQuery,
          apiKey,
          _normalizeOpenAIBaseUrl(
            customEndpoint,
            fallback: 'https://api.x.ai/v1',
          ),
          modelName.isNotEmpty ? modelName : 'grok-3',
        );
      case 'deepseek':
        return _chatOpenAIStyle(
          systemPrompt,
          userQuery,
          apiKey,
          _normalizeOpenAIBaseUrl(
            customEndpoint,
            fallback: 'https://api.deepseek.com/v1',
          ),
          modelName.isNotEmpty ? modelName : 'deepseek-chat',
        );
      case 'gemini':
        return _chatGemini(systemPrompt, userQuery, apiKey, modelName);
      case 'claude':
      case 'anthropic':
        return _chatClaude(systemPrompt, userQuery, apiKey, modelName);
      case 'huggingface':
        return _chatOpenAIStyle(
          systemPrompt,
          userQuery,
          apiKey,
          _normalizeOpenAIBaseUrl(
            customEndpoint,
            fallback: 'https://router.huggingface.co/v1',
          ),
          modelName.isNotEmpty
              ? modelName
              : 'meta-llama/Llama-3.3-70B-Instruct',
        );
      case 'local':
      case 'ollama':
      default:
        return _chatOpenAIStyle(
          systemPrompt,
          userQuery,
          '',
          _normalizeOpenAIBaseUrl(
            customEndpoint,
            fallback: 'http://localhost:11434',
            ensureV1: true,
          ),
          modelName.isNotEmpty ? modelName : 'qwen2.5:14b',
        );
    }
  }

  // --- SPEECH TO TEXT: TRANSCRIBE AUDIO ---
  Future<String> transcribeAudio(File audioFile) async {
    await _checkRateLimit('transcription');
    final settings = await _getSettings();
    final provider = settings['provider'] ?? 'github';
    final apiKey = settings['api_key'] ?? '';
    final customEndpoint = settings['api_endpoint'] ?? '';
    final modelName = settings['model_name'] ?? '';

    // 1. If active provider is capable and configured, use it directly
    if (provider == 'huggingface' && apiKey.isNotEmpty) {
      try {
        return await _transcribeAudioHuggingFace(audioFile, apiKey, customEndpoint);
      } catch (e) {
        // Let fallback continue
      }
    } else if (provider == 'openai' && apiKey.isNotEmpty) {
      return await _transcribeAudioOpenAI(audioFile, apiKey);
    } else if (provider == 'gemini' && apiKey.isNotEmpty) {
      return await _transcribeAudioGemini(audioFile, apiKey, modelName);
    } else if (provider == 'local') {
      // Local doesn't strictly require key, but endpoint is needed
      final endpoint = customEndpoint.isNotEmpty
          ? customEndpoint
          : 'http://localhost:11434';
      try {
        return await _transcribeAudioLocal(audioFile, endpoint, modelName);
      } catch (e) {
        // If local active fails, let fallback continue to check other providers
        if (provider != 'local') rethrow;
      }
    }

    // 2. Intelligent fallback: check if other providers have configurations stored in provider_configs
    final dbHelper = DBHelper();

    // Check Hugging Face fallback
    final hfConfig = await dbHelper.getProviderConfig('huggingface');
    if (hfConfig != null &&
        hfConfig['api_key'] != null &&
        hfConfig['api_key']!.isNotEmpty) {
      try {
        return await _transcribeAudioHuggingFace(
          audioFile,
          hfConfig['api_key']!,
          hfConfig['api_endpoint'] ?? '',
        );
      } catch (_) {}
    }

    // Check Gemini fallback
    final geminiConfig = await dbHelper.getProviderConfig('gemini');
    if (geminiConfig != null &&
        geminiConfig['api_key'] != null &&
        geminiConfig['api_key']!.isNotEmpty) {
      return await _transcribeAudioGemini(
        audioFile,
        geminiConfig['api_key']!,
        geminiConfig['model_name'] ?? 'gemini-3.5-flash-lite',
      );
    }

    // Check OpenAI fallback
    final openaiConfig = await dbHelper.getProviderConfig('openai');
    if (openaiConfig != null &&
        openaiConfig['api_key'] != null &&
        openaiConfig['api_key']!.isNotEmpty) {
      return await _transcribeAudioOpenAI(audioFile, openaiConfig['api_key']!);
    }

    // Check Local fallback
    final localConfig = await dbHelper.getProviderConfig('local');
    if (localConfig != null &&
        localConfig['api_endpoint'] != null &&
        localConfig['api_endpoint']!.isNotEmpty) {
      try {
        return await _transcribeAudioLocal(
          audioFile,
          localConfig['api_endpoint']!,
          localConfig['model_name'] ?? '',
        );
      } catch (_) {
        // If fallback local fails, ignore and proceed to exception
      }
    }

    // 3. No fallback is available, throw a clear instruction exception
    throw Exception(
      'Active provider (${provider.toUpperCase()}) does not support audio transcription, and no fallback provider (Hugging Face, Google Gemini, or OpenAI) is configured with an API key in Settings.',
    );
  }

  Future<String> _transcribeAudioOpenAI(File audioFile, String apiKey) async {
    final url = Uri.parse('https://api.openai.com/v1/audio/transcriptions');
    try {
      final request = http.MultipartRequest('POST', url)
        ..headers['Authorization'] = 'Bearer $apiKey'
        ..fields['model'] = 'whisper-1'
        ..files.add(await http.MultipartFile.fromPath('file', audioFile.path));

      final streamedResponse = await request.send().timeout(
        const Duration(seconds: 25),
      );
      final response = await http.Response.fromStream(streamedResponse);

      if (response.statusCode == 200) {
        final data = json.decode(response.body);
        return data['text'].toString().trim();
      } else {
        throw Exception(
          'OpenAI Whisper error (${response.statusCode}): ${response.body}',
        );
      }
    } catch (e) {
      throw Exception('Failed to transcribe audio with OpenAI Whisper: $e');
    }
  }

  Future<String> _transcribeAudioGemini(
    File audioFile,
    String apiKey,
    String model,
  ) async {
    final activeModel = model.isNotEmpty ? model : 'gemini-3.5-flash-lite';
    final url = Uri.parse(
      'https://generativelanguage.googleapis.com/v1beta/models/$activeModel:generateContent?key=$apiKey',
    );

    try {
      final bytes = await audioFile.readAsBytes();
      final base64Audio = base64Encode(bytes);

      final response = await http
          .post(
            url,
            headers: {'Content-Type': 'application/json'},
            body: json.encode({
              'contents': [
                {
                  'parts': [
                    {
                      'text':
                          'Please transcribe this audio recording accurately. Provide only the transcription text, with no preamble, comments, or quotes. If the audio contains no clear speech, respond with "(No clear speech detected)".',
                    },
                    {
                      'inlineData': {
                        'mimeType': 'audio/mp4',
                        'data': base64Audio,
                      },
                    },
                  ],
                },
              ],
            }),
          )
          .timeout(const Duration(seconds: 25));

      if (response.statusCode == 200) {
        final data = json.decode(response.body);
        final text =
            data['candidates'][0]['content']['parts'][0]['text'] as String;
        return text.trim();
      } else {
        throw Exception(
          'Gemini audio transcription error (${response.statusCode}): ${response.body}',
        );
      }
    } catch (e) {
      throw Exception('Failed to transcribe audio with Gemini: $e');
    }
  }

  Future<String> _transcribeAudioLocal(
    File audioFile,
    String endpoint,
    String model,
  ) async {
    final localBaseUrl = endpoint.isNotEmpty
        ? endpoint
        : 'http://localhost:11434';
    final url = Uri.parse('$localBaseUrl/v1/audio/transcriptions');
    try {
      final request = http.MultipartRequest('POST', url)
        ..fields['model'] = model.isNotEmpty ? model : 'whisper-1'
        ..files.add(await http.MultipartFile.fromPath('file', audioFile.path));

      final streamedResponse = await request.send().timeout(
        const Duration(seconds: 25),
      );
      final response = await http.Response.fromStream(streamedResponse);

      if (response.statusCode == 200) {
        final data = json.decode(response.body);
        return data['text'].toString().trim();
      } else {
        throw Exception(
          'Local STT error (${response.statusCode}): ${response.body}',
        );
      }
    } catch (e) {
      throw Exception(
        'Local transcription failed. Ensure a local OpenAI-compatible STT service (e.g. whisper.cpp or LocalAI) is running on $localBaseUrl. Error: $e',
      );
    }
  }

  // --- HUGGING FACE WHISPER STT IMPLEMENTATION ---
  Future<String> _transcribeAudioHuggingFace(
    File audioFile,
    String apiKey,
    String endpoint,
  ) async {
    final baseUrl = endpoint.isNotEmpty
        ? endpoint.replaceFirst(RegExp(r'/+$'), '')
        : 'https://router.huggingface.co/v1';
    final url = Uri.parse('$baseUrl/audio/transcriptions');

    try {
      final request = http.MultipartRequest('POST', url)
        ..headers['Authorization'] = 'Bearer $apiKey'
        ..fields['model'] = 'openai/whisper-large-v3-turbo'
        ..files.add(await http.MultipartFile.fromPath('file', audioFile.path));

      final streamedResponse = await request.send().timeout(
        const Duration(seconds: 30),
      );
      final response = await http.Response.fromStream(streamedResponse);

      if (response.statusCode == 200) {
        final data = json.decode(response.body);
        if (data is Map && data.containsKey('text')) {
          final text = data['text'].toString().trim();
          if (text.isNotEmpty) return text;
        }
      }
    } catch (_) {}

    // Direct Hugging Face Inference API fallback
    final whisperModels = [
      'openai/whisper-large-v3-turbo',
      'openai/whisper-large-v3',
      'openai/whisper-small',
      'openai/whisper-base',
    ];

    String? lastError;
    final bytes = await audioFile.readAsBytes();

    for (final model in whisperModels) {
      try {
        final directUrl = Uri.parse(
          'https://api-inference.huggingface.co/models/$model',
        );
        final response = await http
            .post(
              directUrl,
              headers: {
                'Authorization': 'Bearer $apiKey',
                'x-wait-for-model': 'true',
                'Content-Type': 'audio/m4a',
              },
              body: bytes,
            )
            .timeout(const Duration(seconds: 40));

        if (response.statusCode == 200) {
          final data = json.decode(response.body);
          if (data is Map && data.containsKey('text')) {
            final text = data['text'].toString().trim();
            if (text.isNotEmpty) return text;
          }
        } else {
          lastError = '(${response.statusCode}) ${response.body}';
        }
      } catch (e) {
        lastError = e.toString();
      }
    }

    throw Exception(
      'Hugging Face Whisper transcription failed: ${lastError ?? "Unknown error"}',
    );
  }

  // --- HUGGING FACE VISION IMPLEMENTATION ---
  Future<AIAnalysis> _analyzeImageHuggingFace(
    String base64Image,
    String mimeType,
    String prompt,
    String token,
    String endpoint,
    String model,
  ) async {
    final baseUrl = endpoint.isNotEmpty
        ? endpoint.replaceFirst(RegExp(r'/+$'), '')
        : 'https://router.huggingface.co/v1';
    final url = Uri.parse('$baseUrl/chat/completions');

    // Select vision models in order of priority (tested on HF Inference router)
    final visionModels = <String>[];
    if (model.isNotEmpty &&
        (model.toLowerCase().contains('vision') ||
            model.toLowerCase().contains('vl') ||
            model.toLowerCase().contains('multimodal'))) {
      visionModels.add(model);
    }
    visionModels.addAll([
      'Qwen/Qwen2.5-VL-72B-Instruct',
      'Qwen/Qwen2.5-VL-7B-Instruct',
      'Qwen/Qwen2-VL-7B-Instruct',
      'meta-llama/Llama-3.2-11B-Vision-Instruct',
    ]);

    String? lastError;
    for (final visionModel in visionModels) {
      try {
        final response = await http
            .post(
              url,
              headers: {
                'Content-Type': 'application/json',
                'Authorization': 'Bearer $token',
              },
              body: json.encode({
                'messages': [
                  {
                    'role': 'user',
                    'content': [
                      {'type': 'text', 'text': prompt},
                      {
                        'type': 'image_url',
                        'image_url': {
                          'url': 'data:$mimeType;base64,$base64Image',
                        },
                      },
                    ],
                  },
                ],
                'model': visionModel,
                'temperature': 0.1,
                'max_tokens': 1024,
              }),
            )
            .timeout(const Duration(seconds: 30));

        if (response.statusCode == 200) {
          final data = json.decode(response.body);
          final content = data['choices'][0]['message']['content'] as String;
          return _parseAIResponse(content);
        } else {
          lastError =
              'Hugging Face Error (${response.statusCode}): ${response.body}';
          if (response.statusCode == 400 ||
              response.statusCode == 404 ||
              response.statusCode == 503) {
            continue;
          }
          break;
        }
      } catch (e) {
        lastError = e.toString();
      }
    }

    // Try cross-provider fallback (e.g. Gemini, OpenRouter, Grok, GitHub, OpenAI) if configured
    final fallback = await _tryCrossProviderVisionFallback(
      base64Image,
      mimeType,
      prompt,
      excludeProvider: 'huggingface',
    );
    if (fallback != null) return fallback;

    return _generateFallbackAnalysis(
      lastError ?? 'Hugging Face vision analysis failed.',
    );
  }

  // --- GITHUB MODELS VISION IMPLEMENTATION ---
  Future<AIAnalysis> _analyzeImageGitHub(
    String base64Image,
    String mimeType,
    String prompt,
    String token,
    String endpoint,
    String model,
  ) async {
    final baseUrl = endpoint.isNotEmpty
        ? endpoint.replaceFirst(RegExp(r'/+$'), '')
        : 'https://models.github.ai/inference';
    final url = Uri.parse('$baseUrl/chat/completions');

    // Ensure multimodal vision model for GitHub Models
    final isVisionModel = model.isNotEmpty &&
        (model.contains('gpt-4o') ||
            model.contains('vision') ||
            model.contains('phi-3.5-vision'));
    final activeModel = isVisionModel ? model : 'openai/gpt-4o-mini';

    try {
      final response = await http.post(
        url,
        headers: {
          'Content-Type': 'application/json',
          'Authorization': 'Bearer $token',
        },
        body: json.encode({
          'messages': [
            {
              'role': 'user',
              'content': [
                {'type': 'text', 'text': prompt},
                {
                  'type': 'image_url',
                  'image_url': {'url': 'data:$mimeType;base64,$base64Image'},
                },
              ],
            },
          ],
          'model': activeModel,
          'temperature': 0.1,
          'max_tokens': 1024,
        }),
      );

      if (response.statusCode == 200) {
        final data = json.decode(response.body);
        final content = data['choices'][0]['message']['content'] as String;
        return _parseAIResponse(content);
      } else {
        throw Exception(
          'GitHub Models Error: ${response.statusCode} - ${response.body}',
        );
      }
    } catch (e) {
      return _generateFallbackAnalysis(e.toString());
    }
  }

  // --- OPENAI-COMPATIBLE VISION HELPER ---
  Future<AIAnalysis> _analyzeImageOpenAIStyle({
    required String base64Image,
    required String mimeType,
    required String prompt,
    required String apiKey,
    required String baseUrl,
    required String model,
    required String providerLabel,
    Map<String, String>? extraHeaders,
  }) async {
    final normalizedBase = baseUrl.replaceFirst(RegExp(r'/+$'), '');
    final url = Uri.parse('$normalizedBase/chat/completions');
    final headers = <String, String>{
      'Content-Type': 'application/json',
      if (apiKey.isNotEmpty) 'Authorization': 'Bearer $apiKey',
      if (extraHeaders != null) ...extraHeaders,
    };

    final response = await http
        .post(
          url,
          headers: headers,
          body: json.encode({
            'messages': [
              {
                'role': 'user',
                'content': [
                  {'type': 'text', 'text': prompt},
                  {
                    'type': 'image_url',
                    'image_url': {'url': 'data:$mimeType;base64,$base64Image'},
                  },
                ],
              },
            ],
            'model': model,
            'temperature': 0.1,
            'max_tokens': 1024,
          }),
        )
        .timeout(const Duration(seconds: 45));

    if (response.statusCode == 200) {
      final data = json.decode(response.body);
      final content = data['choices'][0]['message']['content'] as String;
      return _parseAIResponse(content);
    } else {
      throw Exception(
        '$providerLabel Error: ${response.statusCode} - ${response.body}',
      );
    }
  }

  // --- OPENAI VISION IMPLEMENTATION ---
  Future<AIAnalysis> _analyzeImageOpenAI(
    String base64Image,
    String mimeType,
    String prompt,
    String apiKey,
    String model,
  ) async {
    final activeModel = model.isNotEmpty ? model : 'gpt-4.1-mini';
    try {
      return await _analyzeImageOpenAIStyle(
        base64Image: base64Image,
        mimeType: mimeType,
        prompt: prompt,
        apiKey: apiKey,
        baseUrl: 'https://api.openai.com/v1',
        model: activeModel,
        providerLabel: 'OpenAI',
      );
    } catch (e) {
      return _generateFallbackAnalysis(e.toString());
    }
  }

  // --- OPENROUTER VISION IMPLEMENTATION ---
  Future<AIAnalysis> _analyzeImageOpenRouter(
    String base64Image,
    String mimeType,
    String prompt,
    String apiKey,
    String endpoint,
    String model,
  ) async {
    final baseUrl = _normalizeOpenAIBaseUrl(
      endpoint,
      fallback: 'https://openrouter.ai/api/v1',
    );
    final activeModel = model.isNotEmpty ? model : 'openrouter/free';
    try {
      return await _analyzeImageOpenAIStyle(
        base64Image: base64Image,
        mimeType: mimeType,
        prompt: prompt,
        apiKey: apiKey,
        baseUrl: baseUrl,
        model: activeModel,
        providerLabel: 'OpenRouter',
        extraHeaders: _openRouterHeaders,
      );
    } catch (e) {
      // openrouter/free may auto-select a text-only model or hit rate limits.
      final fallback = await _tryCrossProviderVisionFallback(
        base64Image,
        mimeType,
        prompt,
        excludeProvider: 'openrouter',
      );
      if (fallback != null) return fallback;
      return _generateFallbackAnalysis(e.toString());
    }
  }

  // --- XAI GROK VISION IMPLEMENTATION ---
  Future<AIAnalysis> _analyzeImageGrok(
    String base64Image,
    String mimeType,
    String prompt,
    String apiKey,
    String endpoint,
    String model,
  ) async {
    final baseUrl = _normalizeOpenAIBaseUrl(
      endpoint,
      fallback: 'https://api.x.ai/v1',
    );
    final activeModel = model.isNotEmpty ? model : 'grok-3';
    try {
      return await _analyzeImageOpenAIStyle(
        base64Image: base64Image,
        mimeType: mimeType,
        prompt: prompt,
        apiKey: apiKey,
        baseUrl: baseUrl,
        model: activeModel,
        providerLabel: 'xAI Grok',
      );
    } catch (e) {
      return _generateFallbackAnalysis(e.toString());
    }
  }

  // --- CROSS-PROVIDER VISION FALLBACK ---
  Future<AIAnalysis?> _tryCrossProviderVisionFallback(
    String base64Image,
    String mimeType,
    String prompt, {
    required String excludeProvider,
  }) async {
    final dbHelper = DBHelper();
    final candidates = [
      'gemini',
      'grok',
      'openai',
      'github',
      'claude',
      'openrouter',
    ].where((p) => p != excludeProvider);

    for (final candidate in candidates) {
      final config = await dbHelper.getProviderConfig(candidate);
      final key = config?['api_key'] ?? '';
      if (key.isEmpty) continue;
      final endpoint = config?['api_endpoint'] ?? '';
      final model = config?['model_name'] ?? '';
      try {
        switch (candidate) {
          case 'gemini':
            final result = await _analyzeImageGemini(
              base64Image,
              mimeType,
              prompt,
              key,
              model.isNotEmpty ? model : 'gemini-3.5-flash-lite',
            );
            if (!_isFallbackAnalysis(result)) return result;
            break;
          case 'grok':
            final result = await _analyzeImageGrok(
              base64Image,
              mimeType,
              prompt,
              key,
              endpoint,
              model.isNotEmpty ? model : 'grok-3',
            );
            if (!_isFallbackAnalysis(result)) return result;
            break;
          case 'openai':
            final result = await _analyzeImageOpenAI(
              base64Image,
              mimeType,
              prompt,
              key,
              model.isNotEmpty ? model : 'gpt-4.1-mini',
            );
            if (!_isFallbackAnalysis(result)) return result;
            break;
          case 'github':
            final result = await _analyzeImageGitHub(
              base64Image,
              mimeType,
              prompt,
              key,
              endpoint,
              'openai/gpt-4o-mini',
            );
            if (!_isFallbackAnalysis(result)) return result;
            break;
          case 'claude':
            final result = await _analyzeImageClaude(
              base64Image,
              mimeType,
              prompt,
              key,
              model.isNotEmpty ? model : 'claude-sonnet-4-20250514',
            );
            if (!_isFallbackAnalysis(result)) return result;
            break;
          case 'openrouter':
            final result = await _analyzeImageOpenAIStyle(
              base64Image: base64Image,
              mimeType: mimeType,
              prompt: prompt,
              apiKey: key,
              baseUrl: _normalizeOpenAIBaseUrl(
                endpoint,
                fallback: 'https://openrouter.ai/api/v1',
              ),
              model: model.isNotEmpty ? model : 'openrouter/free',
              providerLabel: 'OpenRouter',
              extraHeaders: _openRouterHeaders,
            );
            if (!_isFallbackAnalysis(result)) return result;
            break;
        }
      } catch (_) {}
    }
    return null;
  }

  /// Public helper so UI sheets never mistake a fallback error object for real analysis.
  bool isFallbackAnalysis(AIAnalysis analysis) =>
      analysis.description.startsWith(
        'Image saved. AI vision analysis encountered an error',
      );

  /// Extracts a human-readable, key-redacted error message from a fallback [AIAnalysis].
  String extractFallbackError(AIAnalysis analysis) {
    final desc = analysis.description;
    final marker = 'Details: ';
    final idx = desc.indexOf(marker);
    var raw = idx >= 0 ? desc.substring(idx + marker.length).trim() : desc.trim();
    raw = raw.replaceFirst(RegExp(r'^Exception:\s*'), '');
    final friendly = _extractApiErrorMessage(raw);
    return _redactSecrets(friendly ?? raw);
  }

  String? _extractApiErrorMessage(String raw) {
    final start = raw.indexOf('{');
    final end = raw.lastIndexOf('}');
    if (start >= 0 && end > start) {
      try {
        final decoded = json.decode(raw.substring(start, end + 1));
        if (decoded is Map) {
          final err = decoded['error'];
          if (err is Map && err['message'] is String) {
            final prefix = raw.substring(0, start).replaceFirst(RegExp(r'[:\-\s]+$'), '').trim();
            final msg = (err['message'] as String).trim();
            return prefix.isNotEmpty ? '$prefix: $msg' : msg;
          }
        }
      } catch (_) {}
    }
    return null;
  }

  String _redactSecrets(String text) {
    return text.replaceAll(RegExp(r'key=[^&\s"\)]+'), 'key=REDACTED');
  }

  bool _isFallbackAnalysis(AIAnalysis analysis) => isFallbackAnalysis(analysis);

  Future<({String base64Data, String mimeType, int byteCount})>
      _prepareImageForVision(File imageFile) async {
    try {
      final compressed = await FlutterImageCompress.compressWithFile(
        imageFile.absolute.path,
        minWidth: 1600,
        minHeight: 1600,
        quality: 82,
        format: CompressFormat.jpeg,
      );
      if (compressed != null && compressed.isNotEmpty) {
        return (
          base64Data: base64Encode(compressed),
          mimeType: 'image/jpeg',
          byteCount: compressed.length,
        );
      }
    } catch (e) {
      debugPrint('LLMService._prepareImageForVision fallback to raw bytes: $e');
    }
    final rawBytes = await imageFile.readAsBytes();
    return (
      base64Data: base64Encode(rawBytes),
      mimeType: _getMimeType(imageFile.path),
      byteCount: rawBytes.length,
    );
  }

  String _extractGeminiText(dynamic data) {
    if (data is! Map) {
      throw Exception('Unexpected Gemini response format');
    }
    final candidates = data['candidates'];
    if (candidates is List && candidates.isNotEmpty) {
      final content = candidates.first['content'];
      final parts = content is Map ? content['parts'] : null;
      if (parts is List && parts.isNotEmpty) {
        final buffer = StringBuffer();
        for (final part in parts) {
          if (part is Map && part['thought'] != true && part['text'] is String) {
            buffer.write(part['text'] as String);
          }
        }
        final text = buffer.toString().trim();
        if (text.isNotEmpty) return text;
      }
      final finishReason = candidates.first['finishReason'];
      if (finishReason != null && finishReason != 'STOP') {
        throw Exception('Gemini stopped with reason: $finishReason');
      }
    }
    final promptFeedback = data['promptFeedback'];
    if (promptFeedback is Map && promptFeedback['blockReason'] != null) {
      throw Exception(
        'Gemini blocked the image (${promptFeedback['blockReason']})',
      );
    }
    throw Exception('Gemini returned no text content');
  }

  // --- GEMINI VISION IMPLEMENTATION ---
  Future<AIAnalysis> _analyzeImageGemini(
    String base64Image,
    String mimeType,
    String prompt,
    String apiKey,
    String model, {
    String endpoint = '',
  }) async {
    final activeModel = model.isNotEmpty ? model : 'gemini-3.5-flash-lite';
    final base = endpoint.trim().isNotEmpty
        ? endpoint.trim().replaceFirst(RegExp(r'/+$'), '')
        : 'https://generativelanguage.googleapis.com';
    final candidateModels = <String>[
      activeModel,
      'gemini-3.5-flash',
      'gemini-3-flash-preview',
      'gemini-3.1-flash-lite-preview',
    ].toSet().toList();

    Future<http.Response> sendForModel(String m, {required bool useJsonMime}) {
      final url = Uri.parse(
        '$base/v1beta/models/$m:generateContent?key=$apiKey',
      );
      final genConfig = <String, dynamic>{
        'temperature': 0.1,
        if (useJsonMime) 'responseMimeType': 'application/json',
      };
      return http
          .post(
            url,
            headers: {'Content-Type': 'application/json'},
            body: json.encode({
              'contents': [
                {
                  'parts': [
                    {'text': prompt},
                    {
                      'inlineData': {'mimeType': mimeType, 'data': base64Image},
                    },
                  ],
                },
              ],
              'generationConfig': genConfig,
            }),
          )
          .timeout(const Duration(seconds: 45));
    }

    String? lastError;
    for (final candidate in candidateModels) {
      try {
        var response = await sendForModel(candidate, useJsonMime: true);
        if (response.statusCode == 400 &&
            response.body.toLowerCase().contains('responsemimetype')) {
          debugPrint(
            'LLMService._analyzeImageGemini($candidate): retrying without responseMimeType',
          );
          response = await sendForModel(candidate, useJsonMime: false);
        }

        if (response.statusCode == 200) {
          final data = json.decode(response.body);
          final content = _extractGeminiText(data);
          debugPrint(
            'LLMService._analyzeImageGemini($candidate): success (${content.length} chars)',
          );
          return _parseAIResponse(content);
        }

        final shortBody = response.body.length > 400
            ? '${response.body.substring(0, 400)}...'
            : response.body;
        final err = 'Gemini Error (${response.statusCode}) on $candidate: $shortBody';
        debugPrint('LLMService._analyzeImageGemini: ${_redactSecrets(err)}');
        lastError = err;

        // Fall back to next free Gemini model on temporary overload or missing model.
        if (response.statusCode == 503 ||
            response.statusCode == 429 ||
            response.statusCode == 404) {
          continue;
        }
        break;
      } catch (e) {
        lastError = e.toString();
        debugPrint(
          'LLMService._analyzeImageGemini($candidate) exception: ${_redactSecrets(lastError)}',
        );
      }
    }

    return _generateFallbackAnalysis(lastError ?? 'Gemini vision request failed.');
  }

  // --- CLAUDE VISION IMPLEMENTATION ---
  Future<AIAnalysis> _analyzeImageClaude(
    String base64Image,
    String mimeType,
    String prompt,
    String apiKey,
    String model,
  ) async {
    final url = Uri.parse('https://api.anthropic.com/v1/messages');
    final activeModel = model.isNotEmpty ? model : 'claude-sonnet-4-20250514';

    try {
      final response = await http.post(
        url,
        headers: {
          'Content-Type': 'application/json',
          'x-api-key': apiKey,
          'anthropic-version': '2023-06-01',
        },
        body: json.encode({
          'model': activeModel,
          'max_tokens': 1000,
          'messages': [
            {
              'role': 'user',
              'content': [
                {
                  'type': 'image',
                  'source': {
                    'type': 'base64',
                    'media_type': mimeType,
                    'data': base64Image,
                  },
                },
                {'type': 'text', 'text': prompt},
              ],
            },
          ],
        }),
      );

      if (response.statusCode == 200) {
        final data = json.decode(response.body);
        final content = data['content'][0]['text'] as String;
        return _parseAIResponse(content);
      } else {
        throw Exception(
          'Claude Error: ${response.statusCode} - ${response.body}',
        );
      }
    } catch (e) {
      return _generateFallbackAnalysis(e.toString());
    }
  }

  // --- LOCAL LLM VISION FALLBACK / OLLAMA LLaVA ---
  Future<AIAnalysis> _analyzeImageLocal(
    File imageFile,
    String prompt,
    String endpoint,
    String model,
  ) async {
    final localBaseUrl = (endpoint.isNotEmpty
            ? endpoint
            : 'http://localhost:11434')
        .replaceFirst(RegExp(r'/+$'), '')
        .replaceFirst(RegExp(r'/v1$'), '');
    final activeModel = model.isNotEmpty
        ? model
        : 'llava'; // Default Ollama vision model
    final url = Uri.parse('$localBaseUrl/api/generate');

    try {
      final imageBytes = await imageFile.readAsBytes();
      final base64Image = base64Encode(imageBytes);

      final response = await http.post(
        url,
        headers: {'Content-Type': 'application/json'},
        body: json.encode({
          'model': activeModel,
          'prompt': prompt,
          'images': [base64Image],
          'stream': false,
          'format': 'json',
        }),
      );

      if (response.statusCode == 200) {
        final data = json.decode(response.body);
        final content = data['response'] as String;
        return _parseAIResponse(content);
      } else {
        throw Exception(
          'Local Ollama Vision failed (is Llava installed?): ${response.statusCode}',
        );
      }
    } catch (e) {
      // Local vision fallback using structural tags
      return _generateFallbackAnalysis(
        'Local LLM (Non-Vision Gemma active). Image stored, but auto-vision analysis requires a local model like LLaVA installed in Ollama. Exception: $e',
      );
    }
  }

  static const Map<String, String> _openRouterHeaders = {
    'HTTP-Referer': 'https://github.com/Shubham-Bhayaje/MEMORY-BOX',
    'X-Title': 'Memory Box',
  };

  String _normalizeOpenAIBaseUrl(
    String url, {
    required String fallback,
    bool ensureV1 = false,
  }) {
    var clean = url.trim().isNotEmpty ? url.trim() : fallback;
    clean = clean.replaceFirst(RegExp(r'/+$'), '');
    if (ensureV1 && !clean.endsWith('/v1')) {
      clean = '$clean/v1';
    }
    return clean;
  }

  // --- OPENAI COMPATIBLE CHAT ASSISTANT ---
  Future<String> _chatOpenAIStyle(
    String systemPrompt,
    String query,
    String apiKey,
    String baseUrl,
    String model, {
    Map<String, String>? extraHeaders,
  }) async {
    final normalizedBase = baseUrl.replaceFirst(RegExp(r'/+$'), '');
    final url = Uri.parse('$normalizedBase/chat/completions');
    try {
      final headers = <String, String>{
        'Content-Type': 'application/json',
        if (apiKey.isNotEmpty) 'Authorization': 'Bearer $apiKey',
        if (extraHeaders != null) ...extraHeaders,
      };

      final response = await http
          .post(
            url,
            headers: headers,
            body: json.encode({
              'messages': [
                {'role': 'system', 'content': systemPrompt},
                {'role': 'user', 'content': query},
              ],
              'model': model,
              'temperature': 0.3,
            }),
          )
          .timeout(const Duration(seconds: 45));

      if (response.statusCode == 200) {
        final data = json.decode(response.body);
        return data['choices'][0]['message']['content'].toString().trim();
      } else {
        return 'API Connection Error: ${response.statusCode} - ${response.body}';
      }
    } catch (e) {
      return 'Failed to reach active model. Please check connection. Error: $e';
    }
  }

  // --- GEMINI CHAT ASSISTANT ---
  Future<String> _chatGemini(
    String systemPrompt,
    String query,
    String apiKey,
    String model,
  ) async {
    final activeModel = model.isNotEmpty ? model : 'gemini-3.5-flash-lite';
    final url = Uri.parse(
      'https://generativelanguage.googleapis.com/v1beta/models/$activeModel:generateContent?key=$apiKey',
    );

    try {
      final response = await http
          .post(
            url,
            headers: {'Content-Type': 'application/json'},
            body: json.encode({
              'contents': [
                {
                  'parts': [
                    {'text': '$systemPrompt\n\nUser Question: $query'},
                  ],
                },
              ],
              'generationConfig': {'temperature': 0.3},
            }),
          )
          .timeout(const Duration(seconds: 30));

      if (response.statusCode == 200) {
        final data = json.decode(response.body);
        return _extractGeminiText(data);
      } else {
        return 'Gemini Error: ${response.statusCode} - ${_redactSecrets(response.body)}';
      }
    } catch (e) {
      return 'Failed to connect to Google Gemini: $e';
    }
  }

  // --- CLAUDE CHAT ASSISTANT ---
  Future<String> _chatClaude(
    String systemPrompt,
    String query,
    String apiKey,
    String model,
  ) async {
    final url = Uri.parse('https://api.anthropic.com/v1/messages');
    final activeModel = model.isNotEmpty ? model : 'claude-sonnet-4-20250514';

    try {
      final response = await http
          .post(
            url,
            headers: {
              'Content-Type': 'application/json',
              'x-api-key': apiKey,
              'anthropic-version': '2023-06-01',
            },
            body: json.encode({
              'model': activeModel,
              'max_tokens': 1000,
              'system': systemPrompt,
              'messages': [
                {'role': 'user', 'content': query},
              ],
              'temperature': 0.3,
            }),
          )
          .timeout(const Duration(seconds: 15));

      if (response.statusCode == 200) {
        final data = json.decode(response.body);
        return data['content'][0]['text'].toString().trim();
      } else {
        return 'Claude Error: ${response.statusCode} - ${response.body}';
      }
    } catch (e) {
      return 'Failed to connect to Anthropic Claude: $e';
    }
  }

  // --- UTILS & HELPERS ---
  String _getMimeType(String path) {
    if (path.endsWith('.png')) return 'image/png';
    if (path.endsWith('.webp')) return 'image/webp';
    return 'image/jpeg';
  }

  AIAnalysis _parseAIResponse(String content) {
    try {
      // Strip markdown code block wrapper if present
      var clean = content.trim();
      if (clean.startsWith('```')) {
        clean = clean.substring(3);
        if (clean.startsWith('json')) {
          clean = clean.substring(4);
        }
      }
      if (clean.endsWith('```')) {
        clean = clean.substring(0, clean.length - 3);
      }
      clean = clean.trim();

      dynamic parsed;
      try {
        parsed = json.decode(clean);
      } catch (_) {
        final start = clean.indexOf('{');
        final end = clean.lastIndexOf('}');
        if (start >= 0 && end > start) {
          parsed = json.decode(clean.substring(start, end + 1));
        } else {
          rethrow;
        }
      }
      if (parsed is List && parsed.isNotEmpty && parsed.first is Map) {
        parsed = parsed.first;
      }
      if (parsed is! Map<String, dynamic>) {
        throw Exception('Expected JSON object, got ${parsed.runtimeType}');
      }
      final safeMap = <String, dynamic>{
        'title': (parsed['title'] ?? '').toString(),
        'description': (parsed['description'] ?? '').toString(),
        'extracted_text': (parsed['extracted_text'] ?? '').toString(),
        'extracted_urls': parsed['extracted_urls'] is List
            ? (parsed['extracted_urls'] as List).map((e) => e.toString()).toList()
            : <String>[],
        'tags': parsed['tags'] is List
            ? (parsed['tags'] as List).map((e) => e.toString()).toList()
            : <String>[],
      };
      final raw = AIAnalysis.fromMap(safeMap);
      final cleanTitle = raw.title.isNotEmpty
          ? MemoryTextUtils.cleanSubjectTitle(raw.title, fallback: '')
          : '';
      final effectiveTitle = cleanTitle.isNotEmpty
          ? cleanTitle
          : MemoryTextUtils.cleanSubjectTitle(raw.description, fallback: '');
      final cleanDesc = MemoryTextUtils.cleanDescription(
        raw.description,
        title: effectiveTitle,
      );
      final cleanExtracted = MemoryTextUtils.cleanExtractedImageText(
        raw.extractedText,
      );
      return AIAnalysis(
        title: effectiveTitle,
        description: cleanDesc,
        extractedText: cleanExtracted,
        extractedUrls: raw.extractedUrls,
        tags: raw.tags,
      );
    } catch (e) {
      return _generateFallbackAnalysis(
        'Error parsing JSON output: $e\nRaw response: $content',
      );
    }
  }

  AIAnalysis _generateFallbackAnalysis(String errorMsg) {
    final safeMsg = _redactSecrets(errorMsg);
    return AIAnalysis(
      description:
          'Image saved. AI vision analysis encountered an error or needs API keys configured.\nDetails: $safeMsg',
      extractedText: '',
      extractedUrls: [],
      tags: ['imported', 'image'],
    );
  }
}
