import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/intl.dart';
import '../models/memory.dart';
import '../utils/knowledge_graph_layout.dart';
import '../utils/smart_collections.dart';
import 'memory_list_sheet.dart';

class _Star {
  final double nx; // normalized 0..1
  final double ny; // normalized 0..1
  final double size;
  final double alpha;
  final int layer; // 0 = far, 1 = mid, 2 = near
  final Color color;
  final double twinklePhase;
  final double twinkleSpeed;

  const _Star({
    required this.nx,
    required this.ny,
    required this.size,
    required this.alpha,
    required this.layer,
    required this.color,
    required this.twinklePhase,
    required this.twinkleSpeed,
  });
}

class _DustSpeck {
  final double nx;
  final double ny;
  final double size;
  final double alpha;
  final double speedX;
  final double speedY;
  final double parallax;

  const _DustSpeck({
    required this.nx,
    required this.ny,
    required this.size,
    required this.alpha,
    required this.speedX,
    required this.speedY,
    required this.parallax,
  });
}

class _ProjectedNode {
  final int index;
  final GraphNode node;
  final Offset screen;
  final double depthZ; // camera-space Z (larger = farther)
  final double scale;
  final double radius; // projected screen radius
  final double depthFog; // 0.25 (far) .. 1.0 (near)
  final double visibility; // 0.14..1.0 after selection & filter dimming

  const _ProjectedNode({
    required this.index,
    required this.node,
    required this.screen,
    required this.depthZ,
    required this.scale,
    required this.radius,
    required this.depthFog,
    required this.visibility,
  });
}

class CollectionsKnowledgeGraph extends StatefulWidget {
  final List<SmartCollection> collections;
  final ValueChanged<SmartCollection> onOpenCollection;
  final ValueChanged<Memory> onOpenMemory;
  final Future<void> Function(SmartCollection collection, String status)
      onSetStatus;
  final Future<void> Function(SmartCollection collection) onRename;
  final VoidCallback onSwitchToList;
  final VoidCallback onToggleDismissed;
  final bool showDismissed;
  final int totalMemoriesCount;

  const CollectionsKnowledgeGraph({
    super.key,
    required this.collections,
    required this.onOpenCollection,
    required this.onOpenMemory,
    required this.onSetStatus,
    required this.onRename,
    required this.onSwitchToList,
    required this.onToggleDismissed,
    required this.showDismissed,
    required this.totalMemoriesCount,
  });

  @override
  State<CollectionsKnowledgeGraph> createState() =>
      _CollectionsKnowledgeGraphState();
}

