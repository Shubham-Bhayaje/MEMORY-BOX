import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:http/http.dart' as http;
import '../../database/db_helper.dart';
import '../../theme/app_theme.dart';
import '../../utils/error_handler.dart';
import '../../utils/input_validator.dart';
import 'ai_provider_help_sheet.dart';
import 'security_privacy_settings_page.dart';
import 'settings_providers.dart';
import 'settings_shared.dart';

class AiModelSettingsPage extends StatefulWidget {
  const AiModelSettingsPage({super.key});

  @override
  State<AiModelSettingsPage> createState() => _AiModelSettingsPageState();
}

class _AiModelSettingsPageState extends State<AiModelSettingsPage> {
  final _dbHelper = DBHelper();
  final _apiKeyController = TextEditingController();
  final _endpointController = TextEditingController();
  final _modelController = TextEditingController();

  String _selectedProvider = 'github';
  bool _isLoading = true;
  bool _isSaving = false;
  bool _isTesting = false;
  bool _useSystemSTT = true;
  bool _obscureApiKey = true;
  String? _testResult;
  bool? _testSuccess;

  @override
  void initState() {
    super.initState();
    _loadSettings();
  }

  @override
  void dispose() {
    _apiKeyController.dispose();
    _endpointController.dispose();
    _modelController.dispose();
    super.dispose();
  }

