import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show ScrollDirection;
import 'package:flutter/services.dart';
import 'package:flutter_overlay_window/flutter_overlay_window.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:local_auth/local_auth.dart';
import '../theme/app_theme.dart';
import '../database/db_helper.dart';
import 'memory_feed.dart';
import 'chat_screen.dart';
import 'settings_screen.dart';
import 'settings/capture_settings_page.dart';
import 'add_memory_sheet.dart';
import 'floating_assistant.dart';
import '../services/home_widget_service.dart';
import '../services/share_receiver_service.dart';
import '../services/screenshot_detector_service.dart';
import 'screenshot_review_sheet.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen>
    with TickerProviderStateMixin, WidgetsBindingObserver {
  int _currentIndex = 0;
  final GlobalKey<MemoryFeedState> _feedKey = GlobalKey<MemoryFeedState>();
  final GlobalKey<ChatScreenState> _chatKey = GlobalKey<ChatScreenState>();
  final GlobalKey _screenshotKey = GlobalKey();
  final GlobalKey<FloatingAssistantOverlayState> _assistantKey =
      GlobalKey<FloatingAssistantOverlayState>();
  final DBHelper _dbHelper = DBHelper();
  final LocalAuthentication _localAuth = LocalAuthentication();
  late AnimationController _fabController;
  bool _systemOverlayEnabled = false;
  bool _isLocked = false;
  bool _biometricEnabled = false;
  bool _isAuthenticating = false;
  bool _isRequestingPermission = false;
  bool _mediaPermissionChecked = false;
  final ShareReceiverService _shareReceiver = ShareReceiverService.instance;
  StreamSubscription<SharedContent>? _shareSubscription;
  final ScreenshotDetectorService _screenshotDetector = ScreenshotDetectorService.instance;
  StreamSubscription<DetectedScreenshot>? _screenshotSubscription;
  StreamSubscription<dynamic>? _overlaySubscription;
  String? _lastOverlayAction;
  DateTime? _lastOverlayActionAt;
  final List<DetectedScreenshot> _pendingScreenshots = [];
  bool _isScreenshotSheetOpen = false;
  bool _isFabVisible = true;
  Timer? _lockTimer;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _fabController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 280),
    )..forward();
    _initSystemOverlay();
    _initShareReceiver();
    _initScreenshotDetector();
    _initWidgetAndReminderActions();

    WidgetsBinding.instance.addPostFrameCallback((_) {
      _refreshOverlayState();
      _checkAndProcessPendingOverlayAction();
      _checkInitialBiometricLock();
      _consumePendingLaunchAction();
      _consumePendingRecallHistory();
    });
  }

  void _initWidgetAndReminderActions() {
    HomeWidgetService.instance.setLaunchActionHandler((action) {
      if (!mounted) return;
      if (_isLocked && _biometricEnabled) {
        _authenticateBiometricsAndThen(() => _handleLaunchAction(action));
      } else {
        _handleLaunchAction(action);
      }
    });
  }

  Future<void> _consumePendingLaunchAction() async {
    final action = await HomeWidgetService.instance.consumePendingAction();
    if (!mounted || action == null) return;
    if (_isLocked && _biometricEnabled) {
      _authenticateBiometricsAndThen(() => _handleLaunchAction(action));
    } else {
      _handleLaunchAction(action);
    }
  }

  bool _isDuplicateOverlayAction(String key) {
    final now = DateTime.now();
    if (_lastOverlayAction == key &&
        _lastOverlayActionAt != null &&
        now.difference(_lastOverlayActionAt!) < const Duration(milliseconds: 900)) {
      return true;
    }
    _lastOverlayAction = key;
    _lastOverlayActionAt = now;
    return false;
  }

  void _handleLaunchAction(LaunchAction action) {
    if (!mounted) return;
    if (action.action == 'capture' && action.type != null) {
      final type = action.type!;
      final dedupKey = '$type:${action.text ?? ''}';
      if (_isDuplicateOverlayAction(dedupKey)) return;
      _executeCaptureType(type, initialContent: action.text);
    } else if (action.action == 'open_memory' && action.memoryId != null) {
      _selectTab(0);
      Future.delayed(const Duration(milliseconds: 120), () {
        if (mounted) {
          _feedKey.currentState?.openMemoryById(action.memoryId!);
        }
      });
    }
  }

  void _executeCaptureType(String type, {String? initialContent}) {
    if (!mounted) return;
    switch (type) {
      case 'text':
        _selectTab(0);
        _openAddMemory(initialType: 'text', initialContent: initialContent);
        break;
      case 'voice':
        _selectTab(0);
        _openAddMemory(initialType: 'voice');
        break;
      case 'photo':
      case 'image':
      case 'screenshot':
        _selectTab(0);
        _openAddMemory(initialType: 'photo');
        break;
      case 'voice_assistant':
        if (Navigator.of(context).canPop()) {
          Navigator.of(context).popUntil((route) => route.isFirst);
        }
        _selectTab(1);
        Future.delayed(const Duration(milliseconds: 300), () {
          if (mounted) _assistantKey.currentState?.startVoiceAssistant();
        });
        break;
      case 'recall':
        if (Navigator.of(context).canPop()) {
          Navigator.of(context).popUntil((route) => route.isFirst);
        }
        _selectTab(1);
        break;
      case 'open_app':
        break;
    }
  }

  /// Initialize screenshot auto-detection listener.
  void _initScreenshotDetector() {
    _screenshotDetector.init();
    _screenshotSubscription = _screenshotDetector.stream.listen((DetectedScreenshot screenshot) async {
      if (!mounted) return;
      final lifecycle = WidgetsBinding.instance.lifecycleState;
      debugPrint(
        'HomeScreen: detected screenshot "${screenshot.name}" '
        '(lifecycle=$lifecycle, locked=$_isLocked, sheetOpen=$_isScreenshotSheetOpen)',
      );
      if (_isLocked && _biometricEnabled) {
        _authenticateBiometricsAndThen(() => _enqueueScreenshotReview(screenshot));
      } else {
        _enqueueScreenshotReview(screenshot);
      }
    });
  }

  /// Request Android media & notification permissions once per launch (after vault unlock)
  /// so ScreenshotMonitorService can detect screenshots anywhere on the phone.
  Future<void> _ensureScreenshotPermission() async {
    if (_mediaPermissionChecked || _isRequestingPermission || !mounted) return;
    _mediaPermissionChecked = true;
    _isRequestingPermission = true;
    try {
      final status = await _screenshotDetector.ensurePermission();
      if (!mounted) return;
      if (status == 'granted') {
        final hasNotif = await _screenshotDetector.hasNotificationPermission();
        if (!hasNotif) {
          await _screenshotDetector.requestNotificationPermission();
        }
        final monitorEnabled =
            await _screenshotDetector.isUniversalMonitorEnabled();
        if (monitorEnabled) {
          await _screenshotDetector.startUniversalMonitor();
        }
        final canOverlay = await _screenshotDetector.canDrawOverlays();
        if (!canOverlay && monitorEnabled && mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: const Text(
                'Enable "Display over other apps" so screenshots taken anywhere auto-open Memory Box.',
              ),
              behavior: SnackBarBehavior.floating,
              duration: const Duration(seconds: 6),
              action: SnackBarAction(
                label: 'Enable',
                onPressed: () {
                  _screenshotDetector.requestOverlayPermission();
                },
              ),
            ),
          );
        }
      } else if (status == 'limited') {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Choose "Allow all" photos access in Settings for automatic screenshot detection.',
            ),
            behavior: SnackBarBehavior.floating,
            duration: Duration(seconds: 4),
          ),
        );
      } else if (status == 'denied') {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Photo access is needed for automatic screenshot detection.',
            ),
            behavior: SnackBarBehavior.floating,
            duration: Duration(seconds: 4),
          ),
        );
      }
    } finally {
      _isRequestingPermission = false;
      _lockTimer?.cancel();
      _lockTimer = null;
    }
  }

  /// Queue screenshots so rapid back-to-back captures don't stack overlapping bottom sheets.
  void _enqueueScreenshotReview(DetectedScreenshot screenshot) {
    if (!mounted) return;
    _pendingScreenshots.add(screenshot);
    if (!_isScreenshotSheetOpen) {
      _showNextQueuedScreenshot();
    }
  }

  /// Show the next queued screenshot review sheet.
  Future<void> _showNextQueuedScreenshot() async {
    if (!mounted || _isScreenshotSheetOpen || _pendingScreenshots.isEmpty) return;
    final screenshot = _pendingScreenshots.removeAt(0);
    _isScreenshotSheetOpen = true;
    try {
      await showModalBottomSheet(
        context: context,
        isScrollControlled: true,
        backgroundColor: Colors.transparent,
        builder: (ctx) => ScreenshotReviewSheet(
          screenshotFile: screenshot.file,
          onMemoryAdded: () {
            _feedKey.currentState?.loadMemories();
            if (mounted) {
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(
                  content: Text('Screenshot saved to Memory Box!'),
                  behavior: SnackBarBehavior.floating,
                  duration: Duration(seconds: 2),
                ),
              );
            }
          },
        ),
      );
    } finally {
      _isScreenshotSheetOpen = false;
      if (mounted && _pendingScreenshots.isNotEmpty) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          _showNextQueuedScreenshot();
        });
      }
    }
  }

  /// Initialize the share receiver to listen for content shared from other apps.
  void _initShareReceiver() {
    _shareReceiver.init();
    _shareSubscription = _shareReceiver.stream.listen((SharedContent content) {
      if (!mounted) return;
      if (_isLocked && _biometricEnabled) {
        // If vault is locked, authenticate first, then open with shared content
        _authenticateBiometricsAndThen(() => _openAddMemoryWithSharedContent(content));
      } else {
        _openAddMemoryWithSharedContent(content);
      }
    });
  }

  /// Authenticate biometrics and then call [onSuccess] if authenticated.
  Future<void> _authenticateBiometricsAndThen(VoidCallback onSuccess) async {
    if (_isAuthenticating) return;
    _isAuthenticating = true;
    try {
      final authenticated = await _localAuth.authenticate(
        localizedReason: 'Unlock your Memory Box vault to save shared content',
        options: const AuthenticationOptions(
          stickyAuth: true,
          biometricOnly: false,
        ),
      );
      if (authenticated && mounted) {
        setState(() => _isLocked = false);
        onSuccess();
      }
    } catch (e) {
      debugPrint('Biometric authentication error: $e');
    } finally {
      _isAuthenticating = false;
    }
  }

  /// Open AddMemorySheet pre-populated with content from Android share sheet.
  void _openAddMemoryWithSharedContent(SharedContent content) {
    if (!mounted) return;
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => AddMemorySheet(
        initialType: content.suggestedType,
        initialContent: content.hasText ? content.text : null,
        initialImages: content.hasImages ? content.images : null,
        initialTags: content.autoTags,
        autoProcess: true,
        onMemoryAdded: () {
          _feedKey.currentState?.loadMemories();
          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(
                content: Text('Shared content saved to Memory Box!'),
                behavior: SnackBarBehavior.floating,
                duration: Duration(seconds: 2),
              ),
            );
          }
        },
      ),
    );
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused || state == AppLifecycleState.inactive) {
      if (_biometricEnabled && !_isLocked && !_isRequestingPermission && !_isAuthenticating) {
        // Start a grace period — only lock if the app stays in background for 5+ seconds.
        // This prevents locking on brief events like notification shade, permission dialogs, etc.
        _lockTimer?.cancel();
        _lockTimer = Timer(const Duration(seconds: 5), () {
          final currentState = WidgetsBinding.instance.lifecycleState;
          if (mounted &&
              _biometricEnabled &&
              !_isRequestingPermission &&
              !_isAuthenticating &&
              currentState != AppLifecycleState.resumed) {
            setState(() => _isLocked = true);
          }
        });
      }
    } else if (state == AppLifecycleState.resumed) {
      // Cancel the lock timer if user returns quickly
      _lockTimer?.cancel();
      _lockTimer = null;
      _refreshOverlayState();
      _checkAndProcessPendingOverlayAction();
      _checkBiometricOnResume();
      if (_currentIndex == 1) {
        _chatKey.currentState?.reloadSharedHistory();
      }
    }
  }

  Future<void> _checkInitialBiometricLock() async {
    try {
      final enabled = await _dbHelper.getBiometricLockEnabled();
      _biometricEnabled = enabled;
      if (enabled && mounted) {
        setState(() => _isLocked = true);
        await _authenticateBiometrics();
      } else if (mounted) {
        await _ensureScreenshotPermission();
      }
    } catch (_) {
      if (mounted && !_isLocked) {
        await _ensureScreenshotPermission();
      }
    }
  }

  Future<void> _checkBiometricOnResume() async {
    try {
      final enabled = await _dbHelper.getBiometricLockEnabled();
      _biometricEnabled = enabled;
      if (enabled && _isLocked && !_isAuthenticating) {
        _authenticateBiometrics();
      }
    } catch (_) {}
  }

  Future<void> _authenticateBiometrics() async {
    if (_isAuthenticating) return;
    _isAuthenticating = true;
    try {
      final authenticated = await _localAuth.authenticate(
        localizedReason: 'Unlock your Memory Box vault',
        options: const AuthenticationOptions(
          stickyAuth: true,
          biometricOnly: false,
        ),
      );
      if (authenticated && mounted) {
        setState(() {
          _isLocked = false;
        });
        await _ensureScreenshotPermission();
      }
    } catch (e) {
      debugPrint('Biometric authentication error: $e');
    } finally {
      _isAuthenticating = false;
    }
  }

  Future<void> _checkAndProcessPendingOverlayAction() async {
    try {
      final action = await _dbHelper.getPendingOverlayAction();
      if (action == null || action.isEmpty) return;

      await _dbHelper.updatePendingOverlayAction(null);
      debugPrint('Processing pending overlay action in home screen: $action');

      if (!mounted) return;

      final mappedType = switch (action) {
        'open_text' || 'text' => 'text',
        'open_photo' || 'open_image' || 'open_screenshot' || 'photo' || 'image' => 'photo',
        'open_voice' || 'voice' => 'voice',
        'open_voice_assistant' || 'voice_assistant' => 'voice_assistant',
        'open_recall' || 'recall' => 'recall',
        _ => null,
      };
      if (mappedType == null) return;
      if (_isDuplicateOverlayAction('$mappedType:')) return;

      if (_isLocked && _biometricEnabled) {
        _authenticateBiometricsAndThen(() => _executeCaptureType(mappedType));
      } else {
        _executeCaptureType(mappedType);
      }
    } catch (e) {
      debugPrint('Error checking or processing pending overlay action: $e');
    }
  }

  Future<void> _refreshOverlayState() async {
    try {
      final settings = await _dbHelper.getSettings();
      final enabled = (settings['system_overlay_enabled'] ?? '0') == '1';
      if (mounted && enabled != _systemOverlayEnabled) {
        setState(() => _systemOverlayEnabled = enabled);
      }
    } catch (_) {}
  }

  static const _appLauncherChannel = MethodChannel(
    'com.memorybox.memorybox/app_launcher',
  );
  static const _overlayBridgeChannel = MethodChannel(
    'com.memorybox.memorybox/overlay_bridge',
  );

  Future<void> _bringAppToForeground() async {
    try {
      await _appLauncherChannel.invokeMethod('bringToForeground');
    } catch (e) {
      debugPrint('Failed to bring app to foreground: $e');
    }
  }

  Future<void> _initSystemOverlay() async {
    _overlayBridgeChannel.setMethodCallHandler((call) async {
      if (call.method == 'onOverlayEvent') {
        final args = call.arguments as Map?;
        final event = args?['event']?.toString() ?? '';
        if (event == 'recall_history') {
          _applyRecallHistoryPayload(args);
          return null;
        }
        _handleOverlayEvent(event);
      }
      return null;
    });
    _overlaySubscription = FlutterOverlayWindow.overlayListener.listen((data) {
      _handleOverlayEvent(data?.toString() ?? '');
    });
  }

  Future<void> _consumePendingRecallHistory() async {
    try {
      final result = await _overlayBridgeChannel
          .invokeMethod<dynamic>('consumePendingRecallHistory');
      if (result is Map) {
        _applyRecallHistoryPayload(result);
      }
    } catch (_) {}
  }

  void _applyRecallHistoryPayload(Map<dynamic, dynamic>? args) {
    if (!mounted || args == null) return;
    final rawList = args['messages'] as List?;
    final messages = rawList
            ?.whereType<Map>()
            .map((m) => Map<String, dynamic>.from(m))
            .toList() ??
        const <Map<String, dynamic>>[];
    final draft = args['draft']?.toString();

    void deliver() {
      if (!mounted) return;
      if (Navigator.of(context).canPop()) {
        Navigator.of(context).popUntil((route) => route.isFirst);
      }
      _selectTab(1);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        _chatKey.currentState?.importOverlayConversation(
          messages,
          draft: draft,
        );
      });
    }

    if (_isLocked && _biometricEnabled) {
      _authenticateBiometricsAndThen(deliver);
    } else {
      deliver();
    }
  }

  void _handleOverlayEvent(String raw) {
    debugPrint('Overlay event received in main app: $raw');
    if (raw.isEmpty) return;

    if (raw == 'close_bubble') {
      _dbHelper.updateSystemOverlayEnabled(false).then((_) {
        _refreshOverlayState();
        CaptureSettingsPage.notifyOverlayChanged();
      });
      return;
    }
    if (raw == 'memory_saved') {
      _feedKey.currentState?.loadMemories();
      unawaited(HomeWidgetService.instance.refreshWidget());
      return;
    }

    String? type;
    String? noteText;
    if (raw.startsWith('quick_note:')) {
      type = 'text';
      noteText = raw.substring('quick_note:'.length).trim();
    } else {
      type = switch (raw) {
        'open_text' || 'text' => 'text',
        'open_photo' || 'open_image' || 'photo' || 'image' => 'photo',
        'open_voice' || 'voice' => 'voice',
        'open_voice_assistant' || 'voice_assistant' => 'voice_assistant',
        'open_recall' || 'recall' => 'recall',
        'open_app' => 'open_app',
        _ => null,
      };
    }
    if (type == null) return;
    final resolvedType = type;
    if (_isDuplicateOverlayAction('$resolvedType:${noteText ?? ''}')) return;

    _bringAppToForeground().then((_) {
      if (!mounted) return;
      if (_isLocked && _biometricEnabled) {
        _authenticateBiometricsAndThen(
          () => _executeCaptureType(resolvedType, initialContent: noteText),
        );
      } else {
        _executeCaptureType(resolvedType, initialContent: noteText);
      }
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _fabController.dispose();
    _shareSubscription?.cancel();
    _screenshotSubscription?.cancel();
    _overlaySubscription?.cancel();
    _overlayBridgeChannel.setMethodCallHandler(null);
    HomeWidgetService.instance.clearLaunchActionHandler();
    _lockTimer?.cancel();
    super.dispose();
  }

  void _selectTab(int index) {
    if (!mounted) return;
    setState(() => _currentIndex = index);
    if (index == 0) {
      _isFabVisible = true;
      _fabController.forward();
    } else {
      _fabController.reverse();
      if (index == 1) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _chatKey.currentState?.reloadSharedHistory();
        });
      }
    }
  }

  void _openAddMemory({String? initialType, String? initialContent}) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => AddMemorySheet(
        initialType: initialType,
        initialContent: initialContent,
        onMemoryAdded: () {
          _feedKey.currentState?.loadMemories();
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: [
        RepaintBoundary(
          key: _screenshotKey,
          child: Scaffold(
            extendBody: false,
            body: Stack(
              children: [
                SafeArea(
                  bottom: false,
                  child: NotificationListener<UserScrollNotification>(
                    onNotification: (notification) {
                      if (_currentIndex == 0) {
                        if (notification.direction == ScrollDirection.reverse &&
                            _isFabVisible) {
                          _isFabVisible = false;
                          _fabController.reverse();
                        } else if (notification.direction ==
                                ScrollDirection.forward &&
                            !_isFabVisible) {
                          _isFabVisible = true;
                          _fabController.forward();
                        }
                      }
                      return false;
                    },
                    child: IndexedStack(
                      index: _currentIndex,
                      children: [
                        Padding(
                          padding: const EdgeInsets.only(top: 64.0),
                          child: MemoryFeed(
                            key: _feedKey,
                            onMemoriesChanged: () {
                              if (mounted) setState(() {});
                            },
                          ),
                        ),
                        Padding(
                          padding: const EdgeInsets.only(top: 64.0),
                          child: ChatScreen(key: _chatKey),
                        ),
                        Padding(
                          padding: const EdgeInsets.only(top: 64.0),
                          child: SettingsScreen(onOverlayToggled: _refreshOverlayState),
                        ),
                      ],
                    ),
                  ),
                ),
                Positioned(
                  top: 0,
                  left: 0,
                  right: 0,
                  child: _buildHeader(),
                ),
              ],
            ),
            floatingActionButton: null,
            bottomNavigationBar: _buildBottomNav(),
          ),
        ),
        Positioned.fill(
          child: FloatingAssistantOverlay(
            key: _assistantKey,
            screenshotKey: _screenshotKey,
            showBubble: false,
            onMemoryAdded: () {
              _feedKey.currentState?.loadMemories();
            },
            onOpenRecall: () => _selectTab(1),
          ),
        ),
        if (_isLocked)
          Positioned.fill(
            child: _buildLockGate(),
          ),
      ],
    );
  }

  Widget _buildLockGate() {
    return Scaffold(
      backgroundColor: AppTheme.surface,
      body: Stack(
        children: [
          Container(
            decoration: const BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [
                  Color(0xFFEDE9FE),
                  Color(0xFFF7F9FB),
                  Color(0xFFECEEF0),
                ],
              ),
            ),
          ),
          SafeArea(
            child: Center(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 32.0),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Container(
                      width: 88,
                      height: 88,
                      padding: const EdgeInsets.all(16),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        shape: BoxShape.circle,
                        boxShadow: [
                          BoxShadow(
                            color: AppTheme.secondary.withValues(alpha: 0.25),
                            blurRadius: 28,
                            offset: const Offset(0, 10),
                          ),
                        ],
                      ),
                      child: Image.asset(
                        'assets/images/logo.png',
                        fit: BoxFit.contain,
                      ),
                    ),
                    const SizedBox(height: 24),
                    Text(
                      'Memory Box',
                      style: GoogleFonts.newsreader(
                        fontSize: 26,
                        fontWeight: FontWeight.w800,
                        color: AppTheme.primary,
                        letterSpacing: -0.5,
                      ),
                    ),
                    const SizedBox(height: 10),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 5,
                      ),
                      decoration: BoxDecoration(
                        color: AppTheme.secondary.withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(100),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(
                            Icons.lock_rounded,
                            size: 14,
                            color: AppTheme.secondary,
                          ),
                          const SizedBox(width: 6),
                          Text(
                            'VAULT LOCKED',
                            style: AppTheme.labelCaps.copyWith(
                              color: AppTheme.secondary,
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 16),
                    Text(
                      'Your personal second brain is secured with biometric protection.',
                      textAlign: TextAlign.center,
                      style: AppTheme.bodyMd.copyWith(
                        color: AppTheme.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(height: 36),
                    ElevatedButton.icon(
                      onPressed: _authenticateBiometrics,
                      icon: const Icon(Icons.fingerprint_rounded, size: 24),
                      label: const Text('Unlock Vault'),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: AppTheme.primary,
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 32,
                          vertical: 16,
                        ),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(
                            AppTheme.radiusFull,
                          ),
                        ),
                        elevation: 4,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildHeader() {
    return Container(
      height: 64 + MediaQuery.of(context).padding.top,
      padding: EdgeInsets.only(
        top: MediaQuery.of(context).padding.top,
        left: 20,
        right: 20,
      ),
      decoration: const BoxDecoration(
        color: AppTheme.surface,
        border: Border(
          bottom: BorderSide(color: AppTheme.outlineVariant, width: 1),
        ),
      ),
      child: Row(
        children: [
          Image.asset(
            'assets/images/logo.png',
            width: 32,
            height: 32,
          ),
          const SizedBox(width: 10),
          Text(
            'Memory Box',
            style: GoogleFonts.newsreader(
              color: AppTheme.primary,
              fontSize: 22,
              fontWeight: FontWeight.w600,
              letterSpacing: -0.3,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildBottomNav() {
    return Container(
      decoration: const BoxDecoration(
        color: AppTheme.surfaceContainerLowest,
        border: Border(
          top: BorderSide(color: AppTheme.outlineVariant, width: 1),
        ),
      ),
      child: SafeArea(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceAround,
            children: [
              _buildNavItem(0, Icons.timeline_rounded, 'Feed'),
              _buildNavItem(1, Icons.psychology_outlined, 'Recall'),
              _buildNavItem(2, Icons.settings_outlined, 'Settings'),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildNavItem(int index, IconData icon, String label) {
    final isSelected = _currentIndex == index;
    return GestureDetector(
      onTap: () => _selectTab(index),
      behavior: HitTestBehavior.opaque,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 6),
            decoration: BoxDecoration(
              color: isSelected
                  ? AppTheme.secondaryFixed
                  : Colors.transparent,
              borderRadius: BorderRadius.circular(AppTheme.radiusFull),
            ),
            child: Icon(
              icon,
              color: isSelected ? AppTheme.secondary : AppTheme.onSurfaceVariant,
              size: 22,
            ),
          ),
          const SizedBox(height: 3),
          Text(
            label,
            style: GoogleFonts.newsreader(
              fontSize: 12,
              color: isSelected ? AppTheme.secondary : AppTheme.onSurfaceVariant,
              fontWeight: isSelected ? FontWeight.w600 : FontWeight.w500,
            ),
          ),
        ],
      ),
    );
  }
}
