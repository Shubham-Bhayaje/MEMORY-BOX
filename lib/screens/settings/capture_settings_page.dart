import 'package:flutter/material.dart';
import 'package:flutter_overlay_window/flutter_overlay_window.dart';
import '../../database/db_helper.dart';
import '../../services/location_context_service.dart';
import '../../services/screenshot_detector_service.dart';
import '../../theme/app_theme.dart';
import '../../utils/error_handler.dart';
import 'settings_shared.dart';

class CaptureSettingsPage extends StatefulWidget {
  final VoidCallback? onOverlayToggled;

  /// Notifies an open CaptureSettingsPage when the overlay closes itself
  /// (e.g. via "Hide bubble" inside the floating menu).
  static final ValueNotifier<int> overlaySyncVersion = ValueNotifier<int>(0);

  static void notifyOverlayChanged() {
    overlaySyncVersion.value++;
  }

  const CaptureSettingsPage({super.key, this.onOverlayToggled});

  @override
  State<CaptureSettingsPage> createState() => _CaptureSettingsPageState();
}

class _CaptureSettingsPageState extends State<CaptureSettingsPage>
    with WidgetsBindingObserver {
  final _dbHelper = DBHelper();
  final _screenshotDetector = ScreenshotDetectorService.instance;

  bool _isLoading = true;
  bool _systemOverlayEnabled = false;
  bool _isUpdatingOverlay = false;
  bool _universalScreenshotEnabled = true;
  bool _universalScreenshotRunning = false;
  String _mediaPermissionStatus = 'unavailable';
  bool _overlayAllowed = false;
  bool _notificationAllowed = false;
  bool _locationEnabled = false;
  bool _locationAllowed = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    CaptureSettingsPage.overlaySyncVersion.addListener(_handleExternalOverlayChange);
    _loadStatus();
  }

  @override
  void dispose() {
    CaptureSettingsPage.overlaySyncVersion.removeListener(_handleExternalOverlayChange);
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  void _handleExternalOverlayChange() {
    if (mounted) _loadStatus();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _loadStatus();
    }
  }

  Future<void> _loadStatus({bool syncActiveOverlay = true}) async {
    try {
      final settings = await _dbHelper.getSettings();
      var overlayEnabled = (settings['system_overlay_enabled'] ?? '0') == '1';
      if (syncActiveOverlay && overlayEnabled && !_isUpdatingOverlay) {
        final active = await FlutterOverlayWindow.isActive();
        if (!active) {
          overlayEnabled = false;
          await _dbHelper.updateSystemOverlayEnabled(false);
          widget.onOverlayToggled?.call();
        }
      }
      final enabled = await _screenshotDetector.isUniversalMonitorEnabled();
      final running = await _screenshotDetector.isUniversalMonitorRunning();
      final media = await _screenshotDetector.getPermissionStatus();
      final overlay = await _screenshotDetector.canDrawOverlays();
      final notif = await _screenshotDetector.hasNotificationPermission();
      final locEnabled = await LocationContextService.instance.isEnabled();
      final locAllowed = await LocationContextService.instance.hasPermission();
      if (!mounted) return;
      setState(() {
        _systemOverlayEnabled = overlayEnabled;
        _universalScreenshotEnabled = enabled;
        _universalScreenshotRunning = running;
        _mediaPermissionStatus = media;
        _overlayAllowed = overlay;
        _notificationAllowed = notif;
        _locationEnabled = locEnabled;
        _locationAllowed = locAllowed;
        _isLoading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _isLoading = false);
      ErrorHandler.showErrorSnackBar(
        context,
        message: ErrorHandler.getUserMessage(e),
        onRetry: _loadStatus,
      );
    }
  }

  Future<void> _toggleUniversalScreenshot(bool enabled) async {
    if (enabled) {
      final media = await _screenshotDetector.ensurePermission();
      if (media != 'granted') {
        await _loadStatus();
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text(
                'Grant "Allow all" photo access to enable universal screenshot capture.',
              ),
              behavior: SnackBarBehavior.floating,
            ),
          );
        }
        return;
      }
      if (!await _screenshotDetector.hasNotificationPermission()) {
        await _screenshotDetector.requestNotificationPermission();
      }
      await _screenshotDetector.startUniversalMonitor();
    } else {
      await _screenshotDetector.stopUniversalMonitor();
    }
    await _loadStatus();
  }

  Future<void> _setOverlayEnabled(bool enabled) async {
    final dpr = MediaQuery.devicePixelRatioOf(context);
    setState(() => _isUpdatingOverlay = true);
    try {
      if (enabled) {
        var granted = await FlutterOverlayWindow.isPermissionGranted();
        if (!granted) {
          granted = await FlutterOverlayWindow.requestPermission() ?? false;
        }
        if (!granted) {
          throw Exception('Overlay permission was not granted.');
        }

        final active = await FlutterOverlayWindow.isActive();
        if (!active) {
          // FlutterOverlayWindow.showOverlay expects raw pixels, whereas
          // resizeOverlay converts dp -> px internally.
          final initSizePx = (76 * dpr).round();
          await FlutterOverlayWindow.showOverlay(
            width: initSizePx,
            height: initSizePx,
            alignment: OverlayAlignment.centerRight,
            startPosition: const OverlayPosition(0, 0),
            visibility: NotificationVisibility.visibilityPrivate,
            flag: OverlayFlag.defaultFlag,
            overlayTitle: 'Memory Box capture',
            overlayContent: 'Quick capture is ready',
            enableDrag: true,
            positionGravity: PositionGravity.auto,
          );
        }
      } else {
        final active = await FlutterOverlayWindow.isActive();
        if (active) {
          await FlutterOverlayWindow.closeOverlay();
        }
      }

      await _dbHelper.updateSystemOverlayEnabled(enabled);
      if (!mounted) return;
      setState(() => _systemOverlayEnabled = enabled);
      widget.onOverlayToggled?.call();
      await _loadStatus(syncActiveOverlay: false);
    } catch (e) {
      if (!mounted) return;
      ErrorHandler.showErrorSnackBar(
        context,
        message: ErrorHandler.getUserMessage(e),
      );
    } finally {
      if (mounted) setState(() => _isUpdatingOverlay = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return SettingsSubpageScaffold(
      title: 'Capture & Screenshots',
      child: _isLoading
          ? const Center(child: CircularProgressIndicator())
          : _buildContent(),
    );
  }

  Widget _buildContent() {
    final mediaGranted = _mediaPermissionStatus == 'granted';
    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 32),
      children: [
        Container(
          decoration: AppTheme.glassDecoration(),
          padding: const EdgeInsets.all(20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Icon(Icons.screenshot_rounded,
                      color: AppTheme.primary, size: 24),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Universal Screenshot Capture',
                      style: AppTheme.headlineMd.copyWith(fontSize: 18),
                    ),
                  ),
                  Switch(
                    value: _universalScreenshotEnabled,
                    onChanged: _toggleUniversalScreenshot,
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Text(
                _universalScreenshotRunning
                    ? 'Active in background — detects screenshots taken in any app.'
                    : 'Watch for screenshots anywhere on your phone and prompt to crop, analyze & save.',
                style: AppTheme.bodyMd.copyWith(
                  color: AppTheme.onSurfaceVariant,
                  fontSize: 12.5,
                ),
              ),
              const SizedBox(height: 16),
              _buildPermissionRow(
                icon: Icons.photo_library_rounded,
                label: 'Photos Access',
                granted: mediaGranted,
                actionLabel:
                    _mediaPermissionStatus == 'limited' ? 'Allow All' : 'Allow',
                onTap: () async {
                  await _screenshotDetector.ensurePermission();
                  await _loadStatus();
                },
              ),
              const Divider(height: 20),
              _buildPermissionRow(
                icon: Icons.open_in_new_rounded,
                label: 'Display Over Other Apps',
                subtitle: 'Required to auto-open Memory Box from any app',
                granted: _overlayAllowed,
                actionLabel: 'Enable',
                onTap: () async {
                  await _screenshotDetector.requestOverlayPermission();
                },
              ),
              const Divider(height: 20),
              _buildPermissionRow(
                icon: Icons.notifications_active_rounded,
                label: 'Notifications',
                subtitle: 'Fallback alert & monitor status controls',
                granted: _notificationAllowed,
                actionLabel: 'Allow',
                onTap: () async {
                  await _screenshotDetector.requestNotificationPermission();
                  await _loadStatus();
                },
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        Container(
          padding: const EdgeInsets.all(20),
          decoration: AppTheme.glassDecoration(),
          child: Row(
            children: [
              Container(
                width: 44,
                height: 44,
                decoration: const BoxDecoration(
                  color: AppTheme.secondaryContainer,
                  shape: BoxShape.circle,
                ),
                child: const Icon(
                  Icons.picture_in_picture_rounded,
                  color: Colors.white,
                  size: 22,
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Floating Capture Button',
                      style: AppTheme.bodyMd
                          .copyWith(fontWeight: FontWeight.bold),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'Compact bubble with inline quick note over other apps. You can also add the "Memory Box" Quick Settings tile from Android\'s pull-down shade.',
                      style: AppTheme.bodyMd.copyWith(
                        color: AppTheme.onSurfaceVariant,
                        fontSize: 12,
                      ),
                    ),
                  ],
                ),
              ),
              Switch(
                value: _systemOverlayEnabled,
                onChanged: _isUpdatingOverlay ? null : _setOverlayEnabled,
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
                children: [
                  const Icon(Icons.location_on_outlined,
                      color: AppTheme.primary, size: 22),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Location & Weather Logging',
                      style: AppTheme.headlineMd.copyWith(fontSize: 18),
                    ),
                  ),
                  Switch(
                    value: _locationEnabled,
                    onChanged: _toggleLocationLogging,
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Text(
                'Automatically attach your place name and current weather (via Open-Meteo) when saving a new memory.',
                style: AppTheme.bodyMd.copyWith(
                  color: AppTheme.onSurfaceVariant,
                  fontSize: 12.5,
                ),
              ),
              const SizedBox(height: 12),
              _buildPermissionRow(
                icon: Icons.my_location_rounded,
                label: 'Location Permission',
                granted: _locationAllowed,
                actionLabel: 'Allow',
                onTap: () async {
                  await LocationContextService.instance.requestPermission();
                  await _loadStatus();
                },
              ),
            ],
          ),
        ),
      ],
    );
  }

  Future<void> _toggleLocationLogging(bool enabled) async {
    if (enabled && !_locationAllowed) {
      final granted = await LocationContextService.instance.requestPermission();
      if (!granted) {
        await _loadStatus();
        return;
      }
    }
    await LocationContextService.instance.setEnabled(enabled);
    await _loadStatus();
  }

  Widget _buildPermissionRow({
    required IconData icon,
    required String label,
    String? subtitle,
    required bool granted,
    required String actionLabel,
    required VoidCallback onTap,
  }) {
    final statusColor = granted ? AppTheme.success : AppTheme.warning;
    return Row(
      children: [
        Icon(icon, size: 19, color: statusColor),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                label,
                style: AppTheme.bodyMd.copyWith(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w600,
                ),
              ),
              if (subtitle != null)
                Text(
                  subtitle,
                  style: AppTheme.bodyMd.copyWith(
                    fontSize: 11.5,
                    color: AppTheme.onSurfaceVariant,
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(width: 8),
        if (granted)
          Text(
            'Ready',
            style: AppTheme.labelCaps.copyWith(
              color: AppTheme.success,
              fontSize: 11.5,
              fontWeight: FontWeight.w600,
            ),
          )
        else
          TextButton(
            onPressed: onTap,
            style: TextButton.styleFrom(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              minimumSize: Size.zero,
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            ),
            child: Text(
              actionLabel,
              style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
            ),
          ),
      ],
    );
  }
}