  Future<void> _loadSettings() async {
    try {
      final settings = await _dbHelper.getSettings();
      final activeProvider = settings['provider'] ?? 'github';
      final config = await _dbHelper.getProviderConfig(activeProvider);

      if (!mounted) return;
      setState(() {
        _selectedProvider = activeProvider;
        _apiKeyController.text =
            config?['api_key'] ?? settings['api_key'] ?? '';
        _endpointController.text =
            config?['api_endpoint'] ?? settings['api_endpoint'] ?? '';
        _modelController.text =
            config?['model_name'] ?? settings['model_name'] ?? '';
        _useSystemSTT = (settings['use_system_stt'] ?? '1') == '1';
        _isLoading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _isLoading = false);
      ErrorHandler.showErrorSnackBar(
        context,
        message: ErrorHandler.getUserMessage(e),
        onRetry: _loadSettings,
      );
    }
  }

  Map<String, dynamic> get _currentProvider =>
      aiProviderByKey(_selectedProvider);

  String _effectiveEndpoint(Map<String, dynamic> provider) {
    final endpoint = _endpointController.text.trim();
    return endpoint.isNotEmpty
        ? endpoint
        : provider['defaultEndpoint'] as String;
  }

  String _effectiveModel(Map<String, dynamic> provider) {
    final model = _modelController.text.trim();
    return model.isNotEmpty ? model : provider['defaultModel'] as String;
  }

  String? _validateConfig({bool requireKey = true}) {
    final provider = _currentProvider;
    final endpoint = _effectiveEndpoint(provider);
    final model = _effectiveModel(provider);
    final needsKey = provider['needsKey'] as bool;
    final key = _apiKeyController.text.trim();

    final endpointError = InputValidator.validateEndpoint(endpoint);
    if (endpointError != null) return endpointError;

    final modelError = InputValidator.validateModelName(model);
    if (modelError != null) return modelError;

    if (needsKey) {
      if (key.isEmpty && requireKey) {
        return 'API key is required for ${provider['name']}.';
      }
      if (key.isNotEmpty) {
        final keyError = InputValidator.validateApiKey(key, _selectedProvider);
        if (keyError != null) return keyError;
      }
    }

    return null;
  }

  Future<void> _saveSettings() async {
    final validationError = _validateConfig(requireKey: false);
    if (validationError != null) {
      _showInlineResult(validationError, false);
      return;
    }

    setState(() => _isSaving = true);
    try {
      final provider = _currentProvider;
      await _dbHelper.saveSettings(
        provider: _selectedProvider,
        apiKey: _apiKeyController.text.trim(),
        apiEndpoint: _effectiveEndpoint(provider),
        modelName: _effectiveModel(provider),
        useSystemSTT: _useSystemSTT,
      );

      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Settings saved. API keys are kept in secure storage.'),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ErrorHandler.showErrorSnackBar(
        context,
        message: ErrorHandler.getUserMessage(e),
      );
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  Future<void> _testConnection() async {
    final validationError = _validateConfig(requireKey: true);
    if (validationError != null) {
      _showInlineResult(validationError, false);
      return;
    }

    setState(() {
      _isTesting = true;
      _testResult = null;
      _testSuccess = null;
    });

    try {
      final provider = _selectedProvider;
      final apiKey = _apiKeyController.text.trim();
      final endpoint = _effectiveEndpoint(
        _currentProvider,
      ).replaceFirst(RegExp(r'/+$'), '');
      final model = _effectiveModel(_currentProvider);

      if (provider == 'local') {
        final ollamaBase = endpoint.replaceFirst(RegExp(r'/v1$'), '');
        final response = await http
            .get(Uri.parse('$ollamaBase/api/tags'))
            .timeout(const Duration(seconds: 5));
        if (response.statusCode != 200) {
          throw Exception('Status ${response.statusCode}');
        }
        final data = json.decode(response.body);
        final models =
            (data['models'] as List?)?.map((m) => m['name']).toList() ?? [];
        _showInlineResult(
          models.isEmpty
              ? 'Connected. No local models were listed.'
              : 'Connected. Available models: ${models.take(5).join(', ')}',
          true,
        );
      } else if (provider == 'github' ||
          provider == 'openai' ||
          provider == 'huggingface' ||
          provider == 'groq' ||
          provider == 'openrouter' ||
          provider == 'grok' ||
          provider == 'deepseek') {
        final headers = <String, String>{
          'Content-Type': 'application/json',
          'Authorization': 'Bearer $apiKey',
          if (provider == 'openrouter') ...{
            'HTTP-Referer': 'https://github.com/Shubham-Bhayaje/MEMORY-BOX',
            'X-Title': 'Memory Box',
          },
        };
        final response = await http
            .post(
              Uri.parse('$endpoint/chat/completions'),
              headers: headers,
              body: json.encode({
                'messages': [
                  {
                    'role': 'user',
                    'content': 'Reply with exactly CONNECTION_OK',
                  },
                ],
                'model': model,
                'max_tokens': 20,
              }),
            )
            .timeout(const Duration(seconds: 20));

        if (response.statusCode != 200) {
          throw Exception(
            '${response.statusCode}: ${_shortBody(response.body)}',
          );
        }
        _showInlineResult('Connected to $model.', true);
      } else if (provider == 'gemini') {
        final response = await http
            .post(
              Uri.parse(
                '$endpoint/v1beta/models/$model:generateContent?key=$apiKey',
              ),
              headers: {'Content-Type': 'application/json'},
              body: json.encode({
                'contents': [
                  {
                    'parts': [
                      {'text': 'Reply with OK'},
                    ],
                  },
                ],
                'generationConfig': {'maxOutputTokens': 20},
              }),
            )
            .timeout(const Duration(seconds: 20));

        if (response.statusCode != 200) {
          throw Exception(
            '${response.statusCode}: ${_shortBody(response.body)}',
          );
        }
        _showInlineResult('Connected to Gemini with $model.', true);
      } else if (provider == 'claude') {
        final response = await http
            .post(
              Uri.parse('$endpoint/messages'),
              headers: {
                'Content-Type': 'application/json',
                'x-api-key': apiKey,
                'anthropic-version': '2023-06-01',
              },
              body: json.encode({
                'model': model,
                'max_tokens': 10,
                'messages': [
                  {'role': 'user', 'content': 'Reply OK'},
                ],
              }),
            )
            .timeout(const Duration(seconds: 10));

        if (response.statusCode != 200) {
          throw Exception(
            '${response.statusCode}: ${_shortBody(response.body)}',
          );
        }
        _showInlineResult('Connected to Claude with $model.', true);
      }
    } catch (e) {
      if (!mounted) return;
      _showInlineResult(ErrorHandler.getUserMessage(e), false);
    } finally {
      if (mounted) setState(() => _isTesting = false);
    }
  }

  String _shortBody(String body) {
    if (body.length <= 160) return body;
    return '${body.substring(0, 160)}...';
  }

  void _showInlineResult(String message, bool success) {
    if (!mounted) return;
    setState(() {
      _testResult = message;
      _testSuccess = success;
    });
  }

  Future<void> _selectProvider(String key) async {
    final config = await _dbHelper.getProviderConfig(key);
    final provider = aiProviderByKey(key);
    if (!mounted) return;
    setState(() {
      _selectedProvider = key;
      _apiKeyController.text = config?['api_key'] ?? '';
      _endpointController.text =
          config?['api_endpoint'] ?? provider['defaultEndpoint'] as String;
      _modelController.text =
          config?['model_name'] ?? provider['defaultModel'] as String;
      _testResult = null;
      _testSuccess = null;
    });
  }

  void _showAiProviderHelpDialog({String? initialProvider}) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => AiProviderHelpSheet(
        initialProvider: initialProvider ?? _selectedProvider,
        onSelectProvider: (providerKey) {
          Navigator.of(ctx).pop();
          _selectProvider(providerKey);
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content:
                  Text('Switched AI Provider to ${providerKey.toUpperCase()}'),
              backgroundColor: AppTheme.primary,
              behavior: SnackBarBehavior.floating,
              duration: const Duration(seconds: 2),
            ),
          );
        },
        onOpenPortal: (providerKey) {
          openAiProviderKeyUrl(context, providerKey);
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return SettingsSubpageScaffold(
      title: 'AI Model',
      actions: [
        TextButton.icon(
          onPressed: () =>
              _showAiProviderHelpDialog(initialProvider: _selectedProvider),
          icon: const Icon(Icons.help_outline_rounded, size: 18),
          label: const Text('Guide'),
          style: TextButton.styleFrom(foregroundColor: AppTheme.secondary),
        ),
        const SizedBox(width: 4),
      ],
      child: _isLoading
          ? const Center(child: CircularProgressIndicator())
          : _buildContent(),
    );
  }

  Widget _buildContent() {
    final currentProvider = _currentProvider;
    final needsKey = currentProvider['needsKey'] as bool;
    final hasKey = _apiKeyController.text.trim().isNotEmpty;
    final isReady = !needsKey || hasKey;
    final statusColor = _testSuccess == false
        ? AppTheme.error
        : (isReady ? AppTheme.success : AppTheme.warning);
    final statusLabel = _testSuccess == true
        ? 'Verified'
        : (_testSuccess == false
            ? 'Connection failed'
            : (!needsKey
                ? 'Local endpoint'
                : (hasKey ? 'Key configured' : 'API key missing')));

    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 32),
      children: [
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
          decoration: AppTheme.glassDecoration().copyWith(
            color: statusColor.withValues(alpha: 0.08),
          ),
          child: Row(
            children: [
              Icon(
                _testSuccess == false
                    ? Icons.error_outline_rounded
                    : (isReady
                        ? Icons.check_circle_rounded
                        : Icons.warning_amber_rounded),
                color: statusColor,
                size: 20,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      currentProvider['name'] as String,
                      style: AppTheme.bodyMd.copyWith(
                        fontWeight: FontWeight.w700,
                        fontSize: 14,
                      ),
                    ),
                    Text(
                      '$statusLabel · ${_effectiveModel(currentProvider)}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppTheme.bodyMd.copyWith(
                        fontSize: 12,
                        color: AppTheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        Container(
          padding: const EdgeInsets.all(20),
          decoration: AppTheme.glassDecoration(),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  settingsLabel('AI provider'),
                  InkWell(
                    onTap: () => _showAiProviderHelpDialog(
                      initialProvider: _selectedProvider,
                    ),
                    borderRadius: BorderRadius.circular(6),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 6, vertical: 2),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(Icons.help_outline_rounded,
                              size: 14, color: AppTheme.secondary),
                          const SizedBox(width: 4),
                          Text(
                            'Provider Guide',
                            style: AppTheme.labelCaps.copyWith(
                              color: AppTheme.secondary,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              DropdownButtonFormField<String>(
                value: _selectedProvider,
                decoration: settingsGlassInputDecoration(),
                dropdownColor: AppTheme.surfaceContainerLowest,
                items: kAiProviders.map((p) {
                  return DropdownMenuItem<String>(
                    value: p['key'] as String,
                    child: Text(p['name'] as String, style: AppTheme.bodyMd),
                  );
                }).toList(),
                onChanged: (value) {
                  if (value != null) _selectProvider(value);
                },
              ),
              const SizedBox(height: 8),
              InkWell(
                onTap: () => Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (_) => const SecurityPrivacySettingsPage(),
                  ),
                ),
                borderRadius: BorderRadius.circular(8),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: Row(
                    children: [
                      Icon(
                        _selectedProvider == 'local'
                            ? Icons.lock_outline_rounded
                            : Icons.cloud_upload_outlined,
                        size: 15,
                        color: _selectedProvider == 'local'
                            ? AppTheme.success
                            : AppTheme.primary,
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          _selectedProvider == 'local'
                              ? 'Local Wi-Fi mode · Tap for privacy details'
                              : 'Sends data to ${currentProvider['name']} · Privacy details',
                          style: AppTheme.bodyMd.copyWith(
                            fontSize: 12,
                            color: AppTheme.onSurfaceVariant,
                          ),
                        ),
                      ),
                      const Icon(
                        Icons.chevron_right_rounded,
                        size: 16,
                        color: AppTheme.outline,
                      ),
                    ],
                  ),
                ),
              ),
              if (_selectedProvider == 'local') ...[
                const SizedBox(height: 10),
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: const Color(0xFF10B981).withValues(alpha: 0.08),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(
                      color: const Color(0xFF10B981).withValues(alpha: 0.2),
                    ),
                  ),
                  child: Row(
                    children: [
                      const Icon(Icons.wifi_rounded,
                          size: 20, color: Color(0xFF10B981)),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'No API key needed!',
                              style: AppTheme.bodyMd.copyWith(
                                fontWeight: FontWeight.bold,
                                color: const Color(0xFF047857),
                                fontSize: 13,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              'Set your PC\'s Wi-Fi IP in Advanced Endpoint to reach Ollama.',
                              style: AppTheme.bodyMd.copyWith(
                                color: AppTheme.onSurfaceVariant,
                                fontSize: 12,
                              ),
                            ),
                          ],
                        ),
                      ),
                      TextButton(
                        onPressed: () => _showAiProviderHelpDialog(
                          initialProvider: 'local',
                        ),
                        style: TextButton.styleFrom(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 8, vertical: 4),
                          minimumSize: Size.zero,
                          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        ),
                        child: const Text(
                          'Wi-Fi Guide',
                          style: TextStyle(
                              fontWeight: FontWeight.bold, fontSize: 12),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
              const SizedBox(height: 20),
              if (needsKey) ...[
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    settingsLabel('API key'),
                    const SizedBox(width: 8),
                    Flexible(
                      child: Wrap(
                        alignment: WrapAlignment.end,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        spacing: 12,
                        children: [
                          InkWell(
                            onTap: () => _showAiProviderHelpDialog(
                              initialProvider: _selectedProvider,
                            ),
                            child: Text(
                              'Where to get key?',
                              style: AppTheme.labelCaps
                                  .copyWith(color: AppTheme.outline),
                            ),
                          ),
                          InkWell(
                            onTap: () =>
                                openAiProviderKeyUrl(context, _selectedProvider),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(
                                  'Get Key',
                                  style: AppTheme.labelCaps
                                      .copyWith(color: AppTheme.primary),
                                ),
                                const SizedBox(width: 2),
                                const Icon(Icons.open_in_new_rounded,
                                    size: 11, color: AppTheme.primary),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                TextFormField(
                  controller: _apiKeyController,
                  obscureText: _obscureApiKey,
                  onChanged: (_) => setState(() {}),
                  decoration: settingsGlassInputDecoration().copyWith(
                    hintText: aiProviderKeyHint(_selectedProvider),
                    suffixIcon: IconButton(
                      icon: Icon(
                        _obscureApiKey
                            ? Icons.visibility_off
                            : Icons.visibility,
                        color: AppTheme.outline,
                      ),
                      onPressed: () =>
                          setState(() => _obscureApiKey = !_obscureApiKey),
                    ),
                  ),
                  style: AppTheme.bodyMd,
                ),
                const SizedBox(height: 6),
                Text(
                  'Keys are encrypted and stored locally in your vault.',
                  style: AppTheme.bodyMd.copyWith(
                    fontSize: 12,
                    color: AppTheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 20),
              ],
              settingsLabel('Recommended models'),
              if ((currentProvider['recommendedModels'] as List<String>?)
                      ?.isNotEmpty ==
                  true) ...[
                const SizedBox(height: 8),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children:
                      (currentProvider['recommendedModels'] as List<String>)
                          .map((m) {
                    final isSelected = _modelController.text.trim() == m;
                    final cap = modelCapabilityLabel(m);
                    final isMultimodal = cap.contains('Image');
                    return ActionChip(
                      label: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Flexible(
                            child: Text(
                              m,
                              overflow: TextOverflow.ellipsis,
                              style: GoogleFonts.firaCode(
                                fontSize: 10.5,
                                fontWeight: isSelected
                                    ? FontWeight.w700
                                    : FontWeight.w500,
                                color: isSelected
                                    ? AppTheme.primary
                                    : AppTheme.onSurfaceVariant,
                              ),
                            ),
                          ),
                          const SizedBox(width: 6),
                          Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 5, vertical: 1),
                            decoration: BoxDecoration(
                              color: (isMultimodal
                                      ? AppTheme.secondary
                                      : AppTheme.outline)
                                  .withValues(alpha: 0.14),
                              borderRadius: BorderRadius.circular(4),
                            ),
                            child: Text(
                              cap,
                              style: GoogleFonts.inter(
                                fontSize: 9,
                                fontWeight: FontWeight.w700,
                                color: isMultimodal
                                    ? AppTheme.secondary
                                    : AppTheme.onSurfaceVariant,
                              ),
                            ),
                          ),
                        ],
                      ),
                      backgroundColor: isSelected
                          ? AppTheme.primary.withValues(alpha: 0.12)
                          : Colors.white.withValues(alpha: 0.6),
                      side: BorderSide(
                        color: isSelected
                            ? AppTheme.primary
                            : AppTheme.outlineVariant,
                      ),
                      padding: const EdgeInsets.symmetric(horizontal: 4),
                      visualDensity: VisualDensity.compact,
                      onPressed: () {
                        setState(() {
                          _modelController.text = m;
                        });
                      },
                    );
                  }).toList(),
                ),
              ],
              if (currentProvider['supportsVision'] == false) ...[
                const SizedBox(height: 8),
                Text(
                  'Text-only provider — photo/screenshot analysis will fall back to another configured vision provider.',
                  style: AppTheme.bodyMd.copyWith(
                    fontSize: 11.5,
                    color: AppTheme.onSurfaceVariant,
                  ),
                ),
              ],
              const SizedBox(height: 12),
              Theme(
                data: Theme.of(context)
                    .copyWith(dividerColor: Colors.transparent),
                child: ExpansionTile(
                  tilePadding: EdgeInsets.zero,
                  childrenPadding: const EdgeInsets.only(top: 8, bottom: 8),
                  title: settingsLabel('Advanced endpoint & custom model'),
                  children: [
                    Align(
                      alignment: Alignment.centerLeft,
                      child: settingsLabel('Endpoint'),
                    ),
                    const SizedBox(height: 8),
                    TextFormField(
                      controller: _endpointController,
                      keyboardType: TextInputType.url,
                      decoration: settingsGlassInputDecoration().copyWith(
                        hintText: 'API endpoint URL',
                      ),
                      style: AppTheme.bodyMd,
                    ),
                    const SizedBox(height: 16),
                    Align(
                      alignment: Alignment.centerLeft,
                      child: settingsLabel('Model'),
                    ),
                    const SizedBox(height: 8),
                    TextFormField(
                      controller: _modelController,
                      onChanged: (_) => setState(() {}),
                      decoration: settingsGlassInputDecoration().copyWith(
                        hintText: 'Model name',
                      ),
                      style: AppTheme.bodyMd,
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      onPressed: _isTesting ? null : _testConnection,
                      style: OutlinedButton.styleFrom(
                        padding: const EdgeInsets.symmetric(vertical: 16),
                        side: const BorderSide(color: AppTheme.outlineVariant),
                        shape: RoundedRectangleBorder(
                          borderRadius:
                              BorderRadius.circular(AppTheme.radiusFull),
                        ),
                      ),
                      child: _isTesting
                          ? const SizedBox(
                              width: 20,
                              height: 20,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : Text('Test', style: AppTheme.bodyMd),
                    ),
                  ),
                  const SizedBox(width: 16),
                  Expanded(
                    child: ElevatedButton(
                      onPressed: _isSaving ? null : _saveSettings,
                      style: ElevatedButton.styleFrom(
                        backgroundColor: AppTheme.primary,
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(vertical: 16),
                        shape: RoundedRectangleBorder(
                          borderRadius:
                              BorderRadius.circular(AppTheme.radiusFull),
                        ),
                      ),
                      child: _isSaving
                          ? const SizedBox(
                              width: 20,
                              height: 20,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: Colors.white,
                              ),
                            )
                          : Text(
                              'Save',
                              style: AppTheme.bodyMd
                                  .copyWith(color: Colors.white),
                            ),
                    ),
                  ),
                ],
              ),
              if (_testResult != null) ...[
                const SizedBox(height: 16),
                _buildResult(),
              ],
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildResult() {
    final success = _testSuccess == true;
    final color = success ? AppTheme.success : AppTheme.error;
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(AppTheme.radiusSm),
        border: Border.all(color: color.withValues(alpha: 0.24)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(
            success ? Icons.check_circle_rounded : Icons.error_outline_rounded,
            size: 19,
            color: color,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              _testResult!,
              style: AppTheme.bodyMd.copyWith(
                fontSize: 13,
                color: color,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
