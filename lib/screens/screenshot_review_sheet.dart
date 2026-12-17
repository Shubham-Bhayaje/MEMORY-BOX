import 'dart:async';
import 'dart:io';
import 'dart:ui';
import 'package:flutter/material.dart';
import 'package:uuid/uuid.dart';
import '../theme/app_theme.dart';
import '../models/memory.dart';
import '../database/db_helper.dart';
import '../services/home_widget_service.dart';
import '../services/llm_service.dart';
import '../services/location_context_service.dart';
import '../services/reminder_service.dart';
import '../utils/error_handler.dart';
import '../utils/input_validator.dart';
import '../utils/memory_text_utils.dart';
import '../widgets/image_crop_dialog.dart';
import '../widgets/memory_context_chips.dart';

/// A dedicated bottom sheet for reviewing auto-detected screenshots.
/// Shows the screenshot preview, runs AI analysis automatically,
/// asks for additional context, and saves with one tap.
class ScreenshotReviewSheet extends StatefulWidget {
  final File screenshotFile;
  final VoidCallback onMemoryAdded;

  const ScreenshotReviewSheet({
    super.key,
    required this.screenshotFile,
    required this.onMemoryAdded,
  });

  @override
  State<ScreenshotReviewSheet> createState() => _ScreenshotReviewSheetState();
}

