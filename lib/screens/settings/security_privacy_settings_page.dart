import 'package:flutter/material.dart';
import 'package:local_auth/local_auth.dart';
import '../../database/db_helper.dart';
import '../../theme/app_theme.dart';
import 'settings_providers.dart';
import 'settings_shared.dart';

class SecurityPrivacySettingsPage extends StatefulWidget {
  const SecurityPrivacySettingsPage({super.key});

  @override
  State<SecurityPrivacySettingsPage> createState() =>
      _SecurityPrivacySettingsPageState();
}

class _SecurityPrivacySettingsPageState
    extends State<SecurityPrivacySettingsPage> {
  final _dbHelper = DBHelper();
  final _localAuth = LocalAuthentication();

  bool _isLoading = true;
  bool _biometricLockEnabled = false;
  String _selectedProvider = 'github';

  @override
  void initState() {
    super.initState();
    _loadSettings();
  }

  Future<void> _loadSettings() async {
    final settings = await _dbHelper.getSettings();
    if (!mounted) return;
    setState(() {
      _biometricLockEnabled =
          (settings['biometric_lock_enabled'] ?? '0') == '1';
      _selectedProvider = settings['provider'] ?? 'github';
      _isLoading = false;
    });
  }

  Future<void> _setBiometricLockEnabled(bool enabled) async {
    try {
      if (enabled) {
        final canAuth = await _localAuth.canCheckBiometrics ||
            await _localAuth.isDeviceSupported();
        if (!canAuth) {
          if (!mounted) return;
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text(
                'Biometric authentication is not available on this device.',
              ),
            ),
          );
          return;
        }

        final authenticated = await _localAuth.authenticate(
          localizedReason: 'Authenticate to enable biometric app lock',
          options: const AuthenticationOptions(
            stickyAuth: true,
            biometricOnly: false,
          ),
        );

        if (!authenticated) {
          if (!mounted) return;
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Authentication cancelled or failed.')),
          );
          return;
        }
      }

      await _dbHelper.setBiometricLockEnabled(enabled);
      if (!mounted) return;
      setState(() => _biometricLockEnabled = enabled);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            enabled
                ? 'Biometric lock enabled. Vault will lock when minimized.'
                : 'Biometric lock disabled.',
          ),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Error setting biometric lock: $e')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return SettingsSubpageScaffold(
      title: 'Security & Privacy',
      child: _isLoading
          ? const Center(child: CircularProgressIndicator())
          : _buildContent(),
    );
  }

  Widget _buildContent() {
    final provider = aiProviderByKey(_selectedProvider);
    final providerName = provider['name'] as String;
    final isLocal = _selectedProvider == 'local';

    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 32),
      children: [
        Container(
          decoration: AppTheme.glassDecoration(),
          padding: const EdgeInsets.all(20),
          child: Row(
            children: [
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  color: AppTheme.primaryContainer.withValues(alpha: 0.15),
                  shape: BoxShape.circle,
                ),
                child: const Icon(
                  Icons.fingerprint_rounded,
                  color: AppTheme.primary,
                  size: 24,
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Biometric App Lock',
                      style: AppTheme.bodyMd
                          .copyWith(fontWeight: FontWeight.bold),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'Require fingerprint or face ID to open your vault.',
                      style: AppTheme.bodyMd.copyWith(
                        color: AppTheme.onSurfaceVariant,
                        fontSize: 12,
                      ),
                    ),
                  ],
                ),
              ),
              Switch(
                value: _biometricLockEnabled,
                onChanged: _setBiometricLockEnabled,
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        Container(
          decoration: AppTheme.glassDecoration(),
          padding: const EdgeInsets.all(20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(
                    isLocal
                        ? Icons.lock_outline_rounded
                        : Icons.cloud_upload_outlined,
                    size: 20,
                    color: isLocal ? AppTheme.success : AppTheme.primary,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'What Leaves Your Device',
                      style: AppTheme.headlineMd.copyWith(fontSize: 18),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Text(
                isLocal
                    ? 'Active provider: $providerName (your local Wi-Fi endpoint).'
                    : 'Active provider: $providerName.',
                style: AppTheme.bodyMd.copyWith(
                  fontSize: 12.5,
                  color: AppTheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 14),
              _buildPrivacyRow(
                icon: Icons.chat_bubble_outline_rounded,
                title: 'Recall Chat',
                detail:
                    'Sends your question plus all saved memories\' text (titles, notes, descriptions, dates, photo counts, OCR, URLs, tags) to $providerName. No raw image or audio files.',
              ),
              const Divider(height: 20),
              _buildPrivacyRow(
                icon: Icons.image_outlined,
                title: 'Photos & Screenshots',
                detail:
                    'Only sent when you tap Analyze. Sends a compressed image and prompt to $providerName. If it does not support vision or fails, it falls back to the first saved key in Gemini → Grok → OpenAI → GitHub → Claude → OpenRouter.',
              ),
              const Divider(height: 20),
              _buildPrivacyRow(
                icon: Icons.mic_none_rounded,
                title: 'Voice Transcription',
                detail:
                    'Sends raw audio bytes when transcribing. Falls back across Hugging Face → Gemini → OpenAI → Local if needed.',
              ),
              const Divider(height: 20),
              _buildPrivacyRow(
                icon: Icons.edit_note_rounded,
                title: 'Note Suggestions',
                detail:
                    'Sends only that note\'s title and content to $providerName when you tap Suggest title & tags.',
              ),
              const Divider(height: 20),
              _buildPrivacyRow(
                icon: Icons.location_on_outlined,
                title: 'Location & Weather',
                detail:
                    'Off by default. Only runs if enabled in Capture settings or when you tap Add location; coordinates are sent to Open-Meteo to fetch current weather.',
              ),
              const Divider(height: 20),
              _buildPrivacyRow(
                icon: Icons.vpn_key_outlined,
                title: 'API Keys & Storage',
                detail:
                    'Keys are encrypted locally on your device. Memories stay on your phone unless you export a backup or ask AI to analyze them.',
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildPrivacyRow({
    required IconData icon,
    required String title,
    required String detail,
  }) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, size: 18, color: AppTheme.primary),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: AppTheme.bodyMd.copyWith(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                detail,
                style: AppTheme.bodyMd.copyWith(
                  fontSize: 12,
                  height: 1.4,
                  color: AppTheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
