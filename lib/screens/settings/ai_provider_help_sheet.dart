import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';
import '../../theme/app_theme.dart';
import 'settings_providers.dart';

class ProviderGuide {
  final String key;
  final String name;
  final String tag;
  final Color color;
  final IconData icon;
  final String portalUrl;
  final String portalButtonText;
  final String summary;
  final List<String> steps;
  final String defaultModel;
  final List<String> popularModels;
  final String? mobileTip;
  final bool isFree;

  const ProviderGuide({
    required this.key,
    required this.name,
    required this.tag,
    required this.color,
    required this.icon,
    required this.portalUrl,
    required this.portalButtonText,
    required this.summary,
    required this.steps,
    required this.defaultModel,
    required this.popularModels,
    this.mobileTip,
    required this.isFree,
  });
}

class AiProviderHelpSheet extends StatefulWidget {
  final String initialProvider;
  final ValueChanged<String> onSelectProvider;
  final ValueChanged<String> onOpenPortal;

  const AiProviderHelpSheet({
    super.key,
    required this.initialProvider,
    required this.onSelectProvider,
    required this.onOpenPortal,
  });

  @override
  State<AiProviderHelpSheet> createState() => AiProviderHelpSheetState();
}

class AiProviderHelpSheetState extends State<AiProviderHelpSheet> {
  late String _activeKey;