class _CollectionsKnowledgeGraphState extends State<CollectionsKnowledgeGraph>
    with SingleTickerProviderStateMixin {
  late final Ticker _ticker;
  late KnowledgeGraphData _graph;
  late final List<_Star> _stars;
  late final List<_DustSpeck> _dust;

  // Camera state
  double _yaw = 0.35;
  double _pitch = 0.22;
  double _distance = 900.0;
  double _fitDistance = 620.0;
  Vec3 _target = Vec3.zero;
  Offset _panOffset = Offset.zero;

  // Smooth easing targets (non-null while animating toward a destination)
  double? _goalDistance;
  Vec3? _goalTarget;
  Offset? _goalPan;
  double? _goalYaw;
  double? _goalPitch;

  // Opening 1.5s fly-in animation
  bool _flyingIn = false;
  double _flyInElapsed = 0.0;
  double _flyInStartDist = 1400.0;
  static const double _flyInDuration = 1.5;

  // Motion & auto-orbit (~1 full turn per 150s = 2.5 min)
  bool _userPaused = false;
  bool _touchPaused = false;
  Timer? _idleResumeTimer;
  double _timeSeconds = 0.0;
  Duration? _lastElapsed;
  bool _reduceMotion = false;
  bool _didInitCamera = false;

  // Interaction
  double _scaleStartDistance = 620.0;
  Offset _lastFocalPoint = Offset.zero;
  String? _selectedNodeId;
  Set<String> _selectedNeighbors = const {};
  String? _activeFilter; // null = All; else 'location'|'tag'|'topic'|'voice'|'screenshot'|'photo'|'text'
  List<_ProjectedNode> _lastProjected = const [];
  Size _viewportSize = Size.zero;

  // Adaptive quality tracking for smooth 60fps
  double _avgFrameMs = 12.0;
  bool _reducedEffects = false;

  // Paints / repaint notifier (avoids full widget tree rebuild on every frame!)
  final ValueNotifier<int> _frameNotifier = ValueNotifier<int>(0);

  @override
  void initState() {
    super.initState();
    _stars = _generateStarfield();
    _dust = _generateDust();
    _graph = KnowledgeGraphLayout.build(widget.collections);
    _ticker = createTicker(_onTick)..start();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _reduceMotion = MediaQuery.disableAnimationsOf(context);
  }

  @override
  void didUpdateWidget(covariant CollectionsKnowledgeGraph oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.collections != widget.collections) {
      final prevSelected = _selectedNodeId;
      _graph = KnowledgeGraphLayout.build(widget.collections);
      if (prevSelected != null && _graph.indexById.containsKey(prevSelected)) {
        _selectedNodeId = prevSelected;
        _selectedNeighbors = _graph.neighborsOf(prevSelected);
      } else {
        _selectedNodeId = null;
        _selectedNeighbors = const {};
      }
      if (!_viewportSize.isEmpty) {
        _recomputeFitDistance(_viewportSize);
      }
      _frameNotifier.value++;
    }
  }

  @override
  void dispose() {
    _idleResumeTimer?.cancel();
    _ticker.dispose();
    _frameNotifier.dispose();
    super.dispose();
  }

  List<_Star> _generateStarfield() {
    final rng = math.Random(42);
    const palette = [
      Color(0xFFFFFFFF),
      Color(0xFFDCE7FF),
      Color(0xFFE9DDFF),
      Color(0xFFCFFAFE),
    ];
    final stars = <_Star>[];
    // Fewer, smaller stars in 3 sizes; only ~8 stand out as brighter accents.
    for (var i = 0; i < 118; i++) {
      final layer = i < 72 ? 0 : (i < 104 ? 1 : 2);
      final isBright = i >= 110;
      final size = layer == 0
          ? 0.45 + rng.nextDouble() * 0.25
          : (layer == 1
              ? 0.72 + rng.nextDouble() * 0.32
              : (isBright ? 1.3 + rng.nextDouble() * 0.3 : 1.0 + rng.nextDouble() * 0.25));
      final alpha = isBright
          ? 0.58 + rng.nextDouble() * 0.22
          : (layer == 0
              ? 0.10 + rng.nextDouble() * 0.14
              : (layer == 1
                  ? 0.16 + rng.nextDouble() * 0.16
                  : 0.24 + rng.nextDouble() * 0.18));
      stars.add(
        _Star(
          nx: rng.nextDouble(),
          ny: rng.nextDouble(),
          size: size,
          alpha: alpha,
          layer: layer,
          color: palette[rng.nextInt(palette.length)],
          twinklePhase: rng.nextDouble() * math.pi * 2,
          twinkleSpeed: 0.25 + rng.nextDouble() * 0.45,
        ),
      );
    }
    return stars;
  }

  List<_DustSpeck> _generateDust() {
    final rng = math.Random(99);
    return List.generate(18, (i) {
      return _DustSpeck(
        nx: rng.nextDouble(),
        ny: rng.nextDouble(),
        size: 1.0 + rng.nextDouble() * 1.4,
        alpha: 0.045 + rng.nextDouble() * 0.055,
        speedX: (rng.nextDouble() - 0.5) * 0.012,
        speedY: -0.004 - rng.nextDouble() * 0.009,
        parallax: 0.75 + rng.nextDouble() * 0.45,
      );
    });
  }

  void _recomputeFitDistance(Size size) {
    final padding = MediaQuery.paddingOf(context);
    // Size camera so the graph fills ~85% of the screen width after fit-to-view.
    final usableW = math.max(120.0, size.width * 0.85);
    final usableH =
        math.max(180.0, size.height - padding.top - padding.bottom - 180.0);
    final focal = math.min(size.width, size.height) * 1.18;
    final radius = _graph.boundingRadius;
    final fitByW = (radius * 2 * focal) / usableW + radius * 0.35;
    final fitByH = (radius * 2 * focal) / usableH + radius * 0.35;
    _fitDistance = math.max(fitByW, fitByH).clamp(280.0, 2200.0);
  }

  void _initCameraIfNeeded(Size size) {
    if (_didInitCamera || size.isEmpty) return;
    _didInitCamera = true;
    _viewportSize = size;
    _recomputeFitDistance(size);

    if (_reduceMotion) {
      _distance = _fitDistance;
      _flyingIn = false;
    } else {
      _flyInStartDist = _fitDistance * 2.25;
      _distance = _flyInStartDist;
      _flyInElapsed = 0.0;
      _flyingIn = true;
    }
  }

  bool get _autoMotionActive =>
      !_reduceMotion && !_userPaused && !_touchPaused && _selectedNodeId == null;

  void _pauseForTouch() {
    _touchPaused = true;
    _idleResumeTimer?.cancel();
    _idleResumeTimer = Timer(const Duration(seconds: 4), () {
      if (!mounted) return;
      _touchPaused = false;
    });
  }

  void _onTick(Duration elapsed) {
    final last = _lastElapsed;
    _lastElapsed = elapsed;
    if (last == null) return;

    final rawDtMs = (elapsed - last).inMicroseconds / 1000.0;
    final dt = (rawDtMs / 1000.0).clamp(0.0, 0.05);

    // Track rolling frame time for adaptive quality.
    if (rawDtMs > 0 && rawDtMs < 120) {
      _avgFrameMs = _avgFrameMs * 0.92 + rawDtMs * 0.08;
      if (!_reducedEffects && _avgFrameMs > 22.0) {
        _reducedEffects = true;
      } else if (_reducedEffects && _avgFrameMs < 13.0) {
        _reducedEffects = false;
      }
    }

    var dirty = false;

    if (_flyingIn) {
      _flyInElapsed += dt;
      final t = (_flyInElapsed / _flyInDuration).clamp(0.0, 1.0);
      final eased = Curves.easeOutCubic.transform(t);
      _distance = ui.lerpDouble(_flyInStartDist, _fitDistance, eased)!;
      _yaw += (2 * math.pi / 150.0) * dt * 1.4;
      dirty = true;
      if (t >= 1.0) {
        _flyingIn = false;
      }
    }

    if (_autoMotionActive) {
      _timeSeconds += dt;
      // Slow orbit: 1 full turn every 150 seconds (~2.5 minutes).
      _yaw += (2 * math.pi / 150.0) * dt;
      dirty = true;
    } else if (!_reduceMotion && _selectedNodeId != null) {
      // Keep ambient pulse dots traveling along the selected node's links.
      _timeSeconds += dt;
      dirty = true;
    }

    // Smooth camera easing on select / reset / zoom buttons / fit-to-view.
    final easeFactor = _reduceMotion ? 1.0 : (1.0 - math.exp(-dt * 7.0));
    if (_goalDistance != null) {
      final diff = _goalDistance! - _distance;
      if (diff.abs() < 0.5) {
        _distance = _goalDistance!;
        _goalDistance = null;
      } else {
        _distance += diff * easeFactor;
      }
      dirty = true;
    }
    if (_goalTarget != null) {
      final diff = _goalTarget! - _target;
      if (diff.length < 0.4) {
        _target = _goalTarget!;
        _goalTarget = null;
      } else {
        _target = Vec3.lerp(_target, _goalTarget!, easeFactor);
      }
      dirty = true;
    }
    if (_goalPan != null) {
      final diff = _goalPan! - _panOffset;
      if (diff.distance < 0.4) {
        _panOffset = _goalPan!;
        _goalPan = null;
      } else {
        _panOffset = Offset.lerp(_panOffset, _goalPan!, easeFactor)!;
      }
      dirty = true;
    }
    if (_goalYaw != null) {
      final diff = _goalYaw! - _yaw;
      if (diff.abs() < 0.002) {
        _yaw = _goalYaw!;
        _goalYaw = null;
      } else {
        _yaw += diff * easeFactor;
      }
      dirty = true;
    }
    if (_goalPitch != null) {
      final diff = _goalPitch! - _pitch;
      if (diff.abs() < 0.002) {
        _pitch = _goalPitch!;
        _goalPitch = null;
      } else {
        _pitch += diff * easeFactor;
      }
      dirty = true;
    }

    if (dirty) {
      _frameNotifier.value++;
    }
  }

  void _selectNode(GraphNode node) {
    HapticFeedback.lightImpact();
    if (_selectedNodeId == node.id) {
      _resetView(clearSelection: true);
      return;
    }
    setState(() {
      _selectedNodeId = node.id;
      _selectedNeighbors = _graph.neighborsOf(node.id);
    });
    _flyingIn = false;
    _pauseForTouch();
    _goalTarget = node.position;
    _goalPan = const Offset(0, -34); // keep focused node comfortably above bottom card
    final zoomInTarget = node.kind == GraphNodeKind.collection
        ? (_fitDistance * 0.56).clamp(240.0, 560.0)
        : (_fitDistance * 0.44).clamp(200.0, 440.0);
    _goalDistance = math.min(_distance, zoomInTarget);
    _frameNotifier.value++;
  }

  void _resetView({bool clearSelection = false}) {
    _flyingIn = false;
    if (clearSelection && _selectedNodeId != null) {
      setState(() {
        _selectedNodeId = null;
        _selectedNeighbors = const {};
      });
    }
    _goalTarget = Vec3.zero;
    _goalPan = Offset.zero;
    _goalDistance = _fitDistance;
    _frameNotifier.value++;
  }

  void _zoomBy(double factor) {
    _flyingIn = false;
    _pauseForTouch();
    final base = _goalDistance ?? _distance;
    _goalDistance = (base * factor).clamp(150.0, _fitDistance * 2.6);
    _frameNotifier.value++;
  }

  void _handleScaleStart(ScaleStartDetails details) {
    _flyingIn = false;
    _goalDistance = null;
    _goalTarget = null;
    _goalPan = null;
    _goalYaw = null;
    _goalPitch = null;
    _scaleStartDistance = _distance;
    _lastFocalPoint = details.localFocalPoint;
    _pauseForTouch();
  }

  void _handleScaleUpdate(ScaleUpdateDetails details) {
    _pauseForTouch();
    final delta = details.localFocalPoint - _lastFocalPoint;
    _lastFocalPoint = details.localFocalPoint;

    if (details.pointerCount >= 2) {
      // Pinch zoom + two-finger pan
      _distance = (_scaleStartDistance / details.scale)
          .clamp(150.0, _fitDistance * 2.8);
      _panOffset = Offset(
        (_panOffset.dx + delta.dx).clamp(-380.0, 380.0),
        (_panOffset.dy + delta.dy).clamp(-380.0, 380.0),
      );
    } else {
      // One-finger orbit rotation
      _yaw -= delta.dx * 0.0072;
      _pitch = (_pitch + delta.dy * 0.006).clamp(-1.32, 1.32);
    }
    _frameNotifier.value++;
  }

  void _handleTapUp(TapUpDetails details) {
    final tapPos = details.localPosition;
    // Hit-test frontmost first (projected list is sorted back-to-front).
    _ProjectedNode? best;
    var bestScore = double.infinity;
    for (final p in _lastProjected.reversed) {
      if (p.visibility < 0.2) continue;
      final hitRadius = math.max(22.0, p.radius + 11.0);
      final dist = (tapPos - p.screen).distance;
      if (dist <= hitRadius && dist < bestScore) {
        bestScore = dist;
        best = p;
      }
    }

    if (best != null) {
      _selectNode(best.node);
    } else if (_selectedNodeId != null) {
      _resetView(clearSelection: true);
    }
  }

  GraphNode? get _selectedNode {
    final id = _selectedNodeId;
    if (id == null) return null;
    final idx = _graph.indexById[id];
    if (idx == null || idx >= _graph.nodes.length) return null;
    return _graph.nodes[idx];
  }

  List<(String key, String label, Color color)> _availableFilters() {
    final present = _graph.nodes.map((n) => n.filterKey).toSet();
    return [
      if (present.contains('location'))
        ('location', 'Place', GraphSpacePalette.place),
      if (present.contains('tag')) ('tag', 'Tag', GraphSpacePalette.tag),
      if (present.contains('topic'))
        ('topic', 'Topic', GraphSpacePalette.topic),
      if (present.contains('voice'))
        ('voice', 'Voice', GraphSpacePalette.voice),
      if (present.contains('screenshot'))
        ('screenshot', 'Screenshot', GraphSpacePalette.screenshot),
      if (present.contains('photo'))
        ('photo', 'Photo', GraphSpacePalette.photo),
      if (present.contains('text')) ('text', 'Note', GraphSpacePalette.note),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final padding = MediaQuery.paddingOf(context);
    final selectedNode = _selectedNode;
    final filters = _availableFilters();
    final clusterCount = widget.collections.length;
    final memCount = widget.totalMemoriesCount;
    final subtitleText =
        '$clusterCount ${clusterCount == 1 ? 'cluster' : 'clusters'}, '
        '$memCount ${memCount == 1 ? 'memory' : 'memories'}';
    final bottomControlsOffset =
        padding.bottom + (selectedNode == null ? 16.0 : 186.0);

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: const SystemUiOverlayStyle(
        statusBarColor: Colors.transparent,
        statusBarIconBrightness: Brightness.light,
        statusBarBrightness: Brightness.dark,
        systemNavigationBarColor: Colors.transparent,
        systemNavigationBarIconBrightness: Brightness.light,
      ),
      child: ColoredBox(
        color: GraphSpacePalette.bgBottom,
        child: LayoutBuilder(
          builder: (context, constraints) {
            final size = Size(constraints.maxWidth, constraints.maxHeight);
            if (size != _viewportSize) {
              _viewportSize = size;
              if (!_didInitCamera) {
                _initCameraIfNeeded(size);
              } else {
                _recomputeFitDistance(size);
              }
            }

            return Stack(
              fit: StackFit.expand,
              children: [
                // Full-screen interactive 3D space canvas
                GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onScaleStart: _handleScaleStart,
                  onScaleUpdate: _handleScaleUpdate,
                  onTapUp: _handleTapUp,
                  child: CustomPaint(
                    isComplex: true,
                    willChange: true,
                    painter: _SpaceGraph3DPainter(
                      repaint: _frameNotifier,
                      graph: _graph,
                      stars: _stars,
                      dust: _dust,
                      readState: () => (
                        yaw: _yaw,
                        pitch: _pitch,
                        distance: _distance,
                        fitDistance: _fitDistance,
                        target: _target,
                        panOffset: _panOffset,
                        timeSeconds: _timeSeconds,
                        selectedId: _selectedNodeId,
                        selectedNeighbors: _selectedNeighbors,
                        activeFilter: _activeFilter,
                        reducedEffects: _reducedEffects,
                        reduceMotion: _reduceMotion,
                        topInset: padding.top + 114.0,
                        bottomInset: padding.bottom +
                            (selectedNode == null ? 24.0 : 178.0),
                      ),
                      onProjected: (list) => _lastProjected = list,
                    ),
                  ),
                ),

                // Empty state message
                if (_graph.isEmpty)
                  Center(
                    child: Padding(
                      padding: const EdgeInsets.all(32),
                      child: Text(
                        'Save 2 or more memories sharing a place, tag, or topic to see your 3D constellation.',
                        textAlign: TextAlign.center,
                        style: GoogleFonts.newsreader(
                          fontSize: 14.5,
                          height: 1.5,
                          color: Colors.white.withValues(alpha: 0.72),
                        ),
                      ),
                    ),
                  ),

                // Translucent top overlay: bar + toggle + color-coded filter chips
                Positioned(
                  top: 0,
                  left: 0,
                  right: 0,
                  child: Container(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [
                          GraphSpacePalette.bgTop.withValues(alpha: 0.90),
                          GraphSpacePalette.bgTop.withValues(alpha: 0.56),
                          GraphSpacePalette.bgTop.withValues(alpha: 0.0),
                        ],
                      ),
                    ),
                    padding: EdgeInsets.fromLTRB(
                      4,
                      padding.top + 4,
                      8,
                      16,
                    ),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            IconButton(
                              tooltip: 'Back',
                              icon: const Icon(
                                Icons.arrow_back_rounded,
                                color: Colors.white,
                              ),
                              onPressed: () => Navigator.of(context).maybePop(),
                            ),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Text(
                                    'Smart Collections',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: GoogleFonts.newsreader(
                                      fontSize: 17.5,
                                      fontWeight: FontWeight.w700,
                                      letterSpacing: -0.2,
                                      color: Colors.white,
                                    ),
                                  ),
                                  Text(
                                    subtitleText,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: GoogleFonts.newsreader(
                                      fontSize: 12,
                                      color:
                                          Colors.white.withValues(alpha: 0.68),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            _buildModeSwitch(),
                          ],
                        ),
                        const SizedBox(height: 8),
                        // Color-coded filter chips with right-edge scroll fade
                        ShaderMask(
                          blendMode: BlendMode.dstIn,
                          shaderCallback: (bounds) => const LinearGradient(
                            begin: Alignment.centerLeft,
                            end: Alignment.centerRight,
                            colors: [
                              Colors.white,
                              Colors.white,
                              Colors.transparent,
                            ],
                            stops: [0.0, 0.86, 1.0],
                          ).createShader(bounds),
                          child: SingleChildScrollView(
                            scrollDirection: Axis.horizontal,
                            padding: const EdgeInsets.only(left: 12, right: 28),
                            child: Row(
                              children: [
                                _buildFilterChip(
                                  label: 'All',
                                  color: Colors.white,
                                  selected: _activeFilter == null,
                                  onTap: () => setState(() {
                                    _activeFilter = null;
                                    _frameNotifier.value++;
                                  }),
                                ),
                                ...filters.map(
                                  (f) => _buildFilterChip(
                                    label: f.$2,
                                    color: f.$3,
                                    selected: _activeFilter == f.$1,
                                    onTap: () => setState(() {
                                      _activeFilter =
                                          _activeFilter == f.$1 ? null : f.$1;
                                      _frameNotifier.value++;
                                    }),
                                  ),
                                ),
                                _buildDismissedChip(),
                              ],
                            ),
                          ),
                        ),
                        if (_graph.isTruncated) ...[
                          const SizedBox(height: 6),
                          Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 14),
                            child: Text(
                              'Showing 200 of ${_graph.totalMemoriesCount} memories',
                              style: GoogleFonts.newsreader(
                                fontSize: 11.5,
                                color: Colors.white.withValues(alpha: 0.56),
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),

                // Right-side floating controls (respects Android bottom nav inset)
                Positioned(
                  right: 12,
                  bottom: bottomControlsOffset,
                  child: Container(
                    decoration: BoxDecoration(
                      color: const Color(0xFF0E1330).withValues(alpha: 0.82),
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(
                        color: Colors.white.withValues(alpha: 0.14),
                      ),
                    ),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        _controlButton(
                          tooltip: _userPaused
                              ? 'Resume rotation'
                              : 'Pause rotation',
                          icon: _userPaused || _reduceMotion
                              ? Icons.play_arrow_rounded
                              : Icons.pause_rounded,
                          active: _userPaused,
                          onTap: () {
                            if (_reduceMotion) return;
                            setState(() => _userPaused = !_userPaused);
                            if (!_userPaused) {
                              _touchPaused = false;
                              _idleResumeTimer?.cancel();
                            }
                          },
                        ),
                        _controlDivider(),
                        _controlButton(
                          tooltip: 'Zoom in',
                          icon: Icons.add_rounded,
                          onTap: () => _zoomBy(0.76),
                        ),
                        _controlDivider(),
                        _controlButton(
                          tooltip: 'Zoom out',
                          icon: Icons.remove_rounded,
                          onTap: () => _zoomBy(1.3),
                        ),
                        _controlDivider(),
                        _controlButton(
                          tooltip: 'Fit to view',
                          icon: Icons.center_focus_strong_rounded,
                          onTap: () {
                            _pauseForTouch();
                            _resetView(clearSelection: false);
                          },
                        ),
                      ],
                    ),
                  ),
                ),

                // Bottom selected-node card (safe above Android nav buttons)
                if (selectedNode != null)
                  Positioned(
                    left: 12,
                    right: 12,
                    bottom: padding.bottom + 12,
                    child: AnimatedSwitcher(
                      duration: const Duration(milliseconds: 200),
                      child: _buildInspectorCard(selectedNode),
                    ),
                  ),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _buildModeSwitch() {
    return Container(
      padding: const EdgeInsets.all(2.5),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: Colors.white.withValues(alpha: 0.14)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          _switchTab(
            label: 'List',
            icon: Icons.view_agenda_outlined,
            selected: false,
            onTap: widget.onSwitchToList,
          ),
          _switchTab(
            label: 'Graph',
            icon: Icons.hub_outlined,
            selected: true,
            onTap: () {},
          ),
        ],
      ),
    );
  }

  Widget _switchTab({
    required String label,
    required IconData icon,
    required bool selected,
    required VoidCallback onTap,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(7),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
        decoration: BoxDecoration(
          color: selected
              ? GraphSpacePalette.brandAccent
              : Colors.transparent,
          borderRadius: BorderRadius.circular(7),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              icon,
              size: 14,
              color:
                  selected ? Colors.white : Colors.white.withValues(alpha: 0.72),
            ),
            const SizedBox(width: 4),
            Text(
              label,
              style: GoogleFonts.newsreader(
                fontSize: 12,
                fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                color: selected
                    ? Colors.white
                    : Colors.white.withValues(alpha: 0.76),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildDismissedChip() {
    final active = widget.showDismissed;
    return Padding(
      padding: const EdgeInsets.only(right: 8),
      child: InkWell(
        onTap: widget.onToggleDismissed,
        borderRadius: BorderRadius.circular(999),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 160),
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          decoration: BoxDecoration(
            color: active
                ? Colors.white.withValues(alpha: 0.16)
                : const Color(0xFF0E1330).withValues(alpha: 0.72),
            borderRadius: BorderRadius.circular(999),
            border: Border.all(
              color: active
                  ? Colors.white.withValues(alpha: 0.52)
                  : Colors.white.withValues(alpha: 0.16),
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                active
                    ? Icons.visibility_outlined
                    : Icons.visibility_off_outlined,
                size: 13,
                color: Colors.white.withValues(alpha: 0.8),
              ),
              const SizedBox(width: 5),
              Text(
                active ? 'Dismissed shown' : 'Show dismissed',
                style: GoogleFonts.newsreader(
                  fontSize: 12,
                  fontWeight: active ? FontWeight.w600 : FontWeight.w500,
                  color: Colors.white.withValues(alpha: active ? 0.96 : 0.72),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildFilterChip({
    required String label,
    required Color color,
    required bool selected,
    required VoidCallback onTap,
  }) {
    return Padding(
      padding: const EdgeInsets.only(right: 8),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(999),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 160),
          padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
          decoration: BoxDecoration(
            color: selected
                ? color.withValues(alpha: 0.24)
                : const Color(0xFF0E1330).withValues(alpha: 0.72),
            borderRadius: BorderRadius.circular(999),
            border: Border.all(
              color: selected
                  ? color.withValues(alpha: 0.92)
                  : Colors.white.withValues(alpha: 0.16),
              width: selected ? 1.3 : 1.0,
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 8,
                height: 8,
                decoration: BoxDecoration(
                  color: color,
                  shape: BoxShape.circle,
                  boxShadow: [
                    BoxShadow(
                      color: color.withValues(alpha: 0.65),
                      blurRadius: 6,
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 6),
              Text(
                label,
                style: GoogleFonts.newsreader(
                  fontSize: 12,
                  fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                  color: selected
                      ? Colors.white
                      : Colors.white.withValues(alpha: 0.78),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _controlButton({
    required String tooltip,
    required IconData icon,
    required VoidCallback onTap,
    bool active = false,
  }) {
    return IconButton(
      tooltip: tooltip,
      visualDensity: VisualDensity.compact,
      constraints: const BoxConstraints(minWidth: 40, minHeight: 40),
      icon: Icon(
        icon,
        size: 19,
        color: active
            ? GraphSpacePalette.brandAccent
            : Colors.white.withValues(alpha: 0.88),
      ),
      onPressed: onTap,
    );
  }

  Widget _controlDivider() {
    return SizedBox(
      width: 24,
      child: Divider(
        height: 1,
        color: Colors.white.withValues(alpha: 0.12),
      ),
    );
  }

  Widget _buildInspectorCard(GraphNode node) {
    final isCol = node.kind == GraphNodeKind.collection;
    final accent = node.color;

    String title;
    String meta;
    List<String> tags;
    Memory? thumbMemory;
    VoidCallback onOpen;

    if (isCol) {
      final c = node.collection!;
      title = c.title;
      final kindWord = c.kind == 'location'
          ? 'Place'
          : (c.kind == 'tag' ? 'Tag' : 'Topic');
      final statusWord = c.status == 'accepted'
          ? 'Saved'
          : (c.status == 'dismissed' ? 'Dismissed' : 'Suggested');
      meta =
          '$kindWord · ${c.count} ${c.count == 1 ? 'memory' : 'memories'} · $statusWord';
      tags = c.memories
          .expand((m) => m.tags)
          .map((t) => t.trim())
          .where((t) => t.isNotEmpty)
          .toSet()
          .take(3)
          .toList();
      thumbMemory = c.memories.cast<Memory?>().firstWhere(
            (m) =>
                m != null &&
                (m.type == MemoryType.photo ||
                    m.type == MemoryType.screenshot) &&
                m.mediaPaths.isNotEmpty,
            orElse: () => null,
          );
      onOpen = () => widget.onOpenCollection(c);
    } else {
      final m = node.memory!;
      title = node.label;
      final typeLabel = m.type == MemoryType.text
          ? 'Note'
          : (m.type == MemoryType.voice
              ? 'Voice'
              : (m.type == MemoryType.photo ? 'Photo' : 'Screenshot'));
      meta = '$typeLabel · ${DateFormat('MMM d, yyyy').format(m.createdAt)}';
      tags = m.tags.take(3).toList();
      thumbMemory =
          (m.type == MemoryType.photo || m.type == MemoryType.screenshot) &&
                  m.mediaPaths.isNotEmpty
              ? m
              : null;
      onOpen = () => widget.onOpenMemory(m);
    }

    return Container(
      key: ValueKey(node.id),
      padding: const EdgeInsets.fromLTRB(14, 12, 10, 12),
      decoration: BoxDecoration(
        color: const Color(0xFF0E1330).withValues(alpha: 0.92),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(
          color: accent.withValues(alpha: 0.42),
          width: 1.1,
        ),
        boxShadow: [
          BoxShadow(
            color: accent.withValues(alpha: 0.16),
            blurRadius: 20,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              if (thumbMemory != null)
                ClipRRect(
                  borderRadius: BorderRadius.circular(10),
                  child: MemoryThumbnail(
                    memory: thumbMemory,
                    size: 50,
                    radius: 10,
                  ),
                )
              else
                Container(
                  width: 50,
                  height: 50,
                  decoration: BoxDecoration(
                    color: accent.withValues(alpha: 0.16),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: accent.withValues(alpha: 0.4)),
                  ),
                  child: Icon(
                    isCol
                        ? (node.collection!.kind == 'location'
                            ? Icons.location_on_outlined
                            : (node.collection!.kind == 'tag'
                                ? Icons.local_offer_outlined
                                : Icons.auto_awesome))
                        : Icons.description_outlined,
                    color: accent,
                    size: 22,
                  ),
                ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: GoogleFonts.newsreader(
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                        color: Colors.white,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      meta,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: GoogleFonts.newsreader(
                        fontSize: 12,
                        color: Colors.white.withValues(alpha: 0.68),
                      ),
                    ),
                  ],
                ),
              ),
              IconButton(
                tooltip: 'Close',
                visualDensity: VisualDensity.compact,
                icon: Icon(
                  Icons.close_rounded,
                  size: 19,
                  color: Colors.white.withValues(alpha: 0.72),
                ),
                onPressed: () => _resetView(clearSelection: true),
              ),
            ],
          ),
          if (tags.isNotEmpty) ...[
            const SizedBox(height: 8),
            Wrap(
              spacing: 6,
              runSpacing: 4,
              children: tags
                  .map(
                    (t) => Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 3,
                      ),
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.08),
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: Text(
                        '#$t',
                        style: GoogleFonts.newsreader(
                          fontSize: 11.5,
                          color: Colors.white.withValues(alpha: 0.78),
                        ),
                      ),
                    ),
                  )
                  .toList(),
            ),
          ],
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: ElevatedButton.icon(
                  onPressed: onOpen,
                  icon: const Icon(Icons.open_in_new_rounded, size: 16),
                  label: const Text('Open'),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: GraphSpacePalette.brandAccent,
                    foregroundColor: Colors.white,
                    elevation: 0,
                    padding: const EdgeInsets.symmetric(vertical: 10),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                    textStyle: GoogleFonts.newsreader(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ),
              if (isCol && node.collection!.status != 'accepted') ...[
                const SizedBox(width: 8),
                OutlinedButton(
                  onPressed: () =>
                      widget.onSetStatus(node.collection!, 'accepted'),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: Colors.white,
                    side: BorderSide(
                      color: Colors.white.withValues(alpha: 0.25),
                    ),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 10,
                    ),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ),
                  child: const Text('Save'),
                ),
              ],
              if (isCol) ...[
                const SizedBox(width: 4),
                IconButton(
                  tooltip: 'Rename',
                  icon: Icon(
                    Icons.edit_outlined,
                    size: 19,
                    color: Colors.white.withValues(alpha: 0.8),
                  ),
                  onPressed: () => widget.onRename(node.collection!),
                ),
              ],
            ],
          ),
        ],
      ),
    );
  }
}

typedef _PainterReadState = ({
  double yaw,
  double pitch,
  double distance,
  double fitDistance,
  Vec3 target,
  Offset panOffset,
  double timeSeconds,
  String? selectedId,
  Set<String> selectedNeighbors,
  String? activeFilter,
  bool reducedEffects,
  bool reduceMotion,
  double topInset,
  double bottomInset,
});

class _SpaceGraph3DPainter extends CustomPainter {
  final KnowledgeGraphData graph;
  final List<_Star> stars;
  final List<_DustSpeck> dust;
  final _PainterReadState Function() readState;
  final ValueChanged<List<_ProjectedNode>> onProjected;

  _SpaceGraph3DPainter({
    required super.repaint,
    required this.graph,
    required this.stars,
    required this.dust,
    required this.readState,
    required this.onProjected,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final s = readState();
    final w = size.width;
    final h = size.height;
    final cx = w / 2 + s.panOffset.dx;
    final cy = (s.topInset + (h - s.bottomInset)) / 2 + s.panOffset.dy;

    // 1. Deep indigo-to-black backdrop gradient
    final bgPaint = Paint()
      ..shader = ui.Gradient.radial(
        Offset(w * 0.5, h * 0.46),
        math.max(w, h) * 0.84,
        const [
          GraphSpacePalette.bgTop,
          GraphSpacePalette.bgMid,
          GraphSpacePalette.bgBottom,
        ],
        const [0.0, 0.55, 1.0],
      );
    canvas.drawRect(Offset.zero & size, bgPaint);

    // 1b. Atmospheric nebula color washes (indigo, magenta, subtle teal)
    final washShiftX = math.sin(s.yaw * 0.4) * 26.0;
    final washShiftY = math.sin(s.pitch * 0.5) * 18.0;
    final washPaint = Paint()..blendMode = BlendMode.plus;

    washPaint.shader = ui.Gradient.radial(
      Offset(w * 0.24 + washShiftX, h * 0.34 + washShiftY),
      math.max(w, h) * 0.58,
      [
        const Color(0xFF4338CA).withValues(alpha: 0.14),
        const Color(0xFF312E81).withValues(alpha: 0.05),
        const Color(0x00000000),
      ],
      const [0.0, 0.5, 1.0],
    );
    canvas.drawRect(Offset.zero & size, washPaint);

    washPaint.shader = ui.Gradient.radial(
      Offset(w * 0.78 - washShiftX * 0.8, h * 0.62 - washShiftY),
      math.max(w, h) * 0.56,
      [
        const Color(0xFFC026D3).withValues(alpha: 0.10),
        const Color(0xFF701A75).withValues(alpha: 0.035),
        const Color(0x00000000),
      ],
      const [0.0, 0.5, 1.0],
    );
    canvas.drawRect(Offset.zero & size, washPaint);

    washPaint.shader = ui.Gradient.radial(
      Offset(w * 0.62 + washShiftX * 0.5, h * 0.24 - washShiftY * 0.6),
      math.max(w, h) * 0.42,
      [
        const Color(0xFF0D9488).withValues(alpha: 0.07),
        const Color(0x00000000),
      ],
      const [0.0, 1.0],
    );
    canvas.drawRect(Offset.zero & size, washPaint);

    // 2. Parallax starfield (3 sizes, 3 layers, very slow twinkle)
    final starPaint = Paint()..style = PaintingStyle.fill;
    for (final star in stars) {
      if (s.reducedEffects && star.layer == 2) continue;
      final parallax = star.layer == 0
          ? 0.12
          : (star.layer == 1 ? 0.30 : 0.58);
      final sx =
          ((star.nx * w - s.yaw * 135 * parallax + s.panOffset.dx * parallax * 0.22) %
                  w +
              w) %
          w;
      final sy =
          ((star.ny * h + s.pitch * 115 * parallax + s.panOffset.dy * parallax * 0.22) %
                  h +
              h) %
          h;
      final twinkle = s.reduceMotion
          ? 1.0
          : (0.78 + 0.22 * math.sin(s.timeSeconds * star.twinkleSpeed + star.twinklePhase));
      starPaint.color = star.color.withValues(alpha: star.alpha * twinkle);
      canvas.drawCircle(Offset(sx, sy), star.size, starPaint);
    }

    if (graph.isEmpty) {
      onProjected(const []);
      _drawDustAndVignette(canvas, size, s);
      return;
    }

    // 3. Project all nodes from 3D world space to 2D screen space
    final cosY = math.cos(s.yaw);
    final sinY = math.sin(s.yaw);
    final cosP = math.cos(s.pitch);
    final sinP = math.sin(s.pitch);
    final focal = math.min(w, h) * 1.18;
    final nearZ = math.max(120.0, s.distance - graph.boundingRadius * 1.1);
    final farZ = s.distance + graph.boundingRadius * 1.35;
    final depthSpan = math.max(1.0, farZ - nearZ);

    final hasSelection = s.selectedId != null;
    final hasFilter = s.activeFilter != null;
    final projectedByIndex = List<_ProjectedNode?>.filled(graph.nodes.length, null);
    final projected = <_ProjectedNode>[];

    for (var i = 0; i < graph.nodes.length; i++) {
      final n = graph.nodes[i];

      // Subtle organic drift when motion is active.
      var wx = n.position.x - s.target.x;
      var wy = n.position.y - s.target.y;
      var wz = n.position.z - s.target.z;
      if (!s.reduceMotion) {
        final driftAmp = n.kind == GraphNodeKind.collection ? 2.0 : 3.0;
        wx += math.sin(s.timeSeconds * 0.45 + n.driftPhase) * driftAmp;
        wy += math.cos(s.timeSeconds * 0.39 + n.driftPhase * 1.3) * driftAmp;
        wz += math.sin(s.timeSeconds * 0.35 + n.driftPhase * 0.8) * driftAmp;
      }

      // Rotate around Y (yaw) then X (pitch)
      final rx = wx * cosY - wz * sinY;
      final rz1 = wx * sinY + wz * cosY;
      final ry = wy * cosP - rz1 * sinP;
      final rz = wy * sinP + rz1 * cosP;

      final camZ = rz + s.distance;
      if (camZ <= 24.0) continue;

      final scale = focal / camZ;
      final screen = Offset(cx + rx * scale, cy + ry * scale);
      final screenR = (n.radius * scale).clamp(2.4, 44.0);
      final depthNorm = (1.0 - (camZ - nearZ) / depthSpan).clamp(0.0, 1.0);
      final depthFog = 0.28 + 0.72 * depthNorm;

      var vis = 1.0;
      if (hasSelection) {
        final isSel = n.id == s.selectedId;
        final isNbr = s.selectedNeighbors.contains(n.id);
        if (!isSel && !isNbr) vis = 0.15;
      }
      if (hasFilter && n.filterKey != s.activeFilter) {
        vis = math.min(vis, 0.14);
      }

      final pn = _ProjectedNode(
        index: i,
        node: n,
        screen: screen,
        depthZ: camZ,
        scale: scale,
        radius: screenR,
        depthFog: depthFog,
        visibility: vis,
      );
      projectedByIndex[i] = pn;
      projected.add(pn);
    }

    // 4. Gradient links: 12% default opacity, 40% when connected to selected
    final linePaint = Paint()..strokeCap = StrokeCap.round;
    final pulseHaloPaint = Paint()..blendMode = BlendMode.plus;
    final pulseCorePaint = Paint()..style = PaintingStyle.fill;

    for (var ei = 0; ei < graph.edges.length; ei++) {
      final e = graph.edges[ei];
      final a = projectedByIndex[e.sourceIndex];
      final b = projectedByIndex[e.targetIndex];
      if (a == null || b == null) continue;

      final isConnectedToSel = hasSelection &&
          (e.sourceId == s.selectedId || e.targetId == s.selectedId);
      final avgFog = (a.depthFog + b.depthFog) * 0.5;
      final linkVis = math.min(a.visibility, b.visibility);

      double opacity;
      double strokeW;
      if (isConnectedToSel) {
        opacity = 0.40 * (0.45 + 0.55 * avgFog);
        strokeW = 1.35;
      } else if (hasSelection) {
        opacity = 0.04;
        strokeW = 0.65;
      } else {
        opacity = 0.12 * avgFog * linkVis;
        strokeW = e.isBridge ? 1.0 : 0.8;
      }
      if (opacity < 0.014) continue;

      linePaint
        ..strokeWidth = strokeW
        ..shader = ui.Gradient.linear(
          a.screen,
          b.screen,
          [
            e.sourceColor.withValues(alpha: opacity),
            e.targetColor.withValues(alpha: opacity),
          ],
        );
      canvas.drawLine(a.screen, b.screen, linePaint);

      // Animated traveling pulse dot on selected node's links only
      if (isConnectedToSel && !s.reduceMotion) {
        final fromSelected = e.sourceId == s.selectedId;
        final start = fromSelected ? a.screen : b.screen;
        final end = fromSelected ? b.screen : a.screen;
        final dotColor = fromSelected ? e.targetColor : e.sourceColor;
        final t = (s.timeSeconds * 0.48 + ei * 0.27) % 1.0;
        final pos = Offset.lerp(start, end, t)!;
        final haloR = 7.0;
        pulseHaloPaint.shader = ui.Gradient.radial(
          pos,
          haloR,
          [
            dotColor.withValues(alpha: 0.72),
            dotColor.withValues(alpha: 0.0),
          ],
        );
        canvas.drawCircle(pos, haloR, pulseHaloPaint);
        pulseCorePaint.color = Colors.white.withValues(alpha: 0.94);
        canvas.drawCircle(pos, 2.0, pulseCorePaint);
      }
    }

    // 5. Sort back-to-front and draw luminous orbs (no specular plastic highlight)
    projected.sort((a, b) => b.depthZ.compareTo(a.depthZ));
    onProjected(projected);

    final haloPaint = Paint()..blendMode = BlendMode.plus;
    final corePaint = Paint()..style = PaintingStyle.fill;
    final rimPaint = Paint()..style = PaintingStyle.stroke;

    for (final p in projected) {
      final n = p.node;
      final isSelected = n.id == s.selectedId;
      final isNeighbor = hasSelection && s.selectedNeighbors.contains(n.id);
      final effAlpha = (p.depthFog * p.visibility).clamp(0.08, 1.0);
      final color = n.color;

      // Halo scale & intensity grow with memory count; far nodes get smaller halos.
      final countFactor = n.kind == GraphNodeKind.collection
          ? (math.sqrt(n.collection!.count) / 4.2).clamp(0.45, 1.35)
          : (n.isBridge ? 0.58 : 0.38);
      final haloMult = isSelected
          ? 3.7
          : (1.75 + countFactor * 1.45) * (0.62 + 0.38 * p.depthFog);
      final skipHalo =
          s.reducedEffects && !isSelected && !isNeighbor && !n.isLargeCluster;
      if (!skipHalo && p.visibility > 0.16) {
        final haloR = p.radius * haloMult;
        final baseGlow = isSelected
            ? 0.52
            : ((0.16 + countFactor * 0.20) *
                (hasSelection && isNeighbor ? 1.25 : 1.0));
        final haloAlpha = (baseGlow * effAlpha).clamp(0.0, 0.62);
        haloPaint.shader = ui.Gradient.radial(
          p.screen,
          haloR,
          [
            color.withValues(alpha: haloAlpha),
            color.withValues(alpha: haloAlpha * 0.32),
            color.withValues(alpha: 0.0),
          ],
          const [0.0, 0.42, 1.0],
        );
        canvas.drawCircle(p.screen, haloR, haloPaint);
      }

      // Centered luminous orb core (no off-center specular dot, no dark plastic rim)
      final coreLight = Color.lerp(color, Colors.white, isSelected ? 0.88 : 0.78)!;
      final outerEdge = color.withValues(alpha: effAlpha * 0.55);
      corePaint.shader = ui.Gradient.radial(
        p.screen,
        p.radius,
        [
          coreLight.withValues(alpha: effAlpha),
          color.withValues(alpha: effAlpha * 0.92),
          outerEdge,
        ],
        const [0.0, 0.52, 1.0],
      );
      canvas.drawCircle(p.screen, p.radius, corePaint);

      // Faint rim light around the orb
      rimPaint
        ..strokeWidth = isSelected ? 1.45 : 0.8
        ..color = Color.lerp(color, Colors.white, isSelected ? 0.7 : 0.4)!
            .withValues(alpha: (isSelected ? 0.86 : 0.28) * effAlpha);
      canvas.drawCircle(
        p.screen,
        isSelected ? p.radius + 2.2 : p.radius,
        rimPaint,
      );
    }

    // 6. Labels: ONLY largest clusters + selected node, max 6 at once,
    // placed outside just below the orb with dark shadow; duplicate names get a type icon.
    final placedRects = <Rect>[];
    final labelCandidates = projected
        .where((p) {
          if (p.visibility < 0.25) return false;
          return p.node.id == s.selectedId ||
              p.node.kind == GraphNodeKind.collection;
        })
        .toList()
      ..sort((a, b) {
        final aSel = a.node.id == s.selectedId ? 0 : 1;
        final bSel = b.node.id == s.selectedId ? 0 : 1;
        if (aSel != bSel) return aSel.compareTo(bSel);
        final aCount = a.node.collection?.count ?? 0;
        final bCount = b.node.collection?.count ?? 0;
        final byCount = bCount.compareTo(aCount);
        if (byCount != 0) return byCount;
        return a.depthZ.compareTo(b.depthZ);
      });

    var labelsDrawn = 0;
    for (final p in labelCandidates) {
      if (labelsDrawn >= 6) break;
      final n = p.node;
      final isSelected = n.id == s.selectedId;
      final fontSize = isSelected ? 13.5 : 12.5;
      final labelAlpha =
          (isSelected ? 1.0 : (0.68 + 0.32 * p.depthFog) * p.visibility)
              .clamp(0.0, 1.0);

      final spans = <InlineSpan>[];
      if (n.hasDuplicateLabel) {
        final icon = _iconForNode(n);
        spans.add(
          TextSpan(
            text: '${String.fromCharCode(icon.codePoint)} ',
            style: TextStyle(
              fontFamily: icon.fontFamily,
              package: icon.fontPackage,
              fontSize: fontSize - 1,
              color: n.color.withValues(alpha: labelAlpha),
              shadows: [
                Shadow(
                  color: Colors.black.withValues(alpha: 0.92 * labelAlpha),
                  blurRadius: 8,
                ),
              ],
            ),
          ),
        );
      }
      spans.add(
        TextSpan(
          text: n.label,
          style: GoogleFonts.newsreader(
            fontSize: fontSize,
            fontWeight: isSelected ? FontWeight.w600 : FontWeight.w500,
            color: Colors.white.withValues(alpha: labelAlpha),
            shadows: [
              Shadow(
                color: Colors.black.withValues(alpha: 0.94 * labelAlpha),
                blurRadius: 8,
              ),
              Shadow(
                color: Colors.black.withValues(alpha: 0.65 * labelAlpha),
                blurRadius: 3,
              ),
            ],
          ),
        ),
      );

      final tp = TextPainter(
        text: TextSpan(children: spans),
        maxLines: 1,
        ellipsis: '…',
        textDirection: ui.TextDirection.ltr,
      )..layout(maxWidth: isSelected ? 196 : 144);

      final offset = Offset(
        p.screen.dx - tp.width / 2,
        p.screen.dy + p.radius + 7.0,
      );
      final rect = Rect.fromLTWH(
        offset.dx - 4,
        offset.dy - 2,
        tp.width + 8,
        tp.height + 4,
      );
      if (!isSelected &&
          (offset.dx < 6 ||
              offset.dx + tp.width > w - 6 ||
              offset.dy < s.topInset - 14 ||
              offset.dy + tp.height > h - s.bottomInset ||
              placedRects.any((r) => r.overlaps(rect)))) {
        continue;
      }
      placedRects.add(rect);
      tp.paint(canvas, offset);
      labelsDrawn++;
    }

    // 7. Drifting foreground dust specks + soft edge vignette
    _drawDustAndVignette(canvas, size, s);
  }

  IconData _iconForNode(GraphNode n) {
    if (n.kind == GraphNodeKind.collection) {
      switch (n.collection!.kind) {
        case 'location':
          return Icons.location_on_rounded;
        case 'tag':
          return Icons.local_offer_rounded;
        default:
          return Icons.auto_awesome;
      }
    }
    switch (n.memory!.type) {
      case MemoryType.voice:
        return Icons.mic_rounded;
      case MemoryType.screenshot:
        return Icons.screenshot_rounded;
      case MemoryType.photo:
        return Icons.photo_rounded;
      case MemoryType.text:
        return Icons.notes_rounded;
    }
  }

  void _drawDustAndVignette(Canvas canvas, Size size, _PainterReadState s) {
    final w = size.width;
    final h = size.height;

    if (!s.reducedEffects) {
      final dustPaint = Paint()..style = PaintingStyle.fill;
      for (final d in dust) {
        final dx =
            ((d.nx * w + s.timeSeconds * d.speedX * w - s.yaw * 165 * d.parallax) %
                    w +
                w) %
            w;
        final dy =
            ((d.ny * h + s.timeSeconds * d.speedY * h + s.pitch * 140 * d.parallax) %
                    h +
                h) %
            h;
        dustPaint.color = const Color(0xFFE0E7FF).withValues(alpha: d.alpha);
        canvas.drawCircle(Offset(dx, dy), d.size, dustPaint);
      }
    }

    final vigPaint = Paint()
      ..shader = ui.Gradient.radial(
        Offset(w / 2, h / 2),
        math.max(w, h) * 0.72,
        const [
          Color(0x00000000),
          Color(0x6B010208),
        ],
        const [0.58, 1.0],
      );
    canvas.drawRect(Offset.zero & size, vigPaint);
  }

  @override
  bool shouldRepaint(covariant _SpaceGraph3DPainter oldDelegate) {
    return oldDelegate.graph != graph ||
        oldDelegate.stars != stars ||
        oldDelegate.dust != dust;
  }
}