class _ScreenshotReviewSheetState extends State<ScreenshotReviewSheet>
    with SingleTickerProviderStateMixin {
  final _contextController = TextEditingController();
  final _titleController = TextEditingController();
  final _aiSummaryController = TextEditingController();
  final _aiOcrController = TextEditingController();
  final _dbHelper = DBHelper();
  final _llmService = LLMService();

  bool _isAnalyzing = false;
  bool _isSaving = false;
  bool _isFetchingLocation = false;
  bool _hasCropped = false;
  bool _showAiSummaryField = false;
  bool _showAiOcrField = false;
  late File _currentFile;
  AIAnalysis? _aiAnalysis;
  final List<String> _tags = ['screenshot', 'auto-captured'];
  double? _latitude;
  double? _longitude;
  String? _locationName;
  String? _weatherSummary;
  DateTime? _reminderAt;
  late AnimationController _pulseController;
  String? _analysisError;

  @override
  void initState() {
    super.initState();
    _currentFile = widget.screenshotFile;
    _pulseController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1200),
    );
    // Do NOT auto-send screenshots to AI — let the user crop or inspect first.
    _autoCaptureLocationIfEnabled();
  }

  Future<void> _autoCaptureLocationIfEnabled() async {
    try {
      final ctx = await LocationContextService.instance.captureContext(
        onlyIfEnabled: true,
        includeWeather: true,
      );
      if (!mounted || ctx == null) return;
      setState(() {
        _latitude = ctx.latitude;
        _longitude = ctx.longitude;
        _locationName = ctx.locationName;
        _weatherSummary = ctx.weatherSummary;
      });
    } catch (_) {}
  }

  Future<void> _captureLocationNow() async {
    setState(() => _isFetchingLocation = true);
    try {
      var hasPerm = await LocationContextService.instance.hasPermission();
      if (!hasPerm) {
        hasPerm = await LocationContextService.instance.requestPermission();
      }
      if (!hasPerm) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text(
                'Location permission is needed to attach place & weather.',
              ),
            ),
          );
        }
        return;
      }
      final ctx = await LocationContextService.instance.captureContext(
        onlyIfEnabled: false,
        includeWeather: true,
      );
      if (!mounted) return;
      if (ctx == null) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Could not determine location right now.'),
          ),
        );
        return;
      }
      setState(() {
        _latitude = ctx.latitude;
        _longitude = ctx.longitude;
        _locationName = ctx.locationName;
        _weatherSummary = ctx.weatherSummary;
      });
    } finally {
      if (mounted) setState(() => _isFetchingLocation = false);
    }
  }

  Future<void> _pickReminder() async {
    final selected = await showMemoryReminderPicker(
      context,
      currentReminder: _reminderAt,
    );
    if (selected == null || !mounted) return;
    setState(() {
      _reminderAt = selected.millisecondsSinceEpoch == 0 ? null : selected;
    });
  }

  @override
  void dispose() {
    _contextController.dispose();
    _titleController.dispose();
    _aiSummaryController.dispose();
    _aiOcrController.dispose();
    _pulseController.dispose();
    super.dispose();
  }

  Future<void> _openCropper() async {
    final cropped = await Navigator.of(context).push<File>(
      MaterialPageRoute(
        fullscreenDialog: true,
        builder: (_) => ImageCropDialog(imageFile: _currentFile),
      ),
    );
    if (cropped == null || !mounted) return;
    setState(() {
      _currentFile = cropped;
      _hasCropped = true;
      // Clear any previous AI output since the image changed.
      _aiAnalysis = null;
      _analysisError = null;
    });
  }

  Future<void> _autoAnalyze() async {
    if (_isAnalyzing) return;
    setState(() {
      _isAnalyzing = true;
      _analysisError = null;
    });
    _pulseController.repeat(reverse: true);

    try {
      final analysis = await _llmService.analyzeImage(
        _currentFile,
        'screenshot',
      );
      if (!mounted) return;
      if (_llmService.isFallbackAnalysis(analysis)) {
        setState(() {
          _aiAnalysis = null;
          _isAnalyzing = false;
          _analysisError = _llmService.extractFallbackError(analysis);
        });
        _pulseController.stop();
        return;
      }
      setState(() {
        _aiAnalysis = analysis;
        _isAnalyzing = false;
        final summary = analysis.description.trim();
        final ocr = analysis.extractedText.trim();
        _aiSummaryController.text = summary;
        _aiOcrController.text = ocr;
        _showAiSummaryField = summary.isNotEmpty;
        _showAiOcrField = ocr.isNotEmpty;
        // Prefer user's own note; otherwise use short subject title.
        if (_titleController.text.trim().isEmpty) {
          final rawCandidate =
              analysis.title.isNotEmpty ? analysis.title : analysis.description;
          final cleaned = MemoryTextUtils.cleanSubjectTitle(
            rawCandidate,
            userNote: _contextController.text.trim(),
            fallback: '',
          );
          if (cleaned.isNotEmpty) {
            _titleController.text = cleaned;
          }
        }
        // Merge AI tags
        for (final tag in analysis.tags) {
          final clean = InputValidator.sanitizeTag(tag);
          if (clean.isNotEmpty && !_tags.contains(clean)) {
            _tags.add(clean);
          }
        }
      });
      _pulseController.stop();
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isAnalyzing = false;
        _analysisError = ErrorHandler.getUserMessage(e);
      });
      _pulseController.stop();
    }
  }

  Future<void> _saveScreenshot() async {
    if (_isSaving) return;
    setState(() => _isSaving = true);

    try {
      final typedTitle = InputValidator.sanitizeTitle(_titleController.text);
      final userContext = InputValidator.sanitizeContent(_contextController.text);

      final resolvedTitle = typedTitle.isNotEmpty
          ? MemoryTextUtils.cleanSubjectTitle(
              typedTitle,
              fallback: 'Auto-captured Screenshot',
            )
          : MemoryTextUtils.cleanSubjectTitle(
              _aiAnalysis?.title.isNotEmpty == true
                  ? _aiAnalysis!.title
                  : (_aiAnalysis?.description ?? ''),
              userNote: userContext,
              fallback: 'Auto-captured Screenshot',
            );

      // Keep only the user's own context in `content`; AI summary and OCR live in `aiAnalysis`.
      final content = userContext;

      final cleanedAnalysis = _aiAnalysis == null
          ? null
          : AIAnalysis(
              title: resolvedTitle,
              description: MemoryTextUtils.cleanDescription(
                _showAiSummaryField
                    ? _aiSummaryController.text.trim()
                    : _aiAnalysis!.description,
                title: resolvedTitle,
              ),
              extractedText: _showAiOcrField
                  ? _aiOcrController.text.trim()
                  : _aiAnalysis!.extractedText,
              extractedUrls: _aiAnalysis!.extractedUrls,
              tags: _aiAnalysis!.tags,
            );

      final memory = Memory(
        id: const Uuid().v4(),
        type: MemoryType.screenshot,
        title: resolvedTitle,
        content: content,
        mediaPath: _currentFile.path,
        aiAnalysis: cleanedAnalysis,
        tags: _tags
            .map(InputValidator.sanitizeTag)
            .where((t) => t.isNotEmpty)
            .toSet()
            .toList(),
        createdAt: DateTime.now(),
        latitude: _latitude,
        longitude: _longitude,
        locationName: _locationName,
        weatherSummary: _weatherSummary,
        reminderAt: _reminderAt,
      );

      await _dbHelper.insertMemory(memory);
      if (memory.reminderAt != null) {
        await ReminderService.instance.scheduleReminder(
          memoryId: memory.id,
          title: memory.title,
          reminderAt: memory.reminderAt!,
        );
      }
      unawaited(HomeWidgetService.instance.refreshWidget());
      widget.onMemoryAdded();

      if (mounted) {
        Navigator.of(context).pop();
      }
    } catch (e) {
      if (!mounted) return;
      ErrorHandler.showErrorSnackBar(
        context,
        message: ErrorHandler.getUserMessage(e),
      );
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  @override
  Widget build(BuildContext ctx) {
    final media = MediaQuery.of(ctx);
    final keyboardInset = media.viewInsets.bottom;
    final navBarInset = keyboardInset > 0 ? 0.0 : media.padding.bottom;

    return Padding(
      padding: EdgeInsets.only(bottom: keyboardInset),
      child: ClipRRect(
        borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: 12, sigmaY: 12),
          child: Container(
            constraints: BoxConstraints(
              maxHeight: media.size.height * 0.88,
            ),
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.95),
              borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
              border: Border(
                top: BorderSide(
                  color: Colors.white.withValues(alpha: 0.5),
                  width: 1,
                ),
              ),
              boxShadow: [
                BoxShadow(
                  color: AppTheme.primary.withValues(alpha: 0.15),
                  blurRadius: 32,
                  offset: const Offset(0, -8),
                ),
              ],
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                _buildDragHandle(),
                _buildHeader(),
                Expanded(
                  child: SingleChildScrollView(
                    padding: EdgeInsets.fromLTRB(24, 0, 24, 24 + navBarInset),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        _buildScreenshotPreview(),
                        const SizedBox(height: 16),
                        _buildAnalysisSection(),
                        const SizedBox(height: 16),
                        _buildTitleField(),
                        const SizedBox(height: 16),
                        _buildContextField(),
                        const SizedBox(height: 12),
                        MemoryContextChips(
                          latitude: _latitude,
                          longitude: _longitude,
                          locationName: _locationName,
                          weatherSummary: _weatherSummary,
                          reminderAt: _reminderAt,
                          isFetchingLocation: _isFetchingLocation,
                          onAddLocation: _captureLocationNow,
                          onClearLocation: () => setState(() {
                            _latitude = null;
                            _longitude = null;
                            _locationName = null;
                            _weatherSummary = null;
                          }),
                          onPickReminder: _pickReminder,
                          onClearReminder: () =>
                              setState(() => _reminderAt = null),
                        ),
                        const SizedBox(height: 12),
                        _buildTagChips(),
                        const SizedBox(height: 24),
                        _buildActions(),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildDragHandle() {
    return Center(
      child: Container(
        margin: const EdgeInsets.only(top: 12, bottom: 8),
        width: 12,
        height: 1.5,
        decoration: BoxDecoration(
          color: AppTheme.outlineVariant.withValues(alpha: 0.5),
          borderRadius: BorderRadius.circular(1),
        ),
      ),
    );
  }

  Widget _buildHeader() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 8, 24, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text('Screenshot Detected', style: AppTheme.titleSm),
              Material(
                color: Colors.transparent,
                child: InkWell(
                  borderRadius: BorderRadius.circular(24),
                  onTap: _isSaving ? null : () => Navigator.of(context).pop(),
                  child: const Padding(
                    padding: EdgeInsets.all(8.0),
                    child: Icon(Icons.close, size: 24, color: AppTheme.onSurface),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
            decoration: BoxDecoration(
              color: AppTheme.warning.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(20),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.screenshot_monitor_rounded,
                    size: 14, color: AppTheme.warning),
                const SizedBox(width: 6),
                Flexible(
                  child: Text(
                    _isAnalyzing
                        ? 'Analyzing screenshot...'
                        : (_hasCropped
                            ? 'Cropped · Tap Analyze for AI'
                            : 'Review or crop before AI'),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppTheme.labelCaps.copyWith(
                      color: AppTheme.warning,
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildScreenshotPreview() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(16),
          child: Container(
            constraints: const BoxConstraints(maxHeight: 240),
            width: double.infinity,
            decoration: BoxDecoration(
              color: AppTheme.surfaceContainerLow,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(
                color: AppTheme.outlineVariant.withValues(alpha: 0.3),
              ),
            ),
            child: Image.file(
              _currentFile,
              key: ValueKey(_currentFile.path),
              fit: BoxFit.contain,
              errorBuilder: (_, __, ___) => const Center(
                child: Padding(
                  padding: EdgeInsets.all(32),
                  child: Icon(Icons.broken_image_rounded,
                      size: 48, color: AppTheme.outline),
                ),
              ),
            ),
          ),
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            Expanded(
              child: OutlinedButton.icon(
                onPressed: (_isAnalyzing || _isSaving) ? null : _openCropper,
                icon: const Icon(Icons.crop_rounded, size: 18),
                label: Text(_hasCropped ? 'Crop again' : 'Crop'),
                style: OutlinedButton.styleFrom(
                  padding: const EdgeInsets.symmetric(vertical: 10),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
                ),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: ElevatedButton.icon(
                onPressed: (_isAnalyzing || _isSaving) ? null : _autoAnalyze,
                icon: const Icon(Icons.auto_awesome, size: 18),
                label: Text(
                  _aiAnalysis == null ? 'Analyze with AI' : 'Re-analyze',
                ),
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppTheme.secondary,
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(vertical: 10),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildAnalysisSection() {
    if (_isAnalyzing) {
      return AnimatedBuilder(
        animation: _pulseController,
        builder: (context, child) {
          return Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: AppTheme.secondary.withValues(
                  alpha: 0.05 + (_pulseController.value * 0.05)),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                color: AppTheme.secondary.withValues(alpha: 0.2),
              ),
            ),
            child: Row(
              children: [
                SizedBox(
                  width: 20,
                  height: 20,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: AppTheme.secondary,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    'AI is analyzing your screenshot...',
                    style: AppTheme.bodyMd.copyWith(
                      color: AppTheme.secondary,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ),
              ],
            ),
          );
        },
      );
    }

    if (_analysisError != null) {
      return Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: Colors.red.withValues(alpha: 0.05),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: Colors.red.withValues(alpha: 0.2)),
        ),
        child: Row(
          children: [
            const Icon(Icons.error_outline, size: 20, color: Colors.red),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                _analysisError!,
                style: AppTheme.bodyMd.copyWith(color: Colors.red),
              ),
            ),
            const SizedBox(width: 8),
            TextButton(
              onPressed: _autoAnalyze,
              child: const Text('Retry'),
            ),
          ],
        ),
      );
    }

    if (_aiAnalysis != null) {
      return Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: AppTheme.success.withValues(alpha: 0.06),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: AppTheme.success.withValues(alpha: 0.2),
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.auto_awesome, size: 18, color: AppTheme.success),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'AI Analysis Complete',
                    style: AppTheme.labelCaps.copyWith(
                      color: AppTheme.success,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                const Icon(
                  Icons.edit_outlined,
                  size: 14,
                  color: AppTheme.outline,
                ),
                const SizedBox(width: 4),
                Text(
                  'Editable',
                  style: AppTheme.bodyMd.copyWith(
                    fontSize: 11.5,
                    color: AppTheme.outline,
                  ),
                ),
              ],
            ),
            if (_showAiSummaryField) ...[
              const SizedBox(height: 10),
              Text(
                'AI summary',
                style: AppTheme.labelCaps.copyWith(
                  color: AppTheme.onSurfaceVariant,
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 6),
              TextField(
                controller: _aiSummaryController,
                minLines: 2,
                maxLines: 5,
                style: AppTheme.bodyMd.copyWith(
                  color: AppTheme.onSurface,
                  height: 1.45,
                ),
                decoration: InputDecoration(
                  hintText: 'Edit AI summary…',
                  hintStyle: AppTheme.bodyMd.copyWith(color: AppTheme.outline),
                  filled: true,
                  fillColor: AppTheme.surfaceContainerLowest,
                  contentPadding: const EdgeInsets.all(12),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(8),
                    borderSide: BorderSide(
                      color: AppTheme.outlineVariant.withValues(alpha: 0.6),
                    ),
                  ),
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(8),
                    borderSide: BorderSide(
                      color: AppTheme.outlineVariant.withValues(alpha: 0.6),
                    ),
                  ),
                  focusedBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(8),
                    borderSide: const BorderSide(color: AppTheme.secondary),
                  ),
                ),
              ),
            ],
            if (_showAiOcrField) ...[
              const SizedBox(height: 10),
              Text(
                'Text in image',
                style: AppTheme.labelCaps.copyWith(
                  color: AppTheme.onSurfaceVariant,
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 6),
              TextField(
                controller: _aiOcrController,
                minLines: 3,
                maxLines: 8,
                style: AppTheme.bodyMd.copyWith(
                  fontSize: 13.5,
                  height: 1.45,
                  color: AppTheme.onSurface,
                ),
                decoration: InputDecoration(
                  hintText: 'Edit extracted text…',
                  hintStyle: AppTheme.bodyMd.copyWith(color: AppTheme.outline),
                  filled: true,
                  fillColor: AppTheme.surfaceContainerLowest,
                  contentPadding: const EdgeInsets.all(12),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(8),
                    borderSide: BorderSide(
                      color: AppTheme.outlineVariant.withValues(alpha: 0.6),
                    ),
                  ),
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(8),
                    borderSide: BorderSide(
                      color: AppTheme.outlineVariant.withValues(alpha: 0.6),
                    ),
                  ),
                  focusedBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(8),
                    borderSide: const BorderSide(color: AppTheme.secondary),
                  ),
                ),
              ),
            ],
            if (_aiAnalysis!.extractedUrls.isNotEmpty) ...[
              const SizedBox(height: 8),
              Wrap(
                spacing: 6,
                children: _aiAnalysis!.extractedUrls.map((url) {
                  return Chip(
                    avatar: const Icon(Icons.link, size: 14),
                    label: Text(
                      url.length > 30 ? '${url.substring(0, 30)}...' : url,
                      style: const TextStyle(fontSize: 11),
                    ),
                    materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    visualDensity: VisualDensity.compact,
                  );
                }).toList(),
              ),
            ],
          ],
        ),
      );
    }

    return const SizedBox.shrink();
  }

  Widget _buildTitleField() {
    return TextField(
      controller: _titleController,
      textInputAction: TextInputAction.next,
      style: AppTheme.titleSm,
      decoration: InputDecoration(
        hintText: 'Title',
        hintStyle: AppTheme.titleSm.copyWith(
          color: AppTheme.onSurfaceVariant.withValues(alpha: 0.5),
        ),
        border: InputBorder.none,
        enabledBorder: InputBorder.none,
        focusedBorder: InputBorder.none,
        filled: false,
        contentPadding: EdgeInsets.zero,
      ),
    );
  }

  Widget _buildContextField() {
    return Container(
      decoration: BoxDecoration(
        color: AppTheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(12),
      ),
      padding: const EdgeInsets.all(16),
      child: TextField(
        controller: _contextController,
        minLines: 2,
        maxLines: 4,
        style: AppTheme.bodyMd,
        decoration: InputDecoration(
          hintText: 'Add context — what\'s this about? (optional)',
          hintStyle: AppTheme.bodyMd.copyWith(
            color: AppTheme.onSurfaceVariant.withValues(alpha: 0.5),
          ),
          border: InputBorder.none,
          enabledBorder: InputBorder.none,
          focusedBorder: InputBorder.none,
          filled: false,
          contentPadding: EdgeInsets.zero,
          prefixIcon: Padding(
            padding: const EdgeInsets.only(right: 8),
            child: Icon(Icons.edit_note_rounded,
                size: 22, color: AppTheme.onSurfaceVariant.withValues(alpha: 0.5)),
          ),
          prefixIconConstraints: const BoxConstraints(minWidth: 30, minHeight: 20),
        ),
      ),
    );
  }

  Widget _buildTagChips() {
    return Wrap(
      spacing: 6,
      runSpacing: 6,
      children: _tags.map((tag) {
        return Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
          decoration: BoxDecoration(
            color: AppTheme.primaryContainer.withValues(alpha: 0.12),
            borderRadius: BorderRadius.circular(20),
          ),
          child: Text(
            '#$tag',
            style: AppTheme.labelCaps.copyWith(
              color: AppTheme.primary,
              fontSize: 11,
            ),
          ),
        );
      }).toList(),
    );
  }

  Widget _buildActions() {
    return Row(
      children: [
        Expanded(
          child: OutlinedButton(
            onPressed: _isSaving ? null : () => Navigator.of(context).pop(),
            style: OutlinedButton.styleFrom(
              padding: const EdgeInsets.symmetric(vertical: 14),
              side: const BorderSide(color: AppTheme.outline),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
            ),
            child: const Text('Dismiss'),
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          flex: 2,
          child: ElevatedButton.icon(
            onPressed: (_isSaving || _isAnalyzing) ? null : _saveScreenshot,
            icon: _isSaving
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(
                        strokeWidth: 2, color: Colors.white),
                  )
                : const Icon(Icons.save_rounded, size: 20),
            label: Text(_isSaving ? 'Saving...' : 'Save'),
            style: ElevatedButton.styleFrom(
              backgroundColor: AppTheme.primary,
              foregroundColor: Colors.white,
              disabledBackgroundColor: AppTheme.surfaceContainerHigh,
              disabledForegroundColor: AppTheme.outline,
              padding: const EdgeInsets.symmetric(vertical: 14),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
            ),
          ),
        ),
      ],
    );
  }
}