  static const List<ProviderGuide> _guides = [
    ProviderGuide(
      key: 'github',
      name: 'GitHub Models',
      tag: 'Free with GitHub Account',
      color: Color(0xFF6E40C9),
      icon: Icons.code_rounded,
      portalUrl: 'https://github.com/marketplace/models',
      portalButtonText: 'Open GitHub Models Portal',
      summary:
          'Completely free with your existing GitHub account! Access GPT-4o-mini, Llama 3.1, and Mistral directly via a personal access token without a credit card.',
      steps: [
        'Sign in to your GitHub account (or create a free one at github.com).',
        'Go to github.com/marketplace/models or Settings → Developer settings → Personal access tokens.',
        'Generate a new personal token (Classic or Fine-grained) with default read permissions and copy it.',
        'Paste your token (starts with github_pat_ or ghp_) into the API Key field in Memory Box.',
        'Set Model Name to "openai/gpt-4o-mini" and tap "Test Connection" to verify.',
      ],
      defaultModel: 'openai/gpt-4o-mini',
      popularModels: [
        'openai/gpt-4o-mini',
        'openai/gpt-4o',
        'meta/meta-llama-3.1-70b-instruct',
        'mistralai/mistral-large-2407',
      ],
      mobileTip:
          'Ideal for mobile use: completely cloud-hosted, ultra-low latency, and requires zero PC setup.',
      isFree: true,
    ),
    ProviderGuide(
      key: 'gemini',
      name: 'Google Gemini',
      tag: 'Best Free Cloud Tier (No Card)',
      color: Color(0xFF1A73E8),
      icon: Icons.auto_awesome_rounded,
      portalUrl: 'https://aistudio.google.com/app/apikey',
      portalButtonText: 'Get Google AI Studio Key',
      summary:
          'Best free cloud option with large context, vision, and audio support. Use gemini-3.5-flash-lite as default for reliable responses; note gemini-2.5-pro/flash are retired for new keys and gemini-3.1-pro-preview is paid-only.',
      steps: [
        'Visit Google AI Studio at aistudio.google.com and sign in with your Google account.',
        'Click the blue "Get API key" button in the navigation bar.',
        'Click "Create API key in new project" and copy your secret key.',
        'Paste the key (starts with AIza...) into the API Key field in Memory Box.',
        'Set model to "gemini-3.5-flash-lite" (or gemini-3.5-flash) and tap "Test".',
      ],
      defaultModel: 'gemini-3.5-flash-lite',
      popularModels: [
        'gemini-3.5-flash-lite',
        'gemini-3.5-flash',
        'gemini-3-flash-preview',
        'gemini-3.1-flash-lite-preview',
      ],
      mobileTip:
          'Best all-round choice for mobile: handles screenshots, photos, voice fallback, and chat. Switch to OpenRouter (:free) if Gemini hits peak 503 limits.',
      isFree: true,
    ),
    ProviderGuide(
      key: 'groq',
      name: 'Groq',
      tag: 'Free Tier — Very Fast (No Vision)',
      color: Color(0xFFF55036),
      icon: Icons.bolt_rounded,
      portalUrl: 'https://console.groq.com/keys',
      portalButtonText: 'Get Groq API Key',
      summary:
          'Very fast free-tier cloud inference (no card required). Capped around ~8,000 TPM, ~100 RPD, and 200,000 TPD — large prompts may trigger 20–35s waits. Text-only (no vision).',
      steps: [
        'Sign in at console.groq.com with your Google or GitHub account.',
        'Open API Keys and click "Create API Key".',
        'Copy your key (starts with gsk_...) and paste it into Memory Box.',
        'Keep Endpoint as https://api.groq.com/openai/v1.',
        'Select "openai/gpt-oss-120b" (default), "openai/gpt-oss-20b", or "qwen/qwen3.8-27b".',
      ],
      defaultModel: 'openai/gpt-oss-120b',
      popularModels: [
        'openai/gpt-oss-120b',
        'openai/gpt-oss-20b',
        'qwen/qwen3.8-27b',
      ],
      mobileTip:
          'Groq models here do not support vision. Memory Box automatically falls back to another configured vision provider (like Gemini) for photos and screenshots.',
      isFree: true,
    ),
    ProviderGuide(
      key: 'openrouter',
      name: 'OpenRouter',
      tag: '\$0 Free Models (:free, No Card)',
      color: Color(0xFF6366F1),
      icon: Icons.alt_route_rounded,
      portalUrl: 'https://openrouter.ai/keys',
      portalButtonText: 'Get OpenRouter API Key',
      summary:
          'Access \$0 free models with no card required: 20 RPM and 50 requests/day free (1,000 RPD if you ever buy \$10 lifetime credits). Great backup when Gemini hits 503.',
      steps: [
        'Create or sign in to your account at openrouter.ai.',
        'Open Keys (openrouter.ai/keys) and click "Create Key".',
        'Copy the key (starts with sk-or-...) and paste it into Memory Box.',
        'Keep Endpoint as https://openrouter.ai/api/v1.',
        'Use "openrouter/free" (auto-picks a free model) or any model ID ending in ":free".',
      ],
      defaultModel: 'openrouter/free',
      popularModels: [
        'openrouter/free',
      ],
      mobileTip:
          'Use "openrouter/free" for automatic free-model routing, or paste any :free model ID from OpenRouter. If a routed model is text-only, vision falls back to Gemini/etc.',
      isFree: true,
    ),
    ProviderGuide(
      key: 'local',
      name: 'Local Ollama',
      tag: '100% Free & Unlimited (Local PC)',
      color: Color(0xFF10B981),
      icon: Icons.dns_rounded,
      portalUrl: 'https://ollama.com',
      portalButtonText: 'Download Ollama (PC/Mac/Linux)',
      summary:
          '100% free and unlimited open-source LLMs on your own computer. No API rate limits or daily caps; speed depends on your CPU/RAM/GPU. No vision by default (pull llava for vision).',
      steps: [
        'Download and install Ollama from ollama.com on your PC, Mac, or Linux machine.',
        'Open terminal or PowerShell and run: ollama run qwen2.5:14b (or qwen2.5:7b).',
        'Allow phone Wi-Fi connections by setting the environment variable OLLAMA_HOST=0.0.0.0:11434 before launching Ollama (on Windows: set OLLAMA_HOST=0.0.0.0:11434 && ollama serve).',
        'Find your computer’s local Wi-Fi IP address (run "ipconfig" on Windows or "ifconfig" on Mac/Linux to find your IPv4 like 192.168.1.15).',
        'Connect your phone to the same Wi-Fi network as your computer.',
        'In Memory Box API Endpoint, enter: http://<YOUR_PC_IP>:11434/v1 (e.g. http://192.168.1.15:11434/v1). API Key can be left blank.',
      ],
      defaultModel: 'qwen2.5:14b',
      popularModels: [
        'qwen2.5:14b',
        'qwen2.5:7b',
        'llama3.2',
        'mistral',
        'llava',
      ],
      mobileTip:
          'IMPORTANT FOR PHONES: Do NOT use "localhost" or "127.0.0.1" on your phone — on mobile, localhost points to the phone itself, not your PC! You must use your PC\'s Wi-Fi IP (e.g. 192.168.x.x).',
      isFree: true,
    ),
    ProviderGuide(
      key: 'grok',
      name: 'xAI Grok',
      tag: 'Promo Credits / Pay-as-you-go',
      color: Color(0xFF111827),
      icon: Icons.flare_rounded,
      portalUrl: 'https://console.x.ai/',
      portalButtonText: 'Open xAI Console',
      summary:
          'Sign-up promo credits (typically \$25; optional data-sharing bonus after spending \$5, not permanently unlimited free). Separate from X Premium / SuperGrok subscriptions. Supports vision.',
      steps: [
        'Sign in at console.x.ai (separate from X Premium / SuperGrok).',
        'Create an API key under API Keys and copy it (starts with xai-...).',
        'Paste the key into Memory Box and keep Endpoint as https://api.x.ai/v1.',
        'Choose "grok-3" (default) or "grok-3-mini" and tap "Test".',
      ],
      defaultModel: 'grok-3',
      popularModels: [
        'grok-3',
        'grok-3-mini',
      ],
      mobileTip:
          'Supports vision for photos and screenshots. Pay-as-you-go after promo credits expire.',
      isFree: false,
    ),
    ProviderGuide(
      key: 'openai',
      name: 'OpenAI',
      tag: 'Paid API (No Permanent Free Tier)',
      color: Color(0xFF10A37F),
      icon: Icons.psychology_rounded,
      portalUrl: 'https://platform.openai.com/api-keys',
      portalButtonText: 'OpenAI API Keys Dashboard',
      summary:
          'Paid API requiring billing credits (no permanent free tier). Supports GPT-4.1 chat, vision, and native Whisper speech-to-text integration.',
      steps: [
        'Sign in to platform.openai.com (note: platform API is separate from ChatGPT Plus).',
        'Go to Settings → Billing and add prepaid API credits (\$5 minimum).',
        'Go to Dashboard → API keys and click "Create new secret key".',
        'Copy the secret key (starts with sk-...) immediately and save it securely.',
        'Paste the key into Memory Box and use "gpt-4.1-mini" or "gpt-4.1".',
      ],
      defaultModel: 'gpt-4.1-mini',
      popularModels: [
        'gpt-4.1-mini',
        'gpt-4.1',
        'gpt-4o-mini',
      ],
      mobileTip:
          'Requires active developer billing credits. Supports both vision and Whisper audio transcription.',
      isFree: false,
    ),
    ProviderGuide(
      key: 'deepseek',
      name: 'DeepSeek',
      tag: 'Paid API — Very Low Cost',
      color: Color(0xFF4D6BFE),
      icon: Icons.waves_rounded,
      portalUrl: 'https://platform.deepseek.com/api_keys',
      portalButtonText: 'DeepSeek API Keys',
      summary:
          'Very low-cost paid API (no permanent free tier). Strong reasoning and chat quality via deepseek-chat. Requires billing credits.',
      steps: [
        'Sign in at platform.deepseek.com.',
        'Add billing credits under Top up.',
        'Open API Keys, create a new key (starts with sk-...), and copy it.',
        'Paste it into Memory Box and keep Endpoint as https://api.deepseek.com/v1.',
        'Use "deepseek-chat" and tap "Test".',
      ],
      defaultModel: 'deepseek-chat',
      popularModels: [
        'deepseek-chat',
      ],
      mobileTip:
          'Text-only API here — photo and screenshot analysis falls back to another configured vision provider (like Gemini).',
      isFree: false,
    ),
    ProviderGuide(
      key: 'claude',
      name: 'Anthropic Claude',
      tag: 'Paid API / Credits Required',
      color: Color(0xFFD97706),
      icon: Icons.hub_rounded,
      portalUrl: 'https://console.anthropic.com/settings/keys',
      portalButtonText: 'Anthropic Console Keys',
      summary:
          'Paid API (or Claude Code subscription separately). Supports Claude Sonnet 4 and Haiku 4.5 for nuanced memory synthesis, chat, and vision.',
      steps: [
        'Sign in to console.anthropic.com (Anthropic developer platform).',
        'Navigate to Plans & Billing to add prepaid API credits.',
        'Navigate to Settings → API Keys and click "Create Key".',
        'Copy the key (starts with sk-ant-...).',
        'Paste into Memory Box API Key field and use "claude-sonnet-4-20250514" or "claude-haiku-4-5-20251001".',
      ],
      defaultModel: 'claude-sonnet-4-20250514',
      popularModels: [
        'claude-sonnet-4-20250514',
        'claude-haiku-4-5-20251001',
      ],
      mobileTip:
          'Requires prepaid credits in the Anthropic Console. Uses Anthropic Messages format natively with vision support.',
      isFree: false,
    ),
    ProviderGuide(
      key: 'huggingface',
      name: 'Hugging Face',
      tag: 'Open-Source Hub',
      color: Color(0xFFFFAC33),
      icon: Icons.emoji_emotions_rounded,
      portalUrl: 'https://huggingface.co/settings/tokens',
      portalButtonText: 'Hugging Face Access Tokens',
      summary:
          'Access thousands of open-source models using Hugging Face serverless Inference API with your community account.',
      steps: [
        'Create or sign in to your account at huggingface.co.',
        'Go to Settings → Access Tokens.',
        'Create a new token with "Read" scope and copy it.',
        'Paste the token (starts with hf_...) into the Memory Box API Key field.',
        'Enter any supported model repository ID (e.g. meta-llama/Meta-Llama-3-8B-Instruct).',
      ],
      defaultModel: 'meta-llama/Meta-Llama-3-8B-Instruct',
      popularModels: [
        'meta-llama/Meta-Llama-3-8B-Instruct',
        'mistralai/Mistral-7B-Instruct-v0.3',
        'Qwen/Qwen2.5-7B-Instruct',
      ],
      mobileTip:
          'Serverless models may require 10-20 seconds for cold start on first request if dormant.',
      isFree: true,
    ),
  ];

