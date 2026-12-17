import 'package:flutter/material.dart';
import '../database/db_helper.dart';
import '../services/on_this_day_notification_service.dart';
import '../services/screenshot_detector_service.dart';
import '../theme/app_theme.dart';
import '../utils/error_handler.dart';
import 'settings/ai_model_settings_page.dart';
import 'settings/capture_settings_page.dart';
import 'settings/data_diagnostics_settings_page.dart';
import 'settings/integrations_sync_settings_page.dart';
import 'settings/notifications_settings_page.dart';
import 'settings/security_privacy_settings_page.dart';
import 'settings/settings_providers.dart';
import 'settings/settings_shared.dart';

export 'settings/ai_provider_help_sheet.dart';
export 'settings/settings_providers.dart' show modelCapabilityLabel;

class SettingsScreen extends StatefulWidget {
  final VoidCallback? onOverlayToggled;

  const SettingsScreen({super.key, this.onOverlayToggled});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen>
    with WidgetsBindingObserver, SingleTickerProviderStateMixin {
  final _dbHelper = DBHelper();
  final _screenshotDetector = ScreenshotDetectorService.instance;
  final _onThisDayNotifications = OnThisDayNotificationService.instance;

  bool _isLoading = true;
  String _selectedProvider = 'github';
  String _activeModel = '';
  bool _hasApiKey = false;
  bool _biometricLockEnabled = false;
  bool _systemOverlayEnabled = false;
  bool _universalScreenshotEnabled = true;
  bool _universalScreenshotRunning = false;
  String _mediaPermissionStatus = 'unavailable';
  OnThisDayNotificationConfig _onThisDayConfig =
      const OnThisDayNotificationConfig();
  int _memoryCount = 0;

  late AnimationController _pulseController;
  late Animation<double> _pulseAnimation;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _pulseController = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 2),
    )..repeat(reverse: true);
    _pulseAnimation = Tween<double>(begin: 0.3, end: 1.0).animate(
      CurvedAnimation(parent: _pulseController, curve: Curves.easeInOut),
    );
    _loadSettings();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _pulseController.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _loadSettings();
    }
  }

  Future<void> _loadSettings() async {
    try {
      final settings = await _dbHelper.getSettings();
      final activeProvider = settings['provider'] ?? 'github';
      final config = await _dbHelper.getProviderConfig(activeProvider);
      final provider = aiProviderByKey(activeProvider);
      final memories = await _dbHelper.getMemories();

      bool enabled = true;
      bool running = false;
      String mediaStatus = 'unavailable';
      OnThisDayNotificationConfig onThisDayConfig =
          const OnThisDayNotificationConfig();
      try {
        enabled = await _screenshotDetector.isUniversalMonitorEnabled();
        running = await _screenshotDetector.isUniversalMonitorRunning();
        mediaStatus = await _screenshotDetector.getPermissionStatus();
        onThisDayConfig = await _onThisDayNotifications.getConfig();
      } catch (e) {
        debugPrint('Screenshot/notification status unavailable: $e');
      }

      if (!mounted) return;
      final savedModel =
          (config?['model_name'] ?? settings['model_name'] ?? '').trim();
      final savedKey = (config?['api_key'] ?? settings['api_key'] ?? '').trim();

      setState(() {
        _selectedProvider = activeProvider;
        _activeModel = savedModel.isNotEmpty
            ? savedModel
            : provider['defaultModel'] as String;
        _hasApiKey = savedKey.isNotEmpty;
        _biometricLockEnabled =
            (settings['biometric_lock_enabled'] ?? '0') == '1';
        _systemOverlayEnabled =
            (settings['system_overlay_enabled'] ?? '0') == '1';
        _universalScreenshotEnabled = enabled;
        _universalScreenshotRunning = running;
        _mediaPermissionStatus = mediaStatus;
        _onThisDayConfig = onThisDayConfig;
        _memoryCount = memories.length;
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

  Future<void> _openSubpage(Widget page) async {
    await Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => page),
    );
    if (mounted) {
      await _loadSettings();
    }
  }

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.of(context).size;
    return Scaffold(
      body: Stack(
        children: [
          SettingsBackgroundOrbs(size: size),
          SafeArea(
            child: _isLoading
                ? const Center(child: CircularProgressIndicator())
                : _buildHubContent(),
          ),
        ],
      ),
    );
  }

  Widget _buildHubContent() {
    final provider = aiProviderByKey(_selectedProvider);
    final providerName = provider['name'] as String;
    final needsKey = provider['needsKey'] as bool;
    final aiReady = !needsKey || _hasApiKey;
    final aiStatusColor = aiReady ? AppTheme.success : AppTheme.warning;
    final aiStatusText = !needsKey
        ? 'Local endpoint · $_activeModel'
        : (_hasApiKey ? 'Key configured · $_activeModel' : 'API key missing');

    final screenshotNeedsPermission =
        _universalScreenshotEnabled && _mediaPermissionStatus != 'granted';
    final captureParts = <String>[
      if (screenshotNeedsPermission)
        'Needs photo access'
      else if (_universalScreenshotRunning)
        'Screenshots active'
      else if (_universalScreenshotEnabled)
        'Screenshots on'
      else
        'Screenshots off',
      _systemOverlayEnabled ? 'Floating on' : 'Floating off',
    ];

    final securitySubtitle = _biometricLockEnabled
        ? 'Biometric lock on · Privacy details'
        : 'Biometric lock off · Privacy details';

    final dataSubtitle =
        '$_memoryCount ${_memoryCount == 1 ? 'memory' : 'memories'} · Export, diagnostics & delete';

    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 24, 20, 32),
      children: [
        Text('Settings', style: AppTheme.headlineMdMobile),
        const SizedBox(height: 6),
        Text(
          'Manage your AI service, capture, privacy, and data.',
          style: AppTheme.bodyMd.copyWith(color: AppTheme.onSurfaceVariant),
        ),
        const SizedBox(height: 22),
        _buildStatusBanner(
          providerName: providerName,
          statusText: aiStatusText,
          statusColor: aiStatusColor,
          isReady: aiReady,
        ),
        const SizedBox(height: 20),
        Container(
          decoration: AppTheme.glassDecoration(),
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Column(
            children: [
              SettingsNavTile(
                icon: Icons.psychology_rounded,
                iconColor: AppTheme.primary,
                iconBgColor: AppTheme.primary.withValues(alpha: 0.12),
                title: 'AI Model',
                subtitle: aiReady
                    ? '$providerName · $_activeModel'
                    : '$providerName · API key missing',
                showAttentionDot: !aiReady,
                onTap: () => _openSubpage(const AiModelSettingsPage()),
              ),
              const Divider(height: 1, indent: 72, endIndent: 16),
              SettingsNavTile(
                icon: Icons.screenshot_rounded,
                iconColor: AppTheme.secondary,
                iconBgColor: AppTheme.secondary.withValues(alpha: 0.12),
                title: 'Capture & Screenshots',
                subtitle: captureParts.join(' · '),
                showAttentionDot: screenshotNeedsPermission,
                onTap: () => _openSubpage(
                  CaptureSettingsPage(
                    onOverlayToggled: widget.onOverlayToggled,
                  ),
                ),
              ),
              const Divider(height: 1, indent: 72, endIndent: 16),
              SettingsNavTile(
                icon: Icons.history_rounded,
                iconColor: AppTheme.primary,
                iconBgColor: AppTheme.primary.withValues(alpha: 0.12),
                title: 'Notifications',
                subtitle: _onThisDayConfig.enabled
                    ? 'On This Day · Daily at ${_onThisDayConfig.formattedTime()}'
                    : 'On This Day · Off',
                onTap: () => _openSubpage(const NotificationsSettingsPage()),
              ),
              const Divider(height: 1, indent: 72, endIndent: 16),
              SettingsNavTile(
                icon: Icons.shield_rounded,
                iconColor: AppTheme.success,
                iconBgColor: AppTheme.success.withValues(alpha: 0.12),
                title: 'Security & Privacy',
                subtitle: securitySubtitle,
                onTap: () => _openSubpage(const SecurityPrivacySettingsPage()),
              ),
              const Divider(height: 1, indent: 72, endIndent: 16),
              SettingsNavTile(
                icon: Icons.cloud_sync_outlined,
                iconColor: AppTheme.secondary,
                iconBgColor: AppTheme.secondary.withValues(alpha: 0.12),
                title: 'Integrations & Sync',
                subtitle: 'Telegram bot · Supabase cloud sync',
                onTap: () => _openSubpage(
                  IntegrationsSyncSettingsPage(
                    onDataChanged: widget.onOverlayToggled,
                  ),
                ),
              ),
              const Divider(height: 1, indent: 72, endIndent: 16),
              SettingsNavTile(
                icon: Icons.storage_rounded,
                iconColor: AppTheme.tertiary,
                iconBgColor: AppTheme.tertiary.withValues(alpha: 0.12),
                title: 'Your Data',
                subtitle: dataSubtitle,
                onTap: () => _openSubpage(
                  DataDiagnosticsSettingsPage(
                    onDataChanged: widget.onOverlayToggled,
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildStatusBanner({
    required String providerName,
    required String statusText,
    required Color statusColor,
    required bool isReady,
  }) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: () => _openSubpage(const AiModelSettingsPage()),
        borderRadius: BorderRadius.circular(AppTheme.radiusLg),
        child: Container(
          padding: const EdgeInsets.all(18),
          decoration: AppTheme.glassDecoration().copyWith(
            color: statusColor.withValues(alpha: 0.06),
          ),
          child: Row(
            children: [
              Stack(
                clipBehavior: Clip.none,
                children: [
                  Container(
                    width: 46,
                    height: 46,
                    decoration: const BoxDecoration(
                      color: AppTheme.primaryContainer,
                      shape: BoxShape.circle,
                    ),
                    child: const Icon(
                      Icons.memory_rounded,
                      color: Colors.white,
                      size: 23,
                    ),
                  ),
                  Positioned(
                    bottom: 2,
                    right: 2,
                    child: FadeTransition(
                      opacity: _pulseAnimation,
                      child: Container(
                        width: 10,
                        height: 10,
                        decoration: BoxDecoration(
                          color: statusColor,
                          shape: BoxShape.circle,
                          boxShadow: [
                            BoxShadow(
                              color: statusColor.withValues(alpha: 0.5),
                              blurRadius: 4,
                              spreadRadius: 2,
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      providerName,
                      style: AppTheme.bodyMd.copyWith(
                        fontWeight: FontWeight.w700,
                        fontSize: 15,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Row(
                      children: [
                        Icon(
                          isReady
                              ? Icons.check_circle_rounded
                              : Icons.warning_amber_rounded,
                          color: statusColor,
                          size: 14,
                        ),
                        const SizedBox(width: 4),
                        Flexible(
                          child: Text(
                            statusText,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: AppTheme.bodyMd.copyWith(
                              color: AppTheme.onSurfaceVariant,
                              fontSize: 12,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Text(
                isReady ? 'Manage' : 'Set up',
                style: AppTheme.labelCaps.copyWith(
                  color: isReady ? AppTheme.primary : AppTheme.warning,
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
