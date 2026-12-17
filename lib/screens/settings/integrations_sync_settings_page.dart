import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import '../../services/cloud_sync_service.dart';
import '../../services/telegram_bot_service.dart';
import '../../theme/app_theme.dart';
import 'settings_shared.dart';

class IntegrationsSyncSettingsPage extends StatefulWidget {
  final VoidCallback? onDataChanged;

  const IntegrationsSyncSettingsPage({super.key, this.onDataChanged});

  @override
  State<IntegrationsSyncSettingsPage> createState() =>
      _IntegrationsSyncSettingsPageState();
}

class _IntegrationsSyncSettingsPageState
    extends State<IntegrationsSyncSettingsPage> {
  final _telegramTokenController = TextEditingController();
  final _supabaseUrlController = TextEditingController();
  final _supabaseKeyController = TextEditingController();

  bool _isLoading = true;
  bool _obscureTelegram = true;
  bool _obscureSupabase = true;
  bool _isBusyTelegram = false;
  bool _isBusySync = false;
  String? _telegramStatus;
  String? _syncStatus;
  String? _lastSyncedAt;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _telegramTokenController.dispose();
    _supabaseUrlController.dispose();
    _supabaseKeyController.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final token = await TelegramBotService.instance.getToken();
    final syncCfg = await CloudSyncService.instance.getConfig();
    if (!mounted) return;
    setState(() {
      _telegramTokenController.text = token;
      _supabaseUrlController.text = syncCfg.url;
      _supabaseKeyController.text = syncCfg.anonKey;
      _lastSyncedAt = syncCfg.lastSyncedAt;
      _isLoading = false;
    });
  }

  Future<void> _saveAndVerifyTelegram() async {
    setState(() {
      _isBusyTelegram = true;
      _telegramStatus = null;
    });
    try {
      final token = _telegramTokenController.text.trim();
      await TelegramBotService.instance.saveToken(token);
      if (token.isEmpty) {
        setState(() => _telegramStatus = 'Telegram token cleared.');
        return;
      }
      final botName = await TelegramBotService.instance.verifyBot(token);
      if (!mounted) return;
      setState(() => _telegramStatus = 'Connected to $botName.');
    } catch (e) {
      if (!mounted) return;
      setState(() => _telegramStatus = 'Error: $e');
    } finally {
      if (mounted) setState(() => _isBusyTelegram = false);
    }
  }

  Future<void> _syncTelegram() async {
    setState(() {
      _isBusyTelegram = true;
      _telegramStatus = null;
    });
    try {
      await TelegramBotService.instance.saveToken(_telegramTokenController.text);
      final result = await TelegramBotService.instance.syncInbox();
      if (result.imported > 0) widget.onDataChanged?.call();
      if (!mounted) return;
      setState(() => _telegramStatus = result.message);
    } catch (e) {
      if (!mounted) return;
      setState(() => _telegramStatus = 'Error: $e');
    } finally {
      if (mounted) setState(() => _isBusyTelegram = false);
    }
  }

  Future<void> _saveCloudSync() async {
    await CloudSyncService.instance.saveConfig(
      url: _supabaseUrlController.text,
      anonKey: _supabaseKeyController.text,
    );
    if (!mounted) return;
    setState(() => _syncStatus = 'Cloud Sync settings saved locally.');
  }

  Future<void> _runCloudSync() async {
    setState(() {
      _isBusySync = true;
      _syncStatus = null;
    });
    try {
      await CloudSyncService.instance.saveConfig(
        url: _supabaseUrlController.text,
        anonKey: _supabaseKeyController.text,
      );
      final result = await CloudSyncService.instance.syncNow();
      final cfg = await CloudSyncService.instance.getConfig();
      if (result.pulled > 0) widget.onDataChanged?.call();
      if (!mounted) return;
      setState(() {
        _syncStatus = result.message;
        _lastSyncedAt = cfg.lastSyncedAt;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _syncStatus = 'Error: $e');
    } finally {
      if (mounted) setState(() => _isBusySync = false);
    }
  }

  void _copySqlSchema() {
    Clipboard.setData(
      const ClipboardData(text: CloudSyncService.supabaseSchemaSql),
    );
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Supabase SQL schema copied to clipboard.')),
    );
  }

  @override
  Widget build(BuildContext context) {
    return SettingsSubpageScaffold(
      title: 'Integrations & Sync',
      child: _isLoading
          ? const Center(child: CircularProgressIndicator())
          : _buildContent(),
    );
  }

  Widget _buildContent() {
    final lastSyncFormatted = _lastSyncedAt != null &&
            DateTime.tryParse(_lastSyncedAt!) != null
        ? DateFormat('MMM d, h:mm a')
            .format(DateTime.parse(_lastSyncedAt!))
        : 'Never';

    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 32),
      children: [
        // Telegram Bot Capture
        Container(
          decoration: AppTheme.glassDecoration(),
          padding: const EdgeInsets.all(20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Icon(Icons.send_rounded,
                      color: AppTheme.primary, size: 22),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Telegram Bot Capture',
                      style: AppTheme.headlineMd.copyWith(fontSize: 18),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Text(
                'Create a bot with @BotFather, message or forward notes/photos to it, then tap Sync Inbox. Works directly from your phone with no server. (WhatsApp Business requires an external Meta webhook server.)',
                style: AppTheme.bodyMd.copyWith(
                  fontSize: 12,
                  color: AppTheme.onSurfaceVariant,
                  height: 1.35,
                ),
              ),
              const SizedBox(height: 14),
              settingsLabel('Bot token'),
              const SizedBox(height: 6),
              TextFormField(
                controller: _telegramTokenController,
                obscureText: _obscureTelegram,
                decoration: settingsGlassInputDecoration().copyWith(
                  hintText: '123456:ABC-DEF...',
                  suffixIcon: IconButton(
                    icon: Icon(
                      _obscureTelegram
                          ? Icons.visibility_off
                          : Icons.visibility,
                      color: AppTheme.outline,
                    ),
                    onPressed: () =>
                        setState(() => _obscureTelegram = !_obscureTelegram),
                  ),
                ),
                style: AppTheme.bodyMd,
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      onPressed: _isBusyTelegram ? null : _saveAndVerifyTelegram,
                      child: const Text('Verify'),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: ElevatedButton.icon(
                      onPressed: _isBusyTelegram ? null : _syncTelegram,
                      icon: const Icon(Icons.sync_rounded, size: 18),
                      label: const Text('Sync Inbox'),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: AppTheme.primary,
                        foregroundColor: Colors.white,
                      ),
                    ),
                  ),
                ],
              ),
              if (_telegramStatus != null) ...[
                const SizedBox(height: 10),
                Text(
                  _telegramStatus!,
                  style: AppTheme.bodyMd.copyWith(
                    fontSize: 12.5,
                    color: _telegramStatus!.startsWith('Error:')
                        ? AppTheme.error
                        : AppTheme.success,
                  ),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 16),

        // Cloud Sync (Bring Your Own Supabase)
        Container(
          decoration: AppTheme.glassDecoration(),
          padding: const EdgeInsets.all(20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Icon(Icons.cloud_sync_outlined,
                      color: AppTheme.primary, size: 22),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Cloud Sync (Supabase)',
                      style: AppTheme.headlineMd.copyWith(fontSize: 18),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Text(
                'Bring your own free Supabase project to sync memory text & metadata across devices (no hardcoded backend). Last synced: $lastSyncFormatted.',
                style: AppTheme.bodyMd.copyWith(
                  fontSize: 12,
                  color: AppTheme.onSurfaceVariant,
                  height: 1.35,
                ),
              ),
              const SizedBox(height: 10),
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  onPressed: _copySqlSchema,
                  icon: const Icon(Icons.copy_rounded, size: 16),
                  label: const Text('Copy Table SQL Schema'),
                  style: TextButton.styleFrom(padding: EdgeInsets.zero),
                ),
              ),
              const SizedBox(height: 8),
              settingsLabel('Supabase project URL'),
              const SizedBox(height: 6),
              TextFormField(
                controller: _supabaseUrlController,
                keyboardType: TextInputType.url,
                decoration: settingsGlassInputDecoration().copyWith(
                  hintText: 'https://your-project.supabase.co',
                ),
                style: AppTheme.bodyMd,
              ),
              const SizedBox(height: 12),
              settingsLabel('Supabase anon key'),
              const SizedBox(height: 6),
              TextFormField(
                controller: _supabaseKeyController,
                obscureText: _obscureSupabase,
                decoration: settingsGlassInputDecoration().copyWith(
                  hintText: 'eyJ...',
                  suffixIcon: IconButton(
                    icon: Icon(
                      _obscureSupabase
                          ? Icons.visibility_off
                          : Icons.visibility,
                      color: AppTheme.outline,
                    ),
                    onPressed: () =>
                        setState(() => _obscureSupabase = !_obscureSupabase),
                  ),
                ),
                style: AppTheme.bodyMd,
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      onPressed: _isBusySync ? null : _saveCloudSync,
                      child: const Text('Save'),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: ElevatedButton.icon(
                      onPressed: _isBusySync ? null : _runCloudSync,
                      icon: const Icon(Icons.cloud_done_outlined, size: 18),
                      label: const Text('Sync Now'),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: AppTheme.primary,
                        foregroundColor: Colors.white,
                      ),
                    ),
                  ),
                ],
              ),
              if (_syncStatus != null) ...[
                const SizedBox(height: 10),
                Text(
                  _syncStatus!,
                  style: AppTheme.bodyMd.copyWith(
                    fontSize: 12.5,
                    color: _syncStatus!.startsWith('Error:')
                        ? AppTheme.error
                        : AppTheme.success,
                  ),
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }
}
