import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_markdown/flutter_markdown.dart';
import 'package:flutter_overlay_window/flutter_overlay_window.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:uuid/uuid.dart';
import '../database/db_helper.dart';
import '../models/memory.dart';
import '../services/app_help_service.dart';
import '../services/llm_service.dart';
import '../theme/app_theme.dart';
import '../utils/memory_text_utils.dart';

enum _OverlayMode { bubble, menu, quickNote, recall }

class _MiniRecallMessage {
  final String text;
  final bool isUser;
  final bool isError;
  final List<Memory> sources;
  final DateTime timestamp;

  _MiniRecallMessage({
    required this.text,
    required this.isUser,
    this.isError = false,
    this.sources = const [],
    DateTime? timestamp,
  }) : timestamp = timestamp ?? DateTime.now();
}

/// Compact floating capture bubble displayed over other apps.
///
/// - Resting `54x54` badge auto-dims after 3s idle so it never distracts.
/// - Tap expands a slim archival quick-action menu (**Note**, **Voice**,
///   **Image**, **Recall**, **Hide**).
/// - **Note** opens an inline mini composer right inside the overlay (using
///   `OverlayFlag.focusPointer` for soft keyboard focus) so quick notes save
///   without leaving the current app.
/// - **Recall** opens an inline mini chat popup over other apps that queries
///   your saved memories and displays the formatted answer and source chips.
/// - Long-press jumps straight into voice Recall inside the app.
class OverlayBubbleWidget extends StatefulWidget {
  const OverlayBubbleWidget({super.key});

  @override
  State<OverlayBubbleWidget> createState() => _OverlayBubbleWidgetState();
}

