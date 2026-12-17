import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

String modelCapabilityLabel(String model) {
  final lower = model.toLowerCase();
  if (lower == 'openrouter/free') return 'Auto';
  if (lower == 'llava') return 'Image';
  if (lower.contains('gemini-') ||
      lower.contains('gpt-4o') ||
      lower.contains('gpt-4.1') ||
      lower.contains('grok-3') ||
      lower.contains('claude-sonnet-4') ||
      lower.contains('claude-haiku-4') ||
      lower.contains('claude-3-5') ||
      lower.contains('-vl') ||
      lower.contains('vision')) {
    return 'Text + Image';
  }
  return 'Text';
}

const List<Map<String, dynamic>> kAiProviders = [
  {
    'key': 'gemini',
    'name': 'Google Gemini',
    'icon': Icons.diamond_rounded,
    'color': Color(0xFF4285F4),
    'description': 'Free cloud tier with large context, vision, and audio',
    'defaultEndpoint': 'https://generativelanguage.googleapis.com',
    'defaultModel': 'gemini-3.5-flash-lite',
    'recommendedModels': [
      'gemini-3.5-flash-lite',
      'gemini-3.5-flash',
      'gemini-3-flash-preview',
      'gemini-3.1-flash-lite-preview',
    ],
    'needsKey': true,
    'supportsSTT': true,
    'supportsVision': true,
  },
  {
    'key': 'groq',
    'name': 'Groq (Free Tier)',
    'icon': Icons.bolt_rounded,
    'color': Color(0xFFF55036),
    'description': 'Ultra-fast free cloud models (text-only, no vision)',
    'defaultEndpoint': 'https://api.groq.com/openai/v1',
    'defaultModel': 'openai/gpt-oss-120b',
    'recommendedModels': [
      'openai/gpt-oss-120b',
      'openai/gpt-oss-20b',
      'qwen/qwen3.8-27b',
    ],
    'needsKey': true,
    'supportsSTT': false,
    'supportsVision': false,
  },
  {
    'key': 'openrouter',
    'name': 'OpenRouter (:free)',
    'icon': Icons.alt_route_rounded,
    'color': Color(0xFF6366F1),
    'description': 'Free :free models backup (20 RPM / 50 RPD free tier)',
    'defaultEndpoint': 'https://openrouter.ai/api/v1',
    'defaultModel': 'openrouter/free',
    'recommendedModels': [
      'openrouter/free',
    ],
    'needsKey': true,
    'supportsSTT': false,
    'supportsVision': true,
  },
  {
    'key': 'local',
    'name': 'Local Ollama',
    'icon': Icons.computer_rounded,
    'color': Color(0xFF10B981),
    'description': '100% free local models on your PC (no vision by default)',
    'defaultEndpoint': 'http://localhost:11434',
    'defaultModel': 'qwen2.5:14b',
    'recommendedModels': [
      'qwen2.5:14b',
      'qwen2.5:7b',
      'llama3.2',
      'llava',
    ],
    'needsKey': false,
    'supportsSTT': true,
    'supportsVision': true,
  },
  {
    'key': 'github',
    'name': 'GitHub Models',
    'icon': Icons.code_rounded,
    'color': Color(0xFF0F172A),
    'description': 'Hosted models using your GitHub token',
    'defaultEndpoint': 'https://models.github.ai/inference',
    'defaultModel': 'openai/gpt-4o-mini',
    'recommendedModels': [
      'openai/gpt-4o-mini',
      'openai/gpt-4o',
    ],
    'needsKey': true,
    'supportsSTT': false,
    'supportsVision': true,
  },
  {
    'key': 'huggingface',
    'name': 'Hugging Face',
    'icon': Icons.hub_rounded,
    'color': Color(0xFFFFD21E),
    'description': 'Open-source models via Hugging Face Inference API',
    'defaultEndpoint': 'https://router.huggingface.co/v1',
    'defaultModel': 'meta-llama/Llama-3.3-70B-Instruct',
    'recommendedModels': [
      'meta-llama/Llama-3.3-70B-Instruct',
      'Qwen/Qwen2.5-VL-7B-Instruct',
    ],
    'needsKey': true,
    'supportsSTT': true,
    'supportsVision': true,
  },
  {
    'key': 'grok',
    'name': 'xAI Grok',
    'icon': Icons.flare_rounded,
    'color': Color(0xFF111827),
    'description': 'Promo credits / pay-as-you-go API with vision support',
    'defaultEndpoint': 'https://api.x.ai/v1',
    'defaultModel': 'grok-3',
    'recommendedModels': [
      'grok-3',
      'grok-3-mini',
    ],
    'needsKey': true,
    'supportsSTT': false,
    'supportsVision': true,
  },
  {
    'key': 'openai',
    'name': 'OpenAI (GPT-4.1)',
    'icon': Icons.auto_awesome_rounded,
    'color': Color(0xFF10A37F),
    'description': 'Paid API for chat, vision, and Whisper transcription',
    'defaultEndpoint': 'https://api.openai.com/v1',
    'defaultModel': 'gpt-4.1-mini',
    'recommendedModels': [
      'gpt-4.1-mini',
      'gpt-4.1',
      'gpt-4o-mini',
    ],
    'needsKey': true,
    'supportsSTT': true,
    'supportsVision': true,
  },
  {
    'key': 'deepseek',
    'name': 'DeepSeek',
    'icon': Icons.waves_rounded,
    'color': Color(0xFF4D6BFE),
    'description': 'Low-cost paid API (text-only, no vision)',
    'defaultEndpoint': 'https://api.deepseek.com/v1',
    'defaultModel': 'deepseek-chat',
    'recommendedModels': [
      'deepseek-chat',
    ],
    'needsKey': true,
    'supportsSTT': false,
    'supportsVision': false,
  },
  {
    'key': 'claude',
    'name': 'Anthropic Claude',
    'icon': Icons.psychology_alt_rounded,
    'color': Color(0xFFDA7756),
    'description': 'Paid API for Claude chat and vision',
    'defaultEndpoint': 'https://api.anthropic.com/v1',
    'defaultModel': 'claude-sonnet-4-20250514',
    'recommendedModels': [
      'claude-sonnet-4-20250514',
      'claude-haiku-4-5-20251001',
    ],
    'needsKey': true,
    'supportsSTT': false,
    'supportsVision': true,
  },
];