  @override
  void initState() {
    super.initState();
    _activeKey = widget.initialProvider;
  }

  ProviderGuide get _currentGuide {
    return _guides.firstWhere(
      (g) => g.key == _activeKey,
      orElse: () => _guides.first,
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final guide = _currentGuide;
    final maxSheetHeight = MediaQuery.of(context).size.height * 0.88;
    return SizedBox(
      height: maxSheetHeight,
      child: Container(
        decoration: BoxDecoration(
          color: isDark ? const Color(0xFF1E1E2E) : Colors.white,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.2),
              blurRadius: 20,
              offset: const Offset(0, -4),
            ),
          ],
        ),
        child: SafeArea(
          top: false,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Center(
                child: Container(
                  margin: const EdgeInsets.only(top: 12, bottom: 8),
                  width: 44,
                  height: 4,
                  decoration: BoxDecoration(
                    color: (isDark ? Colors.white : Colors.black)
                        .withValues(alpha: 0.2),
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 4, 12, 12),
                child: Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        color: AppTheme.primary.withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: const Icon(
                        Icons.menu_book_rounded,
                        color: AppTheme.primary,
                        size: 22,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'AI Provider Setup Guide',
                            style: GoogleFonts.outfit(
                              fontSize: 18,
                              fontWeight: FontWeight.w700,
                              color: isDark ? Colors.white : AppTheme.onSurface,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            'How to get API keys & connect models',
                            style: GoogleFonts.inter(
                              fontSize: 12.5,
                              color: AppTheme.outline,
                            ),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      icon: const Icon(Icons.close_rounded),
                      onPressed: () => Navigator.of(context).pop(),
                      tooltip: 'Close',
                    ),
                  ],
                ),
              ),
              const Divider(height: 1),
              Container(
                padding:
                    const EdgeInsets.symmetric(vertical: 10, horizontal: 16),
                color: isDark
                    ? Colors.white.withValues(alpha: 0.02)
                    : Colors.grey.withValues(alpha: 0.04),
                child: SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: _guides.map((g) {
                      final isSelected = g.key == _activeKey;
                      return Padding(
                        padding: const EdgeInsets.only(right: 8.0),
                        child: FilterChip(
                          selected: isSelected,
                          showCheckmark: false,
                          avatar: Icon(
                            g.icon,
                            size: 16,
                            color: isSelected
                                ? Colors.white
                                : (isDark ? Colors.white70 : Colors.black87),
                          ),
                          label: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                g.name,
                                style: TextStyle(
                                  fontSize: 12.5,
                                  fontWeight: isSelected
                                      ? FontWeight.w700
                                      : FontWeight.w500,
                                  color: isSelected
                                      ? Colors.white
                                      : (isDark
                                          ? Colors.white
                                          : AppTheme.onSurface),
                                ),
                              ),
                              if (g.isFree) ...[
                                const SizedBox(width: 5),
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 4.5,
                                    vertical: 1,
                                  ),
                                  decoration: BoxDecoration(
                                    color: isSelected
                                        ? Colors.white.withValues(alpha: 0.25)
                                        : AppTheme.success
                                            .withValues(alpha: 0.18),
                                    borderRadius: BorderRadius.circular(4),
                                  ),
                                  child: Text(
                                    'FREE',
                                    style: TextStyle(
                                      fontSize: 9,
                                      fontWeight: FontWeight.w800,
                                      color: isSelected
                                          ? Colors.white
                                          : AppTheme.success,
                                    ),
                                  ),
                                ),
                              ],
                            ],
                          ),
                          selectedColor: g.color,
                          backgroundColor: isDark
                              ? const Color(0xFF28283C)
                              : const Color(0xFFF0F2F6),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 4,
                            vertical: 2,
                          ),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(20),
                            side: BorderSide(
                              color: isSelected
                                  ? g.color
                                  : (isDark
                                      ? Colors.white12
                                      : Colors.grey.shade300),
                            ),
                          ),
                          onSelected: (_) {
                            setState(() {
                              _activeKey = g.key;
                            });
                          },
                        ),
                      );
                    }).toList(),
                  ),
                ),
              ),
              const Divider(height: 1),
              Expanded(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(20, 16, 20, 20),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Container(
                        padding: const EdgeInsets.all(16),
                        decoration: BoxDecoration(
                          color:
                              guide.color.withValues(alpha: isDark ? 0.12 : 0.08),
                          borderRadius: BorderRadius.circular(16),
                          border: Border.all(
                            color: guide.color.withValues(alpha: 0.3),
                            width: 1.2,
                          ),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Container(
                                  padding: const EdgeInsets.all(8),
                                  decoration: BoxDecoration(
                                    color: guide.color.withValues(alpha: 0.2),
                                    shape: BoxShape.circle,
                                  ),
                                  child: Icon(
                                    guide.icon,
                                    color: guide.color,
                                    size: 20,
                                  ),
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        guide.name,
                                        style: GoogleFonts.outfit(
                                          fontSize: 17,
                                          fontWeight: FontWeight.w700,
                                          color: isDark
                                              ? Colors.white
                                              : AppTheme.onSurface,
                                        ),
                                      ),
                                      Text(
                                        guide.tag,
                                        style: TextStyle(
                                          fontSize: 12,
                                          fontWeight: FontWeight.w600,
                                          color: guide.color,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 10),
                            Text(
                              guide.summary,
                              style: GoogleFonts.inter(
                                fontSize: 13,
                                height: 1.45,
                                color: isDark ? Colors.white70 : Colors.black87,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 18),
                      Row(
                        children: [
                          const Icon(
                            Icons.format_list_numbered_rounded,
                            size: 18,
                            color: AppTheme.primary,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              'Step-by-Step Setup',
                              style: GoogleFonts.outfit(
                                fontSize: 15,
                                fontWeight: FontWeight.w700,
                                color:
                                    isDark ? Colors.white : AppTheme.onSurface,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      ...guide.steps.asMap().entries.map((entry) {
                        final index = entry.key + 1;
                        final text = entry.value;
                        return Container(
                          margin: const EdgeInsets.only(bottom: 8),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 11,
                          ),
                          decoration: BoxDecoration(
                            color: isDark
                                ? const Color(0xFF262638)
                                : const Color(0xFFF8F9FB),
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(
                              color: isDark
                                  ? Colors.white.withValues(alpha: 0.07)
                                  : Colors.grey.shade300,
                            ),
                          ),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Container(
                                width: 22,
                                height: 22,
                                alignment: Alignment.center,
                                decoration: BoxDecoration(
                                  color: guide.color.withValues(alpha: 0.18),
                                  shape: BoxShape.circle,
                                ),
                                child: Text(
                                  '$index',
                                  style: TextStyle(
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w800,
                                    color: guide.color,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Text(
                                  text,
                                  style: GoogleFonts.inter(
                                    fontSize: 13,
                                    height: 1.4,
                                    color: isDark
                                        ? Colors.white.withValues(alpha: 0.9)
                                        : Colors.black87,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        );
                      }),
                      if (guide.mobileTip != null) ...[
                        const SizedBox(height: 12),
                        Container(
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: (guide.key == 'local'
                                    ? AppTheme.warning
                                    : AppTheme.primary)
                                .withValues(alpha: 0.08),
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(
                              color: (guide.key == 'local'
                                      ? AppTheme.warning
                                      : AppTheme.primary)
                                  .withValues(alpha: 0.28),
                            ),
                          ),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Icon(
                                guide.key == 'local'
                                    ? Icons.wifi_find_rounded
                                    : Icons.info_outline_rounded,
                                size: 20,
                                color: guide.key == 'local'
                                    ? AppTheme.warning
                                    : AppTheme.primary,
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Text(
                                  guide.mobileTip!,
                                  style: GoogleFonts.inter(
                                    fontSize: 12.5,
                                    height: 1.4,
                                    fontWeight: FontWeight.w500,
                                    color: guide.key == 'local'
                                        ? (isDark
                                            ? const Color(0xFFFFB74D)
                                            : const Color(0xFFC65100))
                                        : (isDark
                                            ? const Color(0xFF81D4FA)
                                            : const Color(0xFF0277BD)),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                      const SizedBox(height: 18),
                      Row(
                        children: [
                          const Icon(
                            Icons.psychology_rounded,
                            size: 18,
                            color: AppTheme.primary,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              'Recommended Models (Tap to copy)',
                              style: GoogleFonts.outfit(
                                fontSize: 14.5,
                                fontWeight: FontWeight.w700,
                                color:
                                    isDark ? Colors.white : AppTheme.onSurface,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: guide.popularModels.map((m) {
                          final isDefault = m == guide.defaultModel;
                          final cap = modelCapabilityLabel(m);
                          final isMultimodal = cap.contains('Image');
                          return ActionChip(
                            avatar: Icon(
                              isDefault
                                  ? Icons.star_rounded
                                  : Icons.copy_rounded,
                              size: 15,
                              color: isDefault ? AppTheme.primary : guide.color,
                            ),
                            label: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Flexible(
                                  child: Text(
                                    m,
                                    overflow: TextOverflow.ellipsis,
                                    style: GoogleFonts.firaCode(
                                      fontSize: 11.5,
                                      fontWeight: isDefault
                                          ? FontWeight.w700
                                          : FontWeight.w500,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 6),
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 5,
                                    vertical: 1.5,
                                  ),
                                  decoration: BoxDecoration(
                                    color: (isMultimodal
                                            ? AppTheme.secondary
                                            : AppTheme.outline)
                                        .withValues(alpha: 0.16),
                                    borderRadius: BorderRadius.circular(4),
                                  ),
                                  child: Text(
                                    cap,
                                    style: GoogleFonts.inter(
                                      fontSize: 9.5,
                                      fontWeight: FontWeight.w700,
                                      color: isMultimodal
                                          ? AppTheme.secondary
                                          : AppTheme.onSurfaceVariant,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            backgroundColor: isDark
                                ? const Color(0xFF262638)
                                : const Color(0xFFF1F3F7),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(10),
                              side: BorderSide(
                                color: isDefault
                                    ? AppTheme.primary.withValues(alpha: 0.4)
                                    : (isDark
                                        ? Colors.white10
                                        : Colors.grey.shade300),
                              ),
                            ),
                            onPressed: () {
                              Clipboard.setData(ClipboardData(text: m));
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(
                                  content: Text('Copied "$m" to clipboard'),
                                  behavior: SnackBarBehavior.floating,
                                  duration: const Duration(seconds: 1),
                                ),
                              );
                            },
                          );
                        }).toList(),
                      ),
                    ],
                  ),
                ),
              ),
              const Divider(height: 1),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 10, 16, 14),
                child: Row(
                  children: [
                    Expanded(
                      child: OutlinedButton(
                        onPressed: () => widget.onOpenPortal(guide.key),
                        style: OutlinedButton.styleFrom(
                          foregroundColor: guide.color,
                          side: BorderSide(
                              color: guide.color.withValues(alpha: 0.6)),
                          padding: const EdgeInsets.symmetric(
                            vertical: 12,
                            horizontal: 8,
                          ),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                        ),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(Icons.open_in_new_rounded, size: 15),
                            const SizedBox(width: 6),
                            Flexible(
                              child: Text(
                                guide.portalButtonText,
                                overflow: TextOverflow.ellipsis,
                                maxLines: 1,
                                style: const TextStyle(fontSize: 12),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: ElevatedButton(
                        onPressed: () => widget.onSelectProvider(guide.key),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: guide.color,
                          padding: const EdgeInsets.symmetric(
                            vertical: 12,
                            horizontal: 8,
                          ),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                        ),
                        child: const Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(Icons.check_circle_rounded,
                                size: 15, color: Colors.white),
                            SizedBox(width: 6),
                            Flexible(
                              child: Text(
                                'Select & Use',
                                overflow: TextOverflow.ellipsis,
                                maxLines: 1,
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w700,
                                  color: Colors.white,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