class _OverlayBubbleWidgetState extends State<OverlayBubbleWidget>
    with SingleTickerProviderStateMixin {
  static const _bridgeChannel = MethodChannel(
    'com.memorybox.memorybox/overlay_bridge',
  );

  static const double _bubbleSize = 54.0;
  static const int _bubbleWin = 76;
  static const int _menuW = 208;
  static const int _menuH = 336;
  static const int _noteW = 304;
  static const int _noteH = 248;
  static const int _recallW = 326;
  static const int _recallH = 404;

  final DBHelper _dbHelper = DBHelper();
  final LLMService _llmService = LLMService();
  final TextEditingController _noteController = TextEditingController();
  final FocusNode _noteFocus = FocusNode();
  final TextEditingController _recallController = TextEditingController();
  final FocusNode _recallFocus = FocusNode();
  final ScrollController _recallScrollController = ScrollController();

  StreamSubscription<dynamic>? _listenerSub;
  Timer? _dimTimer;
  Timer? _savedTimer;

  late final AnimationController _animController;
  late final Animation<double> _scaleAnim;

  _OverlayMode _mode = _OverlayMode.bubble;
  bool _isDimmed = false;
  bool _isSaving = false;
  bool _isAskingRecall = false;
  bool _hasLoadedRecallHistory = false;
  int _recallGeneration = 0;
  bool _showSavedBanner = false;
  final List<_MiniRecallMessage> _recallMessages = [];
  double _savedBubbleX = 0;
  double _savedBubbleY = 0;

  @override
  void initState() {
    super.initState();
    _animController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 200),
    );
    _scaleAnim = CurvedAnimation(
      parent: _animController,
      curve: Curves.easeOutCubic,
    );

    _listenerSub = FlutterOverlayWindow.overlayListener.listen((data) {
      if (data == 'close') {
        FlutterOverlayWindow.closeOverlay();
      }
    });
    _scheduleDim();
  }

  @override
  void dispose() {
    _listenerSub?.cancel();
    _dimTimer?.cancel();
    _savedTimer?.cancel();
    _animController.dispose();
    _noteController.dispose();
    _noteFocus.dispose();
    _recallController.dispose();
    _recallFocus.dispose();
    _recallScrollController.dispose();
    super.dispose();
  }

  void _wakeBubble() {
    if (_isDimmed) {
      setState(() => _isDimmed = false);
    }
    _scheduleDim();
  }

  void _scheduleDim() {
    _dimTimer?.cancel();
    if (_mode != _OverlayMode.bubble) return;
    _dimTimer = Timer(const Duration(seconds: 3), () {
      if (mounted && _mode == _OverlayMode.bubble && !_showSavedBanner) {
        setState(() => _isDimmed = true);
      }
    });
  }

  void _notifyBridge(String method) {
    unawaited(
      _bridgeChannel.invokeMethod<bool>(method).catchError((Object e) {
        debugPrint('Overlay bridge $method failed: $e');
        return false;
      }),
    );
  }

  Size? _displaySizeDp() {
    final displays = WidgetsBinding.instance.platformDispatcher.displays;
    if (displays.isEmpty) return null;
    final display = displays.first;
    final dpr = display.devicePixelRatio;
    if (dpr <= 0 || display.size.width <= 0 || display.size.height <= 0) {
      return null;
    }
    return Size(display.size.width / dpr, display.size.height / dpr);
  }

  Future<void> _captureBubbleAnchorIfNeeded() async {
    if (_mode != _OverlayMode.bubble) return;
    try {
      final pos = await FlutterOverlayWindow.getOverlayPosition();
      final displaySize = _displaySizeDp();
      if (displaySize != null) {
        final onLeftHalf = (pos.x + _bubbleWin / 2) > (displaySize.width / 2);
        // Snap to exact edge to prevent 2-3 px pxToDp/toInt drift per tap.
        _savedBubbleX = onLeftHalf
            ? (displaySize.width - _bubbleWin).ceilToDouble()
            : 0.0;
      } else {
        _savedBubbleX = pos.x;
      }
      _savedBubbleY = pos.y.roundToDouble();
    } catch (_) {}
  }

  Future<void> _movePanelIntoBounds(
    int panelW,
    int panelH, {
    bool isQuickNote = false,
  }) async {
    final displaySize = _displaySizeDp();
    if (displaySize == null) return;

    final maxX = (displaySize.width - panelW).floorToDouble().clamp(
          0.0,
          double.infinity,
        );
    final targetX = _savedBubbleX.clamp(0.0, maxX);

    final halfH = displaySize.height / 2;
    const statusPad = 56.0;
    final bottomReserve = isQuickNote ? 360.0 : 64.0;
    final minY = -(halfH - statusPad - panelH / 2);
    final maxY = halfH - bottomReserve - panelH / 2;
    final targetY = maxY >= minY ? _savedBubbleY.clamp(minY, maxY) : minY;

    try {
      await FlutterOverlayWindow.moveOverlay(OverlayPosition(targetX, targetY));
    } catch (_) {}
  }

  Future<void> _setBubbleMode() async {
    _noteFocus.unfocus();
    _recallFocus.unfocus();
    if (_animController.status != AnimationStatus.dismissed) {
      await _animController.reverse();
    }
    try {
      await FlutterOverlayWindow.updateFlag(OverlayFlag.defaultFlag);
      await FlutterOverlayWindow.resizeOverlay(_bubbleWin, _bubbleWin, true);
      await FlutterOverlayWindow.moveOverlay(
        OverlayPosition(_savedBubbleX, _savedBubbleY),
      );
    } catch (_) {}
    if (!mounted) return;
    setState(() {
      _mode = _OverlayMode.bubble;
      _isDimmed = false;
    });
    _scheduleDim();
  }

  Future<void> _openMenu() async {
    _dimTimer?.cancel();
    final fromBubble = _mode == _OverlayMode.bubble;
    if (fromBubble) {
      // Let OverlayService's ACTION_UP TrayAnimationTimerTask finish its 1-2
      // ticks before moving the expanded menu, or it snaps x back off-screen.
      await Future<void>.delayed(const Duration(milliseconds: 80));
      if (!mounted) return;
      await _captureBubbleAnchorIfNeeded();
    }
    try {
      await FlutterOverlayWindow.updateFlag(OverlayFlag.defaultFlag);
      await _movePanelIntoBounds(_menuW, _menuH);
      await FlutterOverlayWindow.resizeOverlay(_menuW, _menuH, false);
    } catch (_) {}
    if (!mounted) return;
    setState(() {
      _isDimmed = false;
      _showSavedBanner = false;
      _mode = _OverlayMode.menu;
    });
    _animController.forward(from: 0);
  }

  Future<void> _openQuickNote() async {
    _dimTimer?.cancel();
    await _captureBubbleAnchorIfNeeded();
    try {
      await _movePanelIntoBounds(_noteW, _noteH, isQuickNote: true);
      await FlutterOverlayWindow.resizeOverlay(_noteW, _noteH, false);
      await FlutterOverlayWindow.updateFlag(OverlayFlag.focusPointer);
    } catch (_) {}
    if (!mounted) return;
    setState(() {
      _isDimmed = false;
      _showSavedBanner = false;
      _mode = _OverlayMode.quickNote;
    });
    _animController.forward(from: 0);
    Future.delayed(const Duration(milliseconds: 120), () {
      if (mounted && _mode == _OverlayMode.quickNote) {
        _noteFocus.requestFocus();
      }
    });
  }

  List<Map<String, dynamic>> _serializeRecallMessages() {
    return _recallMessages
        .map(
          (m) => <String, dynamic>{
            'text': m.text,
            'isUser': m.isUser,
            'timestamp': m.timestamp.millisecondsSinceEpoch,
            'sourceIds': m.sources.map((s) => s.id).toList(),
            'isError': m.isError,
          },
        )
        .toList();
  }

  Future<void> _persistRecallMessages({String? draft}) async {
    try {
      await _dbHelper.saveRecallMessages(
        _serializeRecallMessages(),
        draft: draft,
      );
    } catch (_) {}
  }

  Future<void> _loadSharedRecallHistory() async {
    if (_isAskingRecall) return;
    final gen = _recallGeneration;
    try {
      final state = await _dbHelper.getRecallChatState();
      List<Memory> memories = const [];
      try {
        memories = await _dbHelper.getMemories();
      } catch (_) {}
      final byId = {for (final m in memories) m.id: m};
      final loaded = <_MiniRecallMessage>[];
      for (final raw in state.messages) {
        final text = (raw['text'] ?? '').toString();
        if (text.trim().isEmpty) continue;
        final isUser = raw['isUser'] == true;
        final isError = raw['isError'] == true;
        final tsMs = raw['timestamp'];
        final timestamp = tsMs is int
            ? DateTime.fromMillisecondsSinceEpoch(tsMs)
            : DateTime.now();
        final ids = (raw['sourceIds'] as List?)
                ?.map((e) => e.toString())
                .toList() ??
            const <String>[];
        final sources = (!isUser && !isError)
            ? ids.map((id) => byId[id]).whereType<Memory>().take(3).toList()
            : const <Memory>[];
        loaded.add(
          _MiniRecallMessage(
            text: text,
            isUser: isUser,
            isError: isError,
            sources: sources,
            timestamp: timestamp,
          ),
        );
      }
      if (!mounted || gen != _recallGeneration || _isAskingRecall) return;
      _hasLoadedRecallHistory = true;
      setState(() {
        _recallMessages
          ..clear()
          ..addAll(loaded);
        if (_recallController.text.isEmpty && state.draft.trim().isNotEmpty) {
          _recallController.text = state.draft.trim();
          _recallController.selection = TextSelection.fromPosition(
            TextPosition(offset: _recallController.text.length),
          );
        }
      });
      if (loaded.isNotEmpty) {
        _scrollRecallToBottom();
      }
    } catch (_) {
      if (gen == _recallGeneration) {
        _hasLoadedRecallHistory = true;
      }
    }
  }

  Future<void> _openRecallChat() async {
    _dimTimer?.cancel();
    await _captureBubbleAnchorIfNeeded();
    try {
      await _movePanelIntoBounds(_recallW, _recallH, isQuickNote: true);
      await FlutterOverlayWindow.resizeOverlay(_recallW, _recallH, false);
      await FlutterOverlayWindow.updateFlag(OverlayFlag.focusPointer);
    } catch (_) {}
    if (!mounted) return;
    setState(() {
      _isDimmed = false;
      _showSavedBanner = false;
      _mode = _OverlayMode.recall;
    });
    _animController.forward(from: 0);
    unawaited(_loadSharedRecallHistory());
    Future.delayed(const Duration(milliseconds: 120), () {
      if (mounted && _mode == _OverlayMode.recall) {
        _recallFocus.requestFocus();
      }
    });
  }

  void _scrollRecallToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_recallScrollController.hasClients) return;
      _recallScrollController.animateTo(
        _recallScrollController.position.maxScrollExtent,
        duration: const Duration(milliseconds: 220),
        curve: Curves.easeOutCubic,
      );
    });
  }

  List<Memory> _matchRecallSources(String reply, List<Memory> memories) {
    final lower = reply.toLowerCase();
    if (lower.startsWith("i couldn't find") ||
        lower.startsWith("i didn't find") ||
        lower.startsWith('no memories found')) {
      return const [];
    }
    final matched = <Memory>[];
    final seen = <String>{};
    for (final m in memories) {
      final title = m.title.trim().toLowerCase();
      if (title.length < 3) continue;
      if (lower.contains(title) && seen.add(m.id)) {
        matched.add(m);
        if (matched.length >= 3) break;
      }
    }
    return matched;
  }

  Future<void> _submitRecallQuery() async {
    final query = _recallController.text.trim();
    if (query.isEmpty || _isAskingRecall) return;

    if (!_hasLoadedRecallHistory) {
      await _loadSharedRecallHistory();
      if (!mounted) return;
    }

    final gen = _recallGeneration;
    _recallController.clear();
    final builtInAnswer = AppHelpService.matchQuery(query);
    if (builtInAnswer != null) {
      setState(() {
        _recallMessages.add(_MiniRecallMessage(text: query, isUser: true));
        _recallMessages.add(
          _MiniRecallMessage(text: builtInAnswer, isUser: false),
        );
      });
      await _persistRecallMessages(draft: '');
      _scrollRecallToBottom();
      return;
    }

    setState(() {
      _recallMessages.add(_MiniRecallMessage(text: query, isUser: true));
      _isAskingRecall = true;
    });
    await _persistRecallMessages(draft: '');
    _scrollRecallToBottom();

    try {
      final memories = await _dbHelper.getMemories();
      final reply = await _llmService.chatWithMemory(query, memories);
      final sources = _matchRecallSources(reply, memories);
      if (!mounted || gen != _recallGeneration) return;
      setState(() {
        _isAskingRecall = false;
        _recallMessages.add(
          _MiniRecallMessage(text: reply, isUser: false, sources: sources),
        );
      });
      await _persistRecallMessages(draft: '');
    } catch (e) {
      if (!mounted || gen != _recallGeneration) return;
      setState(() {
        _isAskingRecall = false;
        _recallMessages.add(
          _MiniRecallMessage(
            text: e.toString().replaceFirst('Exception: ', ''),
            isUser: false,
            isError: true,
          ),
        );
      });
      await _persistRecallMessages(draft: '');
    }
    _scrollRecallToBottom();
  }

  Future<void> _openMemoryFromOverlay(String memoryId) async {
    try {
      await _bridgeChannel.invokeMethod<bool>('openMemory', {
        'memoryId': memoryId,
      });
    } catch (e) {
      debugPrint('Overlay bridge openMemory failed: $e');
    }
    await _setBubbleMode();
  }

  Future<void> _openUrlFromOverlay(String url) async {
    try {
      await _bridgeChannel.invokeMethod<bool>('openUrl', {'url': url});
    } catch (e) {
      debugPrint('Overlay bridge openUrl failed: $e');
    }
  }

  Future<void> _expandRecallToApp() async {
    final draft = _recallController.text.trim();
    if (_recallMessages.isNotEmpty) {
      await _persistRecallMessages(draft: draft);
    } else if (draft.isNotEmpty) {
      try {
        await _dbHelper.saveRecallDraft(draft);
      } catch (_) {}
    }

    if (_recallMessages.isEmpty && draft.isEmpty) {
      await _launchAppCapture('recall');
      return;
    }

    final payload = _serializeRecallMessages();

    try {
      await _bridgeChannel.invokeMethod<bool>('openRecallWithHistory', {
        'messages': payload,
        if (draft.isNotEmpty) 'draft': draft,
      });
    } catch (e) {
      debugPrint('Overlay bridge openRecallWithHistory failed: $e');
    }

    _recallGeneration++;
    if (mounted) {
      setState(() {
        _recallMessages.clear();
        _recallController.clear();
        _isAskingRecall = false;
        _hasLoadedRecallHistory = false;
      });
    }
    await _setBubbleMode();
  }

  Future<void> _launchAppCapture(String type, {String? noteText}) async {
    // Launch MainActivity directly via native overlay bridge (url_launcher
    // fails with NO_ACTIVITY in the overlay engine, and flutter_overlay_window's
    // static WindowSetup.messenger gets overwritten by the overlay engine itself).
    try {
      await _bridgeChannel.invokeMethod<bool>('openCapture', {
        'type': type,
        if (noteText != null && noteText.isNotEmpty) 'text': noteText,
      });
    } catch (e) {
      debugPrint('Overlay bridge openCapture failed: $e');
    }

    await _setBubbleMode();
  }

  Future<void> _saveQuickNote() async {
    final text = _noteController.text.trim();
    if (text.isEmpty || _isSaving) return;

    setState(() => _isSaving = true);
    final title = MemoryTextUtils.cleanSubjectTitle(
      text,
      userNote: text,
      fallback: 'Quick note',
    );
    final memory = Memory(
      id: const Uuid().v4(),
      type: MemoryType.text,
      title: title,
      content: text,
      tags: const ['quick-capture'],
      createdAt: DateTime.now(),
    );

    var savedDirectly = false;
    try {
      await _dbHelper.insertMemory(memory);
      savedDirectly = true;
    } catch (e) {
      debugPrint('Overlay direct DB save unavailable, handing off to app: $e');
    }

    _noteController.clear();
    if (!mounted) return;
    setState(() => _isSaving = false);

    if (savedDirectly) {
      _notifyBridge('notifyMemorySaved');
      setState(() => _showSavedBanner = true);
      await _setBubbleMode();
      _savedTimer?.cancel();
      _savedTimer = Timer(const Duration(milliseconds: 1400), () {
        if (mounted) {
          setState(() => _showSavedBanner = false);
          _scheduleDim();
        }
      });
    } else {
      // Zero-loss fallback: hand the typed note to the main app to save.
      await _launchAppCapture('text', noteText: text);
    }
  }

  void _resetLocalStateToBubble() {
    _recallGeneration++;
    _noteFocus.unfocus();
    _noteController.clear();
    _recallFocus.unfocus();
    _recallController.clear();
    _recallMessages.clear();
    _isAskingRecall = false;
    _hasLoadedRecallHistory = false;
    _animController.value = 0;
    _mode = _OverlayMode.bubble;
    _isDimmed = false;
    _isSaving = false;
    _showSavedBanner = false;
    _savedBubbleX = 0;
    _savedBubbleY = 0;
  }

  Future<void> _hideBubble() async {
    _notifyBridge('notifyBubbleClosed');
    // Reset before closing because flutter_overlay_window keeps the overlay
    // Dart engine alive in FlutterEngineCache across hide/show cycles.
    if (mounted) {
      setState(_resetLocalStateToBubble);
    }
    try {
      await FlutterOverlayWindow.closeOverlay();
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: LayoutBuilder(
        builder: (context, constraints) {
          // Safety guard: while the window is smaller than the active panel
          // (either during a 1-frame async resize or if the cached engine was
          // reopened with stale state after an external close), render the
          // resting bubble visually without mutating `_mode`.
          final tooSmallForMenu =
              constraints.maxWidth < 186 || constraints.maxHeight < 260;
          final tooSmallForNote =
              constraints.maxWidth < 276 || constraints.maxHeight < 190;
          final tooSmallForRecall =
              constraints.maxWidth < 290 || constraints.maxHeight < 280;
          final effectiveMode = switch (_mode) {
            _OverlayMode.menu when tooSmallForMenu => _OverlayMode.bubble,
            _OverlayMode.quickNote when tooSmallForNote => _OverlayMode.bubble,
            _OverlayMode.recall when tooSmallForRecall => _OverlayMode.bubble,
            _ => _mode,
          };

          return Align(
            alignment: Alignment.center,
            child: switch (effectiveMode) {
              _OverlayMode.bubble => _buildRestingBubble(),
              _OverlayMode.menu => _buildMenu(),
              _OverlayMode.quickNote => _buildQuickNoteComposer(),
              _OverlayMode.recall => _buildMiniRecallPopup(),
            },
          );
        },
      ),
    );
  }

  Widget _buildRestingBubble() {
    return GestureDetector(
      onTap: () {
        _wakeBubble();
        _openMenu();
      },
      onLongPress: () {
        _wakeBubble();
        _launchAppCapture('voice_assistant');
      },
      onPanStart: (_) => _wakeBubble(),
      child: AnimatedOpacity(
        duration: const Duration(milliseconds: 240),
        opacity: _isDimmed ? 0.55 : 1.0,
        child: Container(
          width: _bubbleSize,
          height: _bubbleSize,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: AppTheme.surfaceContainerLowest,
            border: Border.all(
              color: _showSavedBanner
                  ? AppTheme.secondary
                  : AppTheme.primary.withValues(alpha: 0.22),
              width: _showSavedBanner ? 2.2 : 1.4,
            ),
            boxShadow: [
              BoxShadow(
                color: AppTheme.primary.withValues(alpha: 0.22),
                blurRadius: 12,
                offset: const Offset(0, 3),
              ),
            ],
          ),
          alignment: Alignment.center,
          child: _showSavedBanner
              ? const Icon(
                  Icons.check_rounded,
                  color: AppTheme.secondary,
                  size: 26,
                )
              : ClipOval(
                  child: Image.asset(
                    'assets/images/logo.png',
                    width: _bubbleSize - 14,
                    height: _bubbleSize - 14,
                    fit: BoxFit.contain,
                  ),
                ),
        ),
      ),
    );
  }

  Widget _buildMenu() {
    return FadeTransition(
      opacity: _scaleAnim,
      child: ScaleTransition(
        scale: Tween<double>(begin: 0.88, end: 1.0).animate(_scaleAnim),
        child: Container(
          width: 178,
          padding: const EdgeInsets.all(8),
          decoration: BoxDecoration(
            color: AppTheme.surfaceContainerLowest.withValues(alpha: 0.97),
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: AppTheme.outlineVariant),
            boxShadow: [
              BoxShadow(
                color: AppTheme.primary.withValues(alpha: 0.18),
                blurRadius: 12,
                offset: const Offset(0, 4),
              ),
            ],
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              _menuRow(
                icon: Icons.edit_note_rounded,
                label: 'Note',
                color: AppTheme.typeText,
                onTap: _openQuickNote,
              ),
              _menuRow(
                icon: Icons.mic_rounded,
                label: 'Voice',
                color: AppTheme.typeVoice,
                onTap: () => _launchAppCapture('voice'),
              ),
              _menuRow(
                icon: Icons.image_outlined,
                label: 'Image',
                color: AppTheme.typePhoto,
                onTap: () => _launchAppCapture('image'),
              ),
              _menuRow(
                icon: Icons.auto_awesome_rounded,
                label: 'Recall',
                color: AppTheme.secondary,
                onTap: _openRecallChat,
              ),
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 4, horizontal: 6),
                child: Divider(height: 1, color: AppTheme.outlineVariant),
              ),
              Row(
                children: [
                  Expanded(
                    child: InkWell(
                      borderRadius: BorderRadius.circular(10),
                      onTap: _hideBubble,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 8,
                        ),
                        child: Text(
                          'Hide bubble',
                          style: GoogleFonts.newsreader(
                            fontSize: 13,
                            color: AppTheme.outline,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: 'Collapse',
                    visualDensity: VisualDensity.compact,
                    icon: const Icon(
                      Icons.close_rounded,
                      size: 18,
                      color: AppTheme.onSurfaceVariant,
                    ),
                    onPressed: _setBubbleMode,
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _menuRow({
    required IconData icon,
    required String label,
    required Color color,
    required VoidCallback onTap,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
        child: Row(
          children: [
            Container(
              width: 30,
              height: 30,
              decoration: BoxDecoration(
                color: color.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(9),
              ),
              child: Icon(icon, size: 17, color: color),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: GoogleFonts.newsreader(
                  fontSize: 15,
                  fontWeight: FontWeight.w600,
                  color: AppTheme.onSurface,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildQuickNoteComposer() {
    return FadeTransition(
      opacity: _scaleAnim,
      child: Container(
        width: 270,
        padding: const EdgeInsets.fromLTRB(14, 10, 10, 12),
        decoration: BoxDecoration(
          color: AppTheme.surfaceContainerLowest,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: AppTheme.outlineVariant),
          boxShadow: [
            BoxShadow(
              color: AppTheme.primary.withValues(alpha: 0.20),
              blurRadius: 12,
              offset: const Offset(0, 4),
            ),
          ],
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Text(
                  'Quick note',
                  style: GoogleFonts.newsreader(
                    fontSize: 16,
                    fontWeight: FontWeight.w600,
                    color: AppTheme.primary,
                  ),
                ),
                const Spacer(),
                IconButton(
                  tooltip: 'Open in full editor',
                  visualDensity: VisualDensity.compact,
                  constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
                  icon: const Icon(
                    Icons.open_in_full_rounded,
                    size: 16,
                    color: AppTheme.onSurfaceVariant,
                  ),
                  onPressed: () {
                    final draft = _noteController.text.trim();
                    _noteController.clear();
                    _launchAppCapture('text', noteText: draft);
                  },
                ),
                IconButton(
                  tooltip: 'Cancel',
                  visualDensity: VisualDensity.compact,
                  constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
                  icon: const Icon(
                    Icons.close_rounded,
                    size: 18,
                    color: AppTheme.onSurfaceVariant,
                  ),
                  onPressed: _setBubbleMode,
                ),
              ],
            ),
            const SizedBox(height: 6),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              decoration: BoxDecoration(
                color: AppTheme.surfaceContainerLow,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: AppTheme.outlineVariant),
              ),
              child: TextField(
                controller: _noteController,
                focusNode: _noteFocus,
                maxLines: 3,
                minLines: 2,
                textInputAction: TextInputAction.newline,
                style: GoogleFonts.newsreader(
                  fontSize: 14.5,
                  color: AppTheme.onSurface,
                  height: 1.4,
                ),
                decoration: InputDecoration(
                  hintText: 'Jot something down…',
                  hintStyle: GoogleFonts.newsreader(
                    fontSize: 14.5,
                    color: AppTheme.outline,
                  ),
                  border: InputBorder.none,
                  enabledBorder: InputBorder.none,
                  focusedBorder: InputBorder.none,
                  filled: false,
                  isDense: true,
                  contentPadding: const EdgeInsets.symmetric(vertical: 6),
                ),
              ),
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                TextButton(
                  onPressed: _openMenu,
                  style: TextButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                  ),
                  child: const Text('Back'),
                ),
                const Spacer(),
                ElevatedButton(
                  onPressed: _isSaving ? null : _saveQuickNote,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppTheme.secondary,
                    foregroundColor: Colors.white,
                    elevation: 0,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 18,
                      vertical: 8,
                    ),
                    minimumSize: Size.zero,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ),
                  child: Text(
                    _isSaving ? 'Saving…' : 'Save',
                    style: GoogleFonts.newsreader(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildMiniRecallPopup() {
    return FadeTransition(
      opacity: _scaleAnim,
      child: Container(
        width: 296,
        height: 376,
        padding: const EdgeInsets.fromLTRB(12, 8, 8, 10),
        decoration: BoxDecoration(
          color: AppTheme.surfaceContainerLowest,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: AppTheme.outlineVariant),
          boxShadow: [
            BoxShadow(
              color: AppTheme.primary.withValues(alpha: 0.20),
              blurRadius: 12,
              offset: const Offset(0, 4),
            ),
          ],
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                const Icon(
                  Icons.auto_awesome_rounded,
                  size: 16,
                  color: AppTheme.secondary,
                ),
                const SizedBox(width: 6),
                Text(
                  'Recall',
                  style: GoogleFonts.newsreader(
                    fontSize: 16,
                    fontWeight: FontWeight.w600,
                    color: AppTheme.primary,
                  ),
                ),
                const Spacer(),
                IconButton(
                  tooltip: 'Open in full Recall',
                  visualDensity: VisualDensity.compact,
                  constraints: const BoxConstraints(minWidth: 30, minHeight: 30),
                  icon: const Icon(
                    Icons.open_in_full_rounded,
                    size: 16,
                    color: AppTheme.onSurfaceVariant,
                  ),
                  onPressed: _expandRecallToApp,
                ),
                IconButton(
                  tooltip: 'Close',
                  visualDensity: VisualDensity.compact,
                  constraints: const BoxConstraints(minWidth: 30, minHeight: 30),
                  icon: const Icon(
                    Icons.close_rounded,
                    size: 18,
                    color: AppTheme.onSurfaceVariant,
                  ),
                  onPressed: _setBubbleMode,
                ),
              ],
            ),
            const Divider(height: 1, color: AppTheme.outlineVariant),
            const SizedBox(height: 6),
            Expanded(
              child: _recallMessages.isEmpty && !_isAskingRecall
                  ? Center(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 12),
                        child: Text(
                          'Ask anything saved in your Memory Box and get an instant answer here.',
                          textAlign: TextAlign.center,
                          style: GoogleFonts.newsreader(
                            fontSize: 13.5,
                            color: AppTheme.outline,
                            height: 1.4,
                          ),
                        ),
                      ),
                    )
                  : ListView.builder(
                      controller: _recallScrollController,
                      padding: const EdgeInsets.only(right: 4, bottom: 4),
                      itemCount:
                          _recallMessages.length + (_isAskingRecall ? 1 : 0),
                      itemBuilder: (context, index) {
                        if (index == _recallMessages.length) {
                          return Padding(
                            padding: const EdgeInsets.symmetric(vertical: 8),
                            child: Row(
                              children: [
                                const SizedBox(
                                  width: 14,
                                  height: 14,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                    color: AppTheme.secondary,
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Text(
                                  'Searching memories…',
                                  style: GoogleFonts.newsreader(
                                    fontSize: 13,
                                    color: AppTheme.onSurfaceVariant,
                                  ),
                                ),
                              ],
                            ),
                          );
                        }
                        return _buildRecallMessageBubble(
                          _recallMessages[index],
                        );
                      },
                    ),
            ),
            const SizedBox(height: 6),
            Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                TextButton(
                  onPressed: _openMenu,
                  style: TextButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                    minimumSize: const Size(0, 34),
                    padding: const EdgeInsets.symmetric(horizontal: 6),
                  ),
                  child: const Text('Back'),
                ),
                const SizedBox(width: 4),
                Expanded(
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 2,
                    ),
                    decoration: BoxDecoration(
                      color: AppTheme.surfaceContainerLow,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: AppTheme.outlineVariant),
                    ),
                    child: TextField(
                      controller: _recallController,
                      focusNode: _recallFocus,
                      maxLines: 2,
                      minLines: 1,
                      keyboardType: TextInputType.text,
                      textInputAction: TextInputAction.send,
                      onSubmitted: (_) => _submitRecallQuery(),
                      style: GoogleFonts.newsreader(
                        fontSize: 13.5,
                        color: AppTheme.onSurface,
                        height: 1.35,
                      ),
                      decoration: InputDecoration(
                        hintText: 'Ask your memories…',
                        hintStyle: GoogleFonts.newsreader(
                          fontSize: 13.5,
                          color: AppTheme.outline,
                        ),
                        border: InputBorder.none,
                        enabledBorder: InputBorder.none,
                        focusedBorder: InputBorder.none,
                        filled: false,
                        isDense: true,
                        contentPadding: const EdgeInsets.symmetric(vertical: 7),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 6),
                SizedBox(
                  width: 34,
                  height: 34,
                  child: IconButton(
                    tooltip: 'Send',
                    padding: EdgeInsets.zero,
                    style: IconButton.styleFrom(
                      backgroundColor: AppTheme.secondary,
                      foregroundColor: Colors.white,
                      disabledBackgroundColor:
                          AppTheme.secondary.withValues(alpha: 0.4),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10),
                      ),
                    ),
                    onPressed: _isAskingRecall ? null : _submitRecallQuery,
                    icon: const Icon(Icons.arrow_upward_rounded, size: 18),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildRecallMessageBubble(_MiniRecallMessage message) {
    if (message.isUser) {
      return Align(
        alignment: Alignment.centerRight,
        child: Container(
          margin: const EdgeInsets.only(top: 6, bottom: 4, left: 28),
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
          decoration: BoxDecoration(
            color: AppTheme.primary,
            borderRadius: BorderRadius.circular(12),
          ),
          child: Text(
            message.text,
            style: GoogleFonts.newsreader(
              fontSize: 13,
              color: Colors.white,
              height: 1.35,
            ),
          ),
        ),
      );
    }

    return Container(
      margin: const EdgeInsets.only(top: 4, bottom: 6, right: 8),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: message.isError
            ? AppTheme.error.withValues(alpha: 0.08)
            : AppTheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: message.isError
              ? AppTheme.error.withValues(alpha: 0.3)
              : AppTheme.outlineVariant,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          MarkdownBody(
            data: message.text,
            selectable: true,
            onTapLink: (_, href, __) {
              if (href != null && href.isNotEmpty) {
                _openUrlFromOverlay(href);
              }
            },
            styleSheet: MarkdownStyleSheet(
              p: GoogleFonts.newsreader(
                fontSize: 13,
                color: message.isError ? AppTheme.error : AppTheme.onSurface,
                height: 1.4,
              ),
              strong: GoogleFonts.newsreader(
                fontSize: 13,
                fontWeight: FontWeight.w700,
                color: AppTheme.primary,
              ),
              listBullet: GoogleFonts.newsreader(
                fontSize: 13,
                color: AppTheme.secondary,
              ),
              a: GoogleFonts.newsreader(
                fontSize: 13,
                color: AppTheme.secondary,
                decoration: TextDecoration.underline,
              ),
              blockSpacing: 6,
            ),
          ),
          if (message.sources.isNotEmpty) ...[
            const SizedBox(height: 8),
            Wrap(
              spacing: 6,
              runSpacing: 5,
              children: message.sources.map((memory) {
                return InkWell(
                  borderRadius: BorderRadius.circular(8),
                  onTap: () => _openMemoryFromOverlay(memory.id),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 7,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: AppTheme.surfaceContainerLowest,
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: AppTheme.outlineVariant),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          AppTheme.getMemoryTypeIcon(memory.type.name),
                          size: 12,
                          color: AppTheme.secondary,
                        ),
                        const SizedBox(width: 4),
                        ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 160),
                          child: Text(
                            memory.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: GoogleFonts.newsreader(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w600,
                              color: AppTheme.primary,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              }).toList(),
            ),
          ],
          if (!message.isError) ...[
            const SizedBox(height: 4),
            Align(
              alignment: Alignment.centerRight,
              child: InkWell(
                borderRadius: BorderRadius.circular(6),
                onTap: () {
                  Clipboard.setData(ClipboardData(text: message.text));
                },
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 6,
                    vertical: 2,
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(
                        Icons.copy_rounded,
                        size: 12,
                        color: AppTheme.outline,
                      ),
                      const SizedBox(width: 3),
                      Text(
                        'Copy',
                        style: GoogleFonts.newsreader(
                          fontSize: 11,
                          color: AppTheme.outline,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}
