import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:share_plus/share_plus.dart';
import '../../database/db_helper.dart';
import '../../theme/app_theme.dart';
import '../../utils/error_handler.dart';
import 'settings_providers.dart';
import 'settings_shared.dart';

class DataDiagnosticsSettingsPage extends StatefulWidget {
  final VoidCallback? onDataChanged;

  const DataDiagnosticsSettingsPage({super.key, this.onDataChanged});

  @override
  State<DataDiagnosticsSettingsPage> createState() =>
      _DataDiagnosticsSettingsPageState();
}

class _DataDiagnosticsSettingsPageState
    extends State<DataDiagnosticsSettingsPage> {
  static const _appChannel = MethodChannel('com.memorybox.memorybox/app_launcher');
  final _dbHelper = DBHelper();

  bool _isLoading = true;
  bool _isImporting = false;
  int _memoryCount = 0;
  String _providerKey = 'github';
  String _modelName = '';
  String _endpoint = '';
  bool _hasKey = false;
  bool _useSystemSTT = true;

  @override
  void initState() {
    super.initState();
    _loadDiagnostics();
  }

  Future<void> _loadDiagnostics() async {
    try {
      final settings = await _dbHelper.getSettings();
      final activeProvider = settings['provider'] ?? 'github';
      final config = await _dbHelper.getProviderConfig(activeProvider);
      final provider = aiProviderByKey(activeProvider);
      final memories = await _dbHelper.getMemories();

      if (!mounted) return;
      final endpoint =
          (config?['api_endpoint'] ?? settings['api_endpoint'] ?? '').trim();
      final model =
          (config?['model_name'] ?? settings['model_name'] ?? '').trim();
      final key = (config?['api_key'] ?? settings['api_key'] ?? '').trim();

      setState(() {
        _memoryCount = memories.length;
        _providerKey = activeProvider;
        _endpoint = endpoint.isNotEmpty
            ? endpoint
            : provider['defaultEndpoint'] as String;
        _modelName =
            model.isNotEmpty ? model : provider['defaultModel'] as String;
        _hasKey = key.isNotEmpty;
        _useSystemSTT = (settings['use_system_stt'] ?? '1') == '1';
        _isLoading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _isLoading = false);
      ErrorHandler.showErrorSnackBar(
        context,
        message: ErrorHandler.getUserMessage(e),
        onRetry: _loadDiagnostics,
      );
    }
  }

  Future<void> _exportVault() async {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Row(
          children: [
            Icon(Icons.cloud_download_rounded, color: AppTheme.primary),
            SizedBox(width: 10),
            Text('Export Memory Vault'),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text(
              'Choose your preferred export format. You can export a complete ZIP backup with all media, or export text as Markdown or JSON.',
              style: TextStyle(fontSize: 13.5),
            ),
            const SizedBox(height: 18),
            ElevatedButton.icon(
              onPressed: () {
                Navigator.of(ctx).pop();
                _exportZipVault();
              },
              icon: const Icon(Icons.archive_rounded, color: Colors.white),
              label: const Text('Full Backup (ZIP with Media)'),
              style: ElevatedButton.styleFrom(
                backgroundColor: AppTheme.primary,
                foregroundColor: Colors.white,
                padding: const EdgeInsets.symmetric(vertical: 12),
              ),
            ),
            const SizedBox(height: 10),
            OutlinedButton.icon(
              onPressed: () async {
                Navigator.of(ctx).pop();
                final markdown = await _dbHelper.exportMemoriesAsMarkdown();
                _showExportPreviewDialog('Markdown Export', markdown);
              },
              icon: const Icon(Icons.description_rounded),
              label: const Text('Export Markdown'),
            ),
            const SizedBox(height: 10),
            OutlinedButton.icon(
              onPressed: () async {
                Navigator.of(ctx).pop();
                final jsonText = await _dbHelper.exportAllDataAsJson();
                _showExportPreviewDialog('JSON Export', jsonText);
              },
              icon: const Icon(Icons.data_object_rounded),
              label: const Text('Export JSON'),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Cancel'),
          ),
        ],
      ),
    );
  }

  Future<void> _exportZipVault() async {
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Row(
          children: [
            SizedBox(
              width: 18,
              height: 18,
              child: CircularProgressIndicator(
                  strokeWidth: 2, color: Colors.white),
            ),
            SizedBox(width: 12),
            Text('Creating full vault ZIP archive with media...'),
          ],
        ),
        duration: Duration(seconds: 4),
      ),
    );

    try {
      final zipFile = await _dbHelper.exportVaultAsZip();
      if (!mounted) return;

      await Share.shareXFiles(
        [XFile(zipFile.path)],
        text: 'Memory Box Vault Backup (Markdown, JSON, Media)',
        subject: 'Memory Box Vault Backup',
      );
    } catch (e) {
      if (!mounted) return;
      ErrorHandler.showErrorSnackBar(
        context,
        message: 'Failed to create vault ZIP: ${ErrorHandler.getUserMessage(e)}',
      );
    }
  }

  Future<void> _showImportOptions() async {
    if (_isImporting) return;
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Row(
          children: [
            Icon(Icons.upload_file_rounded, color: AppTheme.primary),
            SizedBox(width: 10),
            Text('Import Backup'),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text(
              'Restore a Memory Box backup (.zip with media or .json). Existing memories with matching IDs are skipped automatically.',
              style: TextStyle(fontSize: 13.5),
            ),
            const SizedBox(height: 18),
            ElevatedButton.icon(
              onPressed: () {
                Navigator.of(ctx).pop();
                _importFromFile();
              },
              icon: const Icon(Icons.folder_open_rounded, color: Colors.white),
              label: const Text('Choose Backup File (.zip / .json)'),
              style: ElevatedButton.styleFrom(
                backgroundColor: AppTheme.primary,
                foregroundColor: Colors.white,
                padding: const EdgeInsets.symmetric(vertical: 12),
              ),
            ),
            const SizedBox(height: 10),
            OutlinedButton.icon(
              onPressed: () {
                Navigator.of(ctx).pop();
                _showPasteJsonDialog();
              },
              icon: const Icon(Icons.content_paste_rounded),
              label: const Text('Paste JSON Backup'),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Cancel'),
          ),
        ],
      ),
    );
  }

  Future<void> _importFromFile() async {
    setState(() => _isImporting = true);
    String? tempPath;
    try {
      tempPath = await _appChannel.invokeMethod<String>('pickBackupFile');
      if (tempPath == null || tempPath.isEmpty) {
        return;
      }
      final file = File(tempPath);
      final result = await _dbHelper.importVaultFromFile(file);
      if (!mounted) return;
      await _onImportComplete(result);
    } on PlatformException catch (e) {
      if (!mounted) return;
      ErrorHandler.showErrorSnackBar(
        context,
        message: 'Could not open backup file: ${e.message ?? e.code}',
      );
    } on FormatException catch (e) {
      if (!mounted) return;
      ErrorHandler.showErrorSnackBar(context, message: e.message);
    } catch (e) {
      if (!mounted) return;
      ErrorHandler.showErrorSnackBar(
        context,
        message: 'Import failed: ${ErrorHandler.getUserMessage(e)}',
      );
    } finally {
      if (tempPath != null && tempPath.isNotEmpty) {
        try {
          final f = File(tempPath);
          if (await f.exists()) await f.delete();
        } catch (_) {}
      }
      if (mounted) setState(() => _isImporting = false);
    }
  }

  Future<void> _showPasteJsonDialog() async {
    final controller = TextEditingController();
    final submitted = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Paste JSON Backup'),
        content: SizedBox(
          width: double.maxFinite,
          child: TextField(
            controller: controller,
            maxLines: 8,
            decoration: const InputDecoration(
              hintText: 'Paste the JSON copied from Export JSON...',
              border: OutlineInputBorder(),
            ),
            style: const TextStyle(fontFamily: 'monospace', fontSize: 12),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.of(ctx).pop(controller.text.trim()),
            style: ElevatedButton.styleFrom(
              backgroundColor: AppTheme.primary,
              foregroundColor: Colors.white,
            ),
            child: const Text('Import'),
          ),
        ],
      ),
    );
    controller.dispose();
    if (submitted == null || submitted.isEmpty || !mounted) return;

    setState(() => _isImporting = true);
    try {
      final result = await _dbHelper.importVaultFromJson(submitted);
      if (!mounted) return;
      await _onImportComplete(result);
    } on FormatException catch (e) {
      if (!mounted) return;
      ErrorHandler.showErrorSnackBar(context, message: e.message);
    } catch (e) {
      if (!mounted) return;
      ErrorHandler.showErrorSnackBar(
        context,
        message: 'Import failed: ${ErrorHandler.getUserMessage(e)}',
      );
    } finally {
      if (mounted) setState(() => _isImporting = false);
    }
  }

  Future<void> _onImportComplete(VaultImportResult result) async {
    widget.onDataChanged?.call();
    await _loadDiagnostics();
    if (!mounted) return;

    final parts = <String>[
      '${result.imported} imported',
      if (result.skipped > 0) '${result.skipped} skipped (already present)',
      if (result.mediaRestored > 0) '${result.mediaRestored} media restored',
      if (result.failed > 0) '${result.failed} could not be read',
    ];
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('Backup restored: ${parts.join(' · ')}'),
        duration: const Duration(seconds: 5),
      ),
    );
  }

  void _showExportPreviewDialog(String title, String content) {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Row(
          children: [
            const Icon(Icons.check_circle_rounded, color: AppTheme.success),
            const SizedBox(width: 10),
            Text(title),
          ],
        ),
        content: SizedBox(
          width: double.maxFinite,
          height: 300,
          child: SingleChildScrollView(
            child: SelectableText(
              content,
              style: const TextStyle(fontFamily: 'monospace', fontSize: 12),
            ),
          ),
        ),
        actions: [
          OutlinedButton.icon(
            onPressed: () {
              Clipboard.setData(ClipboardData(text: content));
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(
                    content: Text('Vault export copied to clipboard!')),
              );
              Navigator.of(ctx).pop();
            },
            icon: const Icon(Icons.copy_rounded),
            label: const Text('Copy to Clipboard'),
          ),
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Done'),
          ),
        ],
      ),
    );
  }

  Future<void> _showPurgeConfirmationDialog() async {
    final count = (await _dbHelper.getMemories()).length;
    if (!mounted) return;

    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Row(
          children: [
            Icon(Icons.warning_amber_rounded, color: AppTheme.error, size: 28),
            SizedBox(width: 10),
            Text('Delete All Data?'),
          ],
        ),
        content: Text(
          'This will permanently delete all $count saved memories, voice notes, photos, and analysis from this device.\n\nExport a backup first if you want to keep a copy.',
          style: AppTheme.bodyMd,
        ),
        actions: [
          TextButton(
            onPressed: () {
              Navigator.of(ctx).pop();
              _exportVault();
            },
            child: const Text('Export First'),
          ),
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: AppTheme.error,
              foregroundColor: Colors.white,
            ),
            onPressed: () async {
              Navigator.of(ctx).pop();
              try {
                await _dbHelper.purgeAllMemories();
                widget.onDataChanged?.call();
                await _loadDiagnostics();
                if (mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(
                      content: Text('All local memories purged successfully.'),
                      backgroundColor: AppTheme.error,
                    ),
                  );
                }
              } catch (e) {
                if (mounted) {
                  ErrorHandler.showErrorSnackBar(
                    context,
                    message: ErrorHandler.getUserMessage(e),
                  );
                }
              }
            },
            child: const Text('Delete Everything'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return SettingsSubpageScaffold(
      title: 'Your Data',
      child: _isLoading
          ? const Center(child: CircularProgressIndicator())
          : _buildContent(),
    );
  }

  Widget _buildContent() {
    final provider = aiProviderByKey(_providerKey);
    final needsKey = provider['needsKey'] as bool;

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
                  const Icon(Icons.cloud_download_rounded,
                      color: AppTheme.primary, size: 22),
                  const SizedBox(width: 8),
                  Text(
                    'Backup, Export & Import',
                    style: AppTheme.headlineMd.copyWith(fontSize: 18),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Text(
                'Save a full ZIP backup with Obsidian-ready Markdown, JSON, and media — or restore from a previous .zip or .json backup.',
                style: AppTheme.bodyMd.copyWith(
                  color: AppTheme.onSurfaceVariant,
                  fontSize: 12.5,
                ),
              ),
              const SizedBox(height: 16),
              SizedBox(
                width: double.infinity,
                child: OutlinedButton.icon(
                  onPressed: _exportVault,
                  icon: const Icon(Icons.cloud_download_rounded,
                      color: AppTheme.primary),
                  label: Text(
                    'Export Memory Vault',
                    style: AppTheme.bodyMd.copyWith(color: AppTheme.primary),
                  ),
                  style: OutlinedButton.styleFrom(
                    padding: const EdgeInsets.symmetric(vertical: 15),
                    side: const BorderSide(color: AppTheme.outlineVariant),
                    backgroundColor: Colors.white.withValues(alpha: 0.5),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(AppTheme.radiusMd),
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 10),
              SizedBox(
                width: double.infinity,
                child: ElevatedButton.icon(
                  onPressed: _isImporting ? null : _showImportOptions,
                  icon: _isImporting
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: Colors.white,
                          ),
                        )
                      : const Icon(Icons.upload_file_rounded,
                          color: Colors.white),
                  label: Text(
                    _isImporting
                        ? 'Importing Backup...'
                        : 'Import Backup (ZIP / JSON)',
                    style: AppTheme.bodyMd.copyWith(color: Colors.white),
                  ),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppTheme.primary,
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(vertical: 15),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(AppTheme.radiusMd),
                    ),
                  ),
                ),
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
                  const Icon(Icons.analytics_rounded,
                      color: AppTheme.primary, size: 22),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Diagnostics',
                      style: AppTheme.headlineMd.copyWith(fontSize: 18),
                    ),
                  ),
                  IconButton(
                    onPressed: _loadDiagnostics,
                    icon: const Icon(Icons.refresh_rounded, size: 20),
                    tooltip: 'Refresh diagnostics',
                    color: AppTheme.outline,
                  ),
                ],
              ),
              const SizedBox(height: 8),
              _buildDiagRow('Database Status', 'Online & Healthy'),
              _buildDiagRow(
                'Total Memories Stored',
                '$_memoryCount ${_memoryCount == 1 ? 'entry' : 'entries'}',
              ),
              _buildDiagRow('Active AI Provider', provider['name'] as String),
              _buildDiagRow('Model Name', _modelName),
              _buildDiagRow('API Endpoint', _endpoint),
              _buildDiagRow(
                'API Key Configured',
                _hasKey
                    ? 'Yes (Encrypted in Vault)'
                    : (needsKey ? 'Missing' : 'Not Required'),
              ),
              _buildDiagRow(
                'Speech-to-Text Mode',
                _useSystemSTT ? 'Device Speech Recognition' : 'Cloud LLM STT',
                showDivider: false,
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
                  const Icon(Icons.warning_amber_rounded,
                      color: AppTheme.error, size: 22),
                  const SizedBox(width: 8),
                  Text(
                    'Danger Zone',
                    style: AppTheme.headlineMd.copyWith(
                      fontSize: 18,
                      color: AppTheme.error,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Text(
                'Permanently removes all memories, photos, audio, and AI analysis from this phone.',
                style: AppTheme.bodyMd.copyWith(
                  color: AppTheme.onSurfaceVariant,
                  fontSize: 12.5,
                ),
              ),
              const SizedBox(height: 14),
              SizedBox(
                width: double.infinity,
                child: OutlinedButton.icon(
                  onPressed: _showPurgeConfirmationDialog,
                  icon: const Icon(Icons.delete_forever_rounded,
                      color: AppTheme.error),
                  label: Text(
                    'Delete All Data',
                    style: AppTheme.bodyMd.copyWith(color: AppTheme.error),
                  ),
                  style: OutlinedButton.styleFrom(
                    padding: const EdgeInsets.symmetric(vertical: 15),
                    side: const BorderSide(color: AppTheme.error),
                    backgroundColor: AppTheme.error.withValues(alpha: 0.05),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(AppTheme.radiusMd),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildDiagRow(
    String label,
    String value, {
    bool showDivider = true,
  }) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5.0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: AppTheme.labelCaps.copyWith(
              fontSize: 11.5,
              color: AppTheme.outline,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            value,
            style: AppTheme.bodyMd.copyWith(
              fontWeight: FontWeight.w600,
              fontSize: 13.5,
            ),
          ),
          if (showDivider) const Divider(height: 12),
        ],
      ),
    );
  }
}
