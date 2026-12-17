import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import '../database/db_helper.dart';
import '../models/memory.dart';
import '../theme/app_theme.dart';
import '../widgets/memory_list_sheet.dart';
import 'memory_preview_page.dart';

class MapViewPage extends StatefulWidget {
  const MapViewPage({super.key});

  @override
  State<MapViewPage> createState() => _MapViewPageState();
}

class _MapViewPageState extends State<MapViewPage> {
  final _dbHelper = DBHelper();
  List<Memory> _geoMemories = [];
  String _filterType = 'all';
  bool _isLoading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final all = await _dbHelper.getMemories();
    if (!mounted) return;
    setState(() {
      _geoMemories =
          all.where((m) => m.latitude != null && m.longitude != null).toList();
      _isLoading = false;
    });
  }

  List<Memory> get _filtered => _filterType == 'all'
      ? _geoMemories
      : _geoMemories.where((m) => m.type.name == _filterType).toList();

  Map<String, List<Memory>> _clusterMemories(List<Memory> items) {
    final buckets = <String, List<Memory>>{};
    for (final m in items) {
      final latKey = (m.latitude! * 50).round();
      final lonKey = (m.longitude! * 50).round();
      final key = '$latKey:$lonKey';
      buckets.putIfAbsent(key, () => []).add(m);
    }
    return buckets;
  }

  void _openClusterSheet(List<Memory> items) {
    if (items.length == 1) {
      _openPreview(items.first);
      return;
    }
    final place = items
        .map((m) => m.locationName?.trim() ?? '')
        .firstWhere((s) => s.isNotEmpty, orElse: () => 'Memories here');
    showMemoryListSheet(
      context,
      title: place,
      memories: items,
      onSelectMemory: _openPreview,
    );
  }

  Future<void> _openPreview(Memory m) async {
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => MemoryPreviewPage(memory: m, onChanged: _load),
      ),
    );
    if (mounted) _load();
  }

  @override
  Widget build(BuildContext context) {
    final items = _filtered;
    final clusters = _clusterMemories(items);
    final initialCenter = items.isNotEmpty
        ? LatLng(items.first.latitude!, items.first.longitude!)
        : const LatLng(19.0760, 72.8777);

    return Scaffold(
      appBar: AppBar(
        backgroundColor: AppTheme.surface,
        elevation: 0,
        foregroundColor: AppTheme.primary,
        title: Text('Memory Map', style: AppTheme.titleSm),
      ),
      body: _isLoading
          ? const Center(child: CircularProgressIndicator())
          : Column(
              children: [
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 10),
                  child: Row(
                    children: [
                      for (final entry in const {
                        'all': 'All',
                        'text': 'Notes',
                        'voice': 'Voice',
                        'photo': 'Photos',
                        'screenshot': 'Screenshots',
                      }.entries)
                        Padding(
                          padding: const EdgeInsets.only(right: 8),
                          child: ChoiceChip(
                            label: Text(entry.value),
                            selected: _filterType == entry.key,
                            onSelected: (_) =>
                                setState(() => _filterType = entry.key),
                          ),
                        ),
                    ],
                  ),
                ),
                Expanded(
                  child: items.isEmpty
                      ? Center(
                          child: Padding(
                            padding: const EdgeInsets.all(28),
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  Icons.map_outlined,
                                  size: 56,
                                  color: AppTheme.outline,
                                ),
                                const SizedBox(height: 12),
                                Text(
                                  'No geotagged memories yet',
                                  style: AppTheme.titleSm,
                                  textAlign: TextAlign.center,
                                ),
                                const SizedBox(height: 6),
                                Text(
                                  'Tap "Add location" when saving a note or screenshot, or turn on Location & Weather Logging in Settings.',
                                  style: AppTheme.bodyMd.copyWith(
                                    color: AppTheme.onSurfaceVariant,
                                  ),
                                  textAlign: TextAlign.center,
                                ),
                              ],
                            ),
                          ),
                        )
                      : FlutterMap(
                          options: MapOptions(
                            initialCenter: initialCenter,
                            initialZoom: 11,
                          ),
                          children: [
                            TileLayer(
                              urlTemplate:
                                  'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                              userAgentPackageName: 'com.memorybox.memorybox',
                            ),
                            MarkerLayer(
                              markers: clusters.values.map((clusterItems) {
                                final first = clusterItems.first;
                                final count = clusterItems.length;
                                return Marker(
                                  point: LatLng(
                                    first.latitude!,
                                    first.longitude!,
                                  ),
                                  width: 44,
                                  height: 44,
                                  child: GestureDetector(
                                    onTap: () =>
                                        _openClusterSheet(clusterItems),
                                    child: Container(
                                      decoration: BoxDecoration(
                                        color: count > 1
                                            ? AppTheme.secondary
                                            : AppTheme.primary,
                                        shape: BoxShape.circle,
                                        border: Border.all(
                                          color: Colors.white,
                                          width: 2.5,
                                        ),
                                        boxShadow: const [
                                          BoxShadow(
                                            color: Colors.black26,
                                            blurRadius: 6,
                                          ),
                                        ],
                                      ),
                                      alignment: Alignment.center,
                                      child: count > 1
                                          ? Text(
                                              '$count',
                                              style: const TextStyle(
                                                color: Colors.white,
                                                fontWeight: FontWeight.w800,
                                                fontSize: 13,
                                              ),
                                            )
                                          : Icon(
                                              AppTheme.getMemoryTypeIcon(
                                                first.type.name,
                                              ),
                                              color: Colors.white,
                                              size: 18,
                                            ),
                                    ),
                                  ),
                                );
                              }).toList(),
                            ),
                          ],
                        ),
                ),
              ],
            ),
    );
  }
}
