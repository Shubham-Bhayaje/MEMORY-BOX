import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import '../database/db_helper.dart';
import '../models/memory.dart';
import '../theme/app_theme.dart';
import '../utils/smart_collections.dart';
import '../widgets/collections_knowledge_graph.dart';
import '../widgets/memory_list_sheet.dart';
import 'memory_preview_page.dart';

enum _CollectionsViewMode { list, graph }

class CollectionsPage extends StatefulWidget {
  const CollectionsPage({super.key});

  @override
  State<CollectionsPage> createState() => _CollectionsPageState();
}

class _CollectionsPageState extends State<CollectionsPage> {
  final _dbHelper = DBHelper();
  List<SmartCollection> _collections = [];
  bool _isLoading = true;
  bool _showDismissed = false;
  _CollectionsViewMode _viewMode = _CollectionsViewMode.list;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final memories = await _dbHelper.getMemories();
    final overrides = await _dbHelper.getCollectionOverrides();
    if (!mounted) return;
    setState(() {
      _collections = SmartCollections.buildClusters(
        memories,
        overrides: overrides,
        includeDismissed: _showDismissed,
      );
      _isLoading = false;
    });
  }

  Future<void> _rename(SmartCollection collection) async {
    final updated = await showDialog<String>(
      context: context,
      builder: (_) => _RenameCollectionDialog(initialTitle: collection.title),
    );
    if (updated == null || updated.isEmpty) return;
    await _dbHelper.upsertCollectionOverride(
      clusterKey: collection.key,
      title: updated,
      status: 'accepted',
    );
    await _load();
  }

  Future<void> _setStatus(SmartCollection collection, String status) async {
    await _dbHelper.upsertCollectionOverride(
      clusterKey: collection.key,
      title: collection.title,
      status: status,
    );
    await _load();
  }

  void _openCollection(SmartCollection collection) {
    showMemoryListSheet(
      context,
      title: collection.title,
      memories: collection.memories,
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

  IconData _kindIcon(String kind) {
    switch (kind) {
      case 'location':
        return Icons.location_on_outlined;
      case 'tag':
        return Icons.local_offer_outlined;
      default:
        return Icons.auto_awesome;
    }
  }

  Widget _buildCover(SmartCollection c) {
    final visual = c.memories.cast<Memory?>().firstWhere(
          (m) =>
              m != null &&
              (m.type == MemoryType.photo ||
                  m.type == MemoryType.screenshot) &&
              m.mediaPaths.isNotEmpty,
          orElse: () => null,
        );
    if (visual != null) {
      return MemoryThumbnail(memory: visual, size: 50, radius: 10);
    }
    return Container(
      width: 50,
      height: 50,
      decoration: BoxDecoration(
        color: AppTheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: AppTheme.outlineVariant),
      ),
      alignment: Alignment.center,
      child: Icon(
        _kindIcon(c.kind),
        color: AppTheme.onSurfaceVariant,
        size: 20,
      ),
    );
  }

  Widget _buildModeToggleBar() {
    final uniqueMemoryCount =
        _collections.expand((c) => c.memories.map((m) => m.id)).toSet().length;
    final isGraph = _viewMode == _CollectionsViewMode.graph;
    final clusterWord = _collections.length == 1 ? 'cluster' : 'clusters';
    final memoryWord = uniqueMemoryCount == 1 ? 'memory' : 'memories';
    return Container(
      color: AppTheme.surface,
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(3),
            decoration: BoxDecoration(
              color: AppTheme.surfaceContainerLow,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: AppTheme.outlineVariant),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                _modePill(
                  label: 'List',
                  icon: Icons.view_agenda_outlined,
                  selected: !isGraph,
                  onTap: () =>
                      setState(() => _viewMode = _CollectionsViewMode.list),
                ),
                _modePill(
                  label: 'Graph',
                  icon: Icons.hub_outlined,
                  selected: isGraph,
                  onTap: () =>
                      setState(() => _viewMode = _CollectionsViewMode.graph),
                ),
              ],
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              '${_collections.length} $clusterWord, $uniqueMemoryCount $memoryWord',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.right,
              style: GoogleFonts.newsreader(
                fontSize: 12,
                fontWeight: FontWeight.w500,
                color: AppTheme.outline,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _modePill({
    required String label,
    required IconData icon,
    required bool selected,
    required VoidCallback onTap,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(7),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
        decoration: BoxDecoration(
          color: selected
              ? AppTheme.surfaceContainerLowest
              : Colors.transparent,
          borderRadius: BorderRadius.circular(7),
          boxShadow: selected ? AppTheme.cardShadow : null,
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              icon,
              size: 15,
              color: selected ? AppTheme.secondary : AppTheme.onSurfaceVariant,
            ),
            const SizedBox(width: 5),
            Text(
              label,
              style: GoogleFonts.newsreader(
                fontSize: 12.5,
                fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                color: selected ? AppTheme.onSurface : AppTheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildListView() {
    return ListView.separated(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 20),
      itemCount: _collections.length,
      separatorBuilder: (_, __) => const SizedBox(height: 10),
      itemBuilder: (_, index) {
        final c = _collections[index];
        final statusLabel = c.status == 'accepted'
            ? 'Saved'
            : (c.status == 'dismissed' ? 'Dismissed' : 'Suggested');
        return Material(
          color: AppTheme.surfaceContainerLowest,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
            side: const BorderSide(color: AppTheme.outlineVariant),
          ),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: () => _openCollection(c),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 12, 4, 12),
              child: Row(
                children: [
                  _buildCover(c),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          c.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: AppTheme.titleSm.copyWith(
                            fontSize: 17.5,
                          ),
                        ),
                        const SizedBox(height: 3),
                        Text(
                          '${c.count} ${c.count == 1 ? 'memory' : 'memories'}  •  $statusLabel',
                          style: GoogleFonts.newsreader(
                            fontSize: 12.5,
                            color: AppTheme.outline,
                          ),
                        ),
                      ],
                    ),
                  ),
                  PopupMenuButton<String>(
                    icon: const Icon(
                      Icons.more_vert_rounded,
                      size: 20,
                      color: AppTheme.outline,
                    ),
                    onSelected: (action) {
                      if (action == 'accept') {
                        _setStatus(c, 'accepted');
                      } else if (action == 'rename') {
                        _rename(c);
                      } else if (action == 'dismiss') {
                        _setStatus(c, 'dismissed');
                      }
                    },
                    itemBuilder: (_) => [
                      if (c.status != 'accepted')
                        const PopupMenuItem(
                          value: 'accept',
                          child: Text('Save collection'),
                        ),
                      const PopupMenuItem(
                        value: 'rename',
                        child: Text('Rename'),
                      ),
                      if (c.status != 'dismissed')
                        const PopupMenuItem(
                          value: 'dismiss',
                          child: Text('Dismiss'),
                        ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final isGraph = _viewMode == _CollectionsViewMode.graph;
    final uniqueMemoryCount =
        _collections.expand((c) => c.memories.map((m) => m.id)).toSet().length;

    if (isGraph && !_isLoading) {
      return Scaffold(
        backgroundColor: const Color(0xFF020309),
        body: CollectionsKnowledgeGraph(
          collections: _collections,
          totalMemoriesCount: uniqueMemoryCount,
          showDismissed: _showDismissed,
          onSwitchToList: () =>
              setState(() => _viewMode = _CollectionsViewMode.list),
          onToggleDismissed: () {
            setState(() => _showDismissed = !_showDismissed);
            _load();
          },
          onOpenCollection: _openCollection,
          onOpenMemory: _openPreview,
          onSetStatus: _setStatus,
          onRename: _rename,
        ),
      );
    }

    return Scaffold(
      backgroundColor: AppTheme.surface,
      appBar: AppBar(
        backgroundColor: AppTheme.surface,
        elevation: 0,
        foregroundColor: AppTheme.primary,
        title: Text('Smart Collections', style: AppTheme.titleSm),
        bottom: const PreferredSize(
          preferredSize: Size.fromHeight(1),
          child: Divider(height: 1, color: AppTheme.outlineVariant),
        ),
        actions: [
          IconButton(
            tooltip: _showDismissed ? 'Hide dismissed' : 'Show dismissed',
            icon: Icon(
              _showDismissed
                  ? Icons.visibility_outlined
                  : Icons.visibility_off_outlined,
            ),
            onPressed: () {
              setState(() => _showDismissed = !_showDismissed);
              _load();
            },
          ),
        ],
      ),
      body: _isLoading
          ? const Center(child: CircularProgressIndicator())
          : _collections.isEmpty
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(28),
                    child: Text(
                      'No clusters yet. Save 2 or more memories sharing a tag, place, or topic and Smart Collections will group them automatically.',
                      style: AppTheme.bodyMd.copyWith(
                        color: AppTheme.onSurfaceVariant,
                      ),
                      textAlign: TextAlign.center,
                    ),
                  ),
                )
              : Column(
                  children: [
                    _buildModeToggleBar(),
                    const Divider(height: 1, color: AppTheme.outlineVariant),
                    Expanded(child: _buildListView()),
                  ],
                ),
    );
  }
}

class _RenameCollectionDialog extends StatefulWidget {
  final String initialTitle;

  const _RenameCollectionDialog({required this.initialTitle});

  @override
  State<_RenameCollectionDialog> createState() =>
      _RenameCollectionDialogState();
}

class _RenameCollectionDialogState extends State<_RenameCollectionDialog> {
  late final TextEditingController _controller;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: widget.initialTitle);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _submit() {
    Navigator.of(context).pop(_controller.text.trim());
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Rename collection'),
      content: TextField(
        controller: _controller,
        autofocus: true,
        textInputAction: TextInputAction.done,
        onSubmitted: (_) => _submit(),
        decoration: const InputDecoration(hintText: 'Collection name'),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        ElevatedButton(
          onPressed: _submit,
          child: const Text('Save'),
        ),
      ],
    );
  }
}