Map<String, dynamic> aiProviderByKey(String key) {
  return kAiProviders.firstWhere(
    (p) => p['key'] == key,
    orElse: () => kAiProviders.first,
  );
}

String aiProviderKeyHint(String provider) {
  switch (provider) {
    case 'github':
      return 'github_pat_... or ghp_...';
    case 'openai':
      return 'sk-...';
    case 'gemini':
      return 'AIza... or AQ....';
    case 'groq':
      return 'gsk_...';
    case 'openrouter':
      return 'sk-or-...';
    case 'grok':
      return 'xai-...';
    case 'deepseek':
      return 'sk-...';
    case 'claude':
      return 'sk-ant-...';
    case 'huggingface':
      return 'hf_...';
    default:
      return 'API key';
  }
}

String aiProviderKeyUrl(String provider) {
  switch (provider) {
    case 'github':
      return 'https://github.com/settings/tokens';
    case 'openai':
      return 'https://platform.openai.com/api-keys';
    case 'gemini':
      return 'https://aistudio.google.com/app/apikey';
    case 'groq':
      return 'https://console.groq.com/keys';
    case 'openrouter':
      return 'https://openrouter.ai/keys';
    case 'grok':
      return 'https://console.x.ai/';
    case 'deepseek':
      return 'https://platform.deepseek.com/api_keys';
    case 'claude':
      return 'https://console.anthropic.com/settings/keys';
    case 'huggingface':
      return 'https://huggingface.co/settings/tokens';
    case 'local':
      return 'https://ollama.com';
    default:
      return 'https://github.com/settings/tokens';
  }
}

Future<void> openAiProviderKeyUrl(BuildContext context, String provider) async {
  final url = aiProviderKeyUrl(provider);
  try {
    final uri = Uri.parse(url);
    if (await canLaunchUrl(uri)) {
      await launchUrl(uri, mode: LaunchMode.externalApplication);
    } else if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Portal link: $url')),
      );
    }
  } catch (e) {
    debugPrint('Failed to open key URL: $e');
  }
}
