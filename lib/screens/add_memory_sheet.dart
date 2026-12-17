import 'dart:async';
import 'dart:io';
import 'dart:ui';
import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:record/record.dart';
import 'package:path_provider/path_provider.dart';
import 'package:uuid/uuid.dart';
import 'package:speech_to_text/speech_to_text.dart' as stt;
import 'package:intl/intl.dart';
import '../theme/app_theme.dart';
import '../models/memory.dart';
import '../database/db_helper.dart';
import '../services/home_widget_service.dart';
import '../services/llm_service.dart';
import '../services/location_context_service.dart';
import '../services/reminder_service.dart';
import '../utils/error_handler.dart';
import '../utils/input_validator.dart';
import '../utils/memory_links.dart';
import '../utils/memory_text_utils.dart';

class AddMemorySheet extends StatefulWidget {
  final VoidCallback onMemoryAdded;
  final Memory? memoryToEdit;
  final String? initialType;
  final String? initialContent;
  final List<File>? initialImages;
  final bool autoProcess;
  final List<String>? initialTags;
  final ValueChanged<Memory>? onOpenRelated;

  const AddMemorySheet({
    super.key,
    required this.onMemoryAdded,
    this.memoryToEdit,
    this.initialType,
    this.initialContent,
    this.initialImages,
    this.autoProcess = false,
    this.initialTags,
    this.onOpenRelated,
  });

  @override
  State<AddMemorySheet> createState() => _AddMemorySheetState();
}

class _AddMemorySheetState extends State<AddMemorySheet>
    with TickerProviderStateMixin {
  final _titleController = TextEditingController();
  final _contentController = TextEditingController();
  final _tagController = TextEditingController();
  final _aiSummaryController = TextEditingController();
  final _aiOcrController = TextEditingController();
  final _dbHelper = DBHelper();
  final _llmService = LLMService();
  final _imagePicker = ImagePicker();
  final _audioRecorder = AudioRecorder();
  final _audioPlayer = AudioPlayer();
  final stt.SpeechToText _speechToText = stt.SpeechToText();

  String _selectedType = 'text';
  List<File> _selectedImages = [];
  String? _voicePath;
  bool _isRecording = false;
  bool _isPlayingPreview = false;
  int _recordingSeconds = 0;
  Timer? _recordingTimer;
  StreamSubscription<void>? _playerCompleteSub;
  bool _isAnalyzing = false;
  bool _isTranscribing = false;
  bool _isStructuringVoice = false;
  bool _isEnhancingText = false;
  bool _isFetchingLocation = false;
  bool _isSaving = false;
  AIAnalysis? _aiAnalysis;
  bool _showAiSummaryField = false;
  bool _showAiOcrField = false;
  List<String> _tags = [];
  double? _latitude;
  double? _longitude;
  String? _locationName;
  String? _weatherSummary;
  DateTime? _reminderAt;
  List<Memory> _relatedMemories = [];
  bool _showFullTranscript = true;
  late AnimationController _pulseController;
  bool _speechEnabled = false;
  bool _useSystemSTT = true;
  bool _isFromShare = false;

  final FocusNode _contentFocusNode = FocusNode();

  bool get _canSave =>
      _titleController.text.trim().isNotEmpty ||
      _contentController.text.trim().isNotEmpty ||
      _selectedImages.isNotEmpty ||
      _voicePath != null;

  @override
  void initState() {
    super.initState();
    _pulseController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1200),
    );
    _contentFocusNode.addListener(() {
      if (mounted) setState(() {});
    });
    _titleController.addListener(() {
      if (mounted) setState(() {});
    });
    _contentController.addListener(() {
      if (mounted) setState(() {});
    });
    _playerCompleteSub = _audioPlayer.onPlayerComplete.listen((_) {
      if (mounted) setState(() => _isPlayingPreview = false);
    });

    _loadSTTSetting();
    _hydrateEditState();
    _hydrateInitialType();
    _hydrateSharedContent();
    if (widget.memoryToEdit == null) {
      _autoCaptureLocationIfEnabled();
    } else {
      _loadRelatedMemories(widget.memoryToEdit!);
    }
  }

  void _hydrateInitialType() {
    if (widget.initialType == null || widget.memoryToEdit != null) return;

    _selectedType = widget.initialType!;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      Future.delayed(const Duration(milliseconds: 260), () {
        if (!mounted) return;
        if (_selectedType == 'photo' || _selectedType == 'screenshot') {
          _pickImage(ImageSource.gallery);
        } else if (_selectedType == 'voice') {
          _toggleRecording();
        }
      });
    });
  }

  /// Pre-fill fields when opened from Android share sheet.
  void _hydrateSharedContent() {
    if (widget.memoryToEdit != null) return;
    final hasSharedContent = widget.initialContent != null ||
        (widget.initialImages != null && widget.initialImages!.isNotEmpty);
    if (!hasSharedContent) return;

    _isFromShare = true;

    // Pre-fill content
    if (widget.initialContent != null && widget.initialContent!.trim().isNotEmpty) {
      _contentController.text = widget.initialContent!.trim();
      // Auto-generate a title from shared text
      if (_titleController.text.trim().isEmpty) {
        _titleController.text = _titleFromText(widget.initialContent!);
      }
    }

    // Pre-fill images
    if (widget.initialImages != null && widget.initialImages!.isNotEmpty) {
      _selectedImages = List<File>.from(widget.initialImages!);
      final isScreenshot = _selectedImages.any(
        (f) => MemoryTextUtils.looksLikeScreenshot(f.path),
      );
      if (isScreenshot) {
        _selectedType = 'screenshot';
      }
    }

    // Pre-fill tags
    if (widget.initialTags != null) {
      for (final tag in widget.initialTags!) {
        final clean = InputValidator.sanitizeTag(tag);
        if (clean.isNotEmpty && !_tags.contains(clean)) {
          _tags.add(clean);
        }
      }
    }

    // Auto-trigger AI processing after a short delay
    if (widget.autoProcess) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        Future.delayed(const Duration(milliseconds: 400), () {
          if (!mounted) return;
          if (_selectedImages.isNotEmpty) {
            _analyzeImage();
          } else if (_contentController.text.trim().length >= 3) {
            _enhanceTextNote();
          }
        });
      });
    }
  }

  void _hydrateEditState() {
    final memory = widget.memoryToEdit;
    if (memory == null) return;

    _selectedType = memory.type.name;
    _titleController.text = memory.title;
    _contentController.text = _extractUserOnlyContent(memory);
    _tags = List<String>.from(memory.tags);
    _aiAnalysis = memory.aiAnalysis;
    _syncAiControllersFromAnalysis(memory.aiAnalysis);
    _latitude = memory.latitude;
    _longitude = memory.longitude;
    _locationName = memory.locationName;
    _weatherSummary = memory.weatherSummary;
    _reminderAt = memory.reminderAt;
    if (memory.aiAnalysis?.hasStructuredVoice == true) {
      _showFullTranscript = false;
    }

    if (memory.type == MemoryType.voice) {
      _voicePath = memory.mediaPath;
    } else if ((memory.type == MemoryType.photo ||
            memory.type == MemoryType.screenshot) &&
        memory.mediaPath != null) {
      _selectedImages = memory.mediaPaths
          .map((p) => File(p))
          .where((f) => f.existsSync())
          .toList();
    }
  }

  /// Removes legacy `\n\n---\n\n`-joined AI description / OCR blocks from
  /// `memory.content` so Edit Memory doesn't show the same text twice.
  String _extractUserOnlyContent(Memory memory) {
    final raw = memory.content.trim();
    final ai = memory.aiAnalysis;
    if (raw.isEmpty || ai == null) return raw;

    final rawDesc = ai.description.trim().toLowerCase();
    final cleanDesc = MemoryTextUtils.cleanDescription(
      ai.description,
      title: memory.title.trim(),
    ).toLowerCase();
    final rawOcr = ai.extractedText.trim().toLowerCase();

    final parts = raw.contains('\n\n---\n\n')
        ? raw
            .split('\n\n---\n\n')
            .map((p) => p.trim())
            .where((p) => p.isNotEmpty)
            .toList()
        : [raw];

    final userParts = parts.where((part) {
      final lower = part.toLowerCase();
      final isDesc = (rawDesc.isNotEmpty && lower == rawDesc) ||
          (cleanDesc.isNotEmpty && lower == cleanDesc);
      final isOcr = rawOcr.isNotEmpty && lower == rawOcr;
      return !isDesc && !isOcr;
    }).toList();

    return userParts.join('\n\n');
  }

  Future<void> _loadSTTSetting() async {
    try {
      final settings = await _dbHelper.getSettings();
      if (!mounted) return;
      setState(() {
        _useSystemSTT = (settings['use_system_stt'] ?? '1') == '1';
      });
    } catch (e) {
      debugPrint('Failed to load STT setting: $e');
    }
  }

  void _syncAiControllersFromAnalysis(AIAnalysis? analysis) {
    if (analysis == null) {
      _aiSummaryController.clear();
      _aiOcrController.clear();
      _showAiSummaryField = false;
      _showAiOcrField = false;
      return;
    }
    final noteLower = _contentController.text.trim().toLowerCase();
    final cleanSummary = MemoryTextUtils.cleanDescription(
      analysis.description,
      title: _titleController.text.trim(),
    ).trim();
    final ocrText = analysis.extractedText.trim();
    _aiSummaryController.text = cleanSummary;
    _aiOcrController.text = ocrText;
    _showAiSummaryField =
        cleanSummary.isNotEmpty && cleanSummary.toLowerCase() != noteLower;
    _showAiOcrField = ocrText.isNotEmpty && ocrText.toLowerCase() != noteLower;
  }

  @override
  void dispose() {
    _recordingTimer?.cancel();
    _playerCompleteSub?.cancel();
    _titleController.dispose();
    _contentController.dispose();
    _tagController.dispose();
    _aiSummaryController.dispose();
    _aiOcrController.dispose();
    _pulseController.dispose();
    _audioRecorder.dispose();
    _audioPlayer.dispose();
    _contentFocusNode.dispose();
    super.dispose();
  }

  Future<void> _pickImage(ImageSource source) async {
    try {
      if (source == ImageSource.gallery) {
        // Multi-select from gallery
        final pickedList = await _imagePicker.pickMultiImage(
          maxWidth: 1920,
          imageQuality: 85,
        );
        if (pickedList.isEmpty || !mounted) return;

        bool hasScreenshot = false;
        final newFiles = <File>[];
        for (final picked in pickedList) {
          if (MemoryTextUtils.looksLikeScreenshot(picked.path)) {
            hasScreenshot = true;
          }
          newFiles.add(File(picked.path));
        }

        setState(() {
          _selectedImages.addAll(newFiles);
          if (_selectedType == 'photo' || _selectedType == 'screenshot') {
            _selectedType = hasScreenshot ? 'screenshot' : 'photo';
          }
          _aiAnalysis = null;
        });
      } else {
        // Single capture from camera
        final picked = await _imagePicker.pickImage(
          source: source,
          maxWidth: 1920,
          imageQuality: 85,
        );
        if (picked == null || !mounted) return;

        setState(() {
          _selectedImages.add(File(picked.path));
          _aiAnalysis = null;
        });
      }
    } catch (e) {
      if (!mounted) return;
      ErrorHandler.showErrorSnackBar(
        context,
        message: ErrorHandler.getUserMessage(e),
      );
    }
  }

  Future<void> _analyzeImage() async {
    if (_selectedImages.isEmpty || _isAnalyzing) return;

    setState(() => _isAnalyzing = true);
    _pulseController.repeat(reverse: true);
    try {
      final analysis = await _llmService.analyzeImage(
        _selectedImages.first,
        _selectedType,
      );
      if (!mounted) return;
      if (_llmService.isFallbackAnalysis(analysis)) {
        ErrorHandler.showErrorSnackBar(
          context,
          message: _llmService.extractFallbackError(analysis),
          onRetry: _analyzeImage,
        );
        return;
      }
      setState(() {
        _aiAnalysis = analysis;
        if (_titleController.text.trim().isEmpty) {
          final rawCandidate =
              analysis.title.isNotEmpty ? analysis.title : analysis.description;
          final cleaned = MemoryTextUtils.cleanSubjectTitle(
            rawCandidate,
            userNote: _contentController.text.trim(),
            fallback: 'Untitled ${AppTheme.getMemoryTypeLabel(_selectedType)}',
          );
          _titleController.text = cleaned;
        }
        _syncAiControllersFromAnalysis(analysis);
        for (final tag in analysis.tags) {
          final clean = InputValidator.sanitizeTag(tag);
          if (clean.isNotEmpty && !_tags.contains(clean)) {
            _tags.add(clean);
          }
        }
      });
    } catch (e) {
      if (!mounted) return;
      ErrorHandler.showErrorSnackBar(
        context,
        message: ErrorHandler.getUserMessage(e),
        onRetry: _analyzeImage,
      );
    } finally {
      if (mounted) {
        setState(() => _isAnalyzing = false);
        if (!_isRecording) _pulseController.stop();
      }
    }
  }

  Future<void> _toggleRecording() async {
    if (_isTranscribing || _isSaving) return;

    if (_isRecording) {
      await _stopRecording();
      return;
    }

    try {
      final hasPermission = await _audioRecorder.hasPermission();
      if (!hasPermission) {
        _showSnack('Microphone permission is needed to record voice memories.');
        return;
      }

      if (_useSystemSTT) {
        try {
          if (!_speechEnabled) {
            _speechEnabled = await _speechToText.initialize(
              onStatus: (status) => debugPrint('Live STT status: $status'),
              onError: (error) => debugPrint('Live STT error: $error'),
            );
          }
        } catch (e) {
          debugPrint('Failed to initialize live speech recognition: $e');
          _speechEnabled = false;
        }
      }

      final dir = await getApplicationDocumentsDirectory();
      final path =
          '${dir.path}/voice_${DateTime.now().millisecondsSinceEpoch}.m4a';

      if (widget.memoryToEdit == null) {
        _contentController.clear();
      }

      await _audioRecorder.start(
        const RecordConfig(encoder: AudioEncoder.aacLc),
        path: path,
      );

      if (!mounted) return;
      _recordingTimer?.cancel();
      setState(() {
        _isRecording = true;
        _isPlayingPreview = false;
        _recordingSeconds = 0;
        _voicePath = path;
      });
      _recordingTimer = Timer.periodic(const Duration(seconds: 1), (_) {
        if (mounted && _isRecording) {
          setState(() => _recordingSeconds++);
        }
      });
      _pulseController.repeat(reverse: true);

      if (_useSystemSTT && _speechEnabled) {
        _speechToText.listen(
          onResult: (result) {
            if (!mounted || !_isRecording) return;
            setState(() {
              _contentController.text = result.recognizedWords;
              if (_titleController.text.trim().isEmpty) {
                _titleController.text = _titleFromText(result.recognizedWords);
              }
            });
          },
          listenOptions: stt.SpeechListenOptions(
            listenMode: stt.ListenMode.dictation,
            partialResults: true,
            cancelOnError: false,
          ),
        );
      }
    } catch (e) {
      if (!mounted) return;
      ErrorHandler.showErrorSnackBar(
        context,
        message: ErrorHandler.getUserMessage(e),
      );
    }
  }

  Future<void> _stopRecording() async {
    try {
      final path = await _audioRecorder.stop();
      if (_useSystemSTT && _speechEnabled) {
        await _speechToText.stop();
      }
      _recordingTimer?.cancel();
      _recordingTimer = null;
      _pulseController.stop();
      _pulseController.reset();

      if (!mounted) return;
      setState(() {
        _isRecording = false;
        _voicePath = path;
      });

      if (path != null &&
          (!_useSystemSTT || _contentController.text.trim().isEmpty)) {
        _transcribeVoice(path);
      }
    } catch (e) {
      _recordingTimer?.cancel();
      _recordingTimer = null;
      if (!mounted) return;
      setState(() => _isRecording = false);
      ErrorHandler.showErrorSnackBar(
        context,
        message: ErrorHandler.getUserMessage(e),
      );
    }
  }

  Future<void> _transcribeVoice(String path) async {
    if (_isTranscribing) return;

    setState(() => _isTranscribing = true);
    _pulseController.repeat(reverse: true);
    try {
      final file = File(path);
      if (!await file.exists()) {
        throw Exception('File not found');
      }

      final transcription = await _llmService.transcribeAudio(file);
      if (!mounted) return;
      setState(() {
        _contentController.text = transcription;
        if (_titleController.text.trim().isEmpty) {
          _titleController.text = _titleFromText(transcription);
        }
      });
      if (transcription.trim().length >= 20) {
        unawaited(_structureVoiceTranscript(silent: true));
      }
    } catch (e) {
      if (!mounted) return;
      ErrorHandler.showErrorSnackBar(
        context,
        message: 'Transcription failed. ${ErrorHandler.getUserMessage(e)}',
        onRetry: () => _transcribeVoice(path),
      );
    } finally {
      if (mounted) {
        setState(() => _isTranscribing = false);
        if (!_isRecording && !_isAnalyzing) _pulseController.stop();
      }
    }
  }

  void _changeType(String type) {
    if (_selectedType == type || _isRecording || _isSaving) return;
    setState(() {
      _selectedType = type;
      _aiAnalysis = null;
      if (type == 'text') {
        _selectedImages.clear();
        _voicePath = null;
      } else if (type == 'voice') {
        _selectedImages.clear();
      } else {
        _voicePath = null;
      }
    });
  }

  void _addTag() {
    final tag = InputValidator.sanitizeTag(_tagController.text);
    if (tag.isEmpty || _tags.contains(tag)) {
      _tagController.clear();
      return;
    }

    setState(() {
      _tags.add(tag);
      _tagController.clear();
    });
  }

  Future<void> _saveMemory() async {
    final title = InputValidator.sanitizeTitle(_titleController.text);
    final content = InputValidator.sanitizeContent(_contentController.text);
    final hasMedia = _selectedImages.isNotEmpty || _voicePath != null;

    if (title.trim().isEmpty && content.trim().isEmpty && !hasMedia) {
      _showSnack('Add text, media, or a recording before saving.');
      return;
    }

    setState(() => _isSaving = true);

    try {
      String? savedMediaPath;
      if (_selectedImages.isNotEmpty) {
        final savedPaths = <String>[];
        for (final img in _selectedImages) {
          savedPaths.add(await _copyImageToAppDirectory(img));
        }
        savedMediaPath = savedPaths.join('|');
      } else if (_voicePath != null) {
        final file = File(_voicePath!);
        if (await file.exists()) {
          savedMediaPath = _voicePath;
        }
      }

      final isEditing = widget.memoryToEdit != null;
      final typeLabel = AppTheme.getMemoryTypeLabel(_selectedType);
      final trimmedTitle = title.trim();
      final trimmedContent = content.trim();
      final resolvedTitle = trimmedTitle.isNotEmpty
          ? MemoryTextUtils.cleanSubjectTitle(
              trimmedTitle,
              fallback: trimmedTitle,
            )
          : MemoryTextUtils.cleanSubjectTitle(
              _aiAnalysis?.title.isNotEmpty == true
                  ? _aiAnalysis!.title
                  : (_aiAnalysis?.description ?? ''),
              userNote: trimmedContent,
              fallback: 'Untitled $typeLabel',
            );
      final editedSummary = _showAiSummaryField
          ? MemoryTextUtils.cleanDescription(
              _aiSummaryController.text.trim(),
              title: resolvedTitle,
            )
          : MemoryTextUtils.cleanDescription(
              _aiAnalysis?.description ?? '',
              title: resolvedTitle,
            );
      final editedOcr = _showAiOcrField
          ? _aiOcrController.text.trim()
          : (_aiAnalysis?.extractedText ?? '');
      final cleanedAnalysis = _aiAnalysis == null
          ? null
          : AIAnalysis(
              title: resolvedTitle,
              description: _aiAnalysis!.hasStructuredVoice
                  ? MemoryTextUtils.cleanDescription(
                      _aiAnalysis!.description,
                      title: resolvedTitle,
                    )
                  : editedSummary,
              extractedText: _aiAnalysis!.hasStructuredVoice
                  ? _aiAnalysis!.extractedText
                  : editedOcr,
              extractedUrls: _aiAnalysis!.extractedUrls,
              tags: _aiAnalysis!.tags,
              summary: _aiAnalysis!.summary,
              keyPoints: _aiAnalysis!.keyPoints,
              actionItems: _aiAnalysis!.actionItems,
            );
      final memory = Memory(
        id: isEditing ? widget.memoryToEdit!.id : const Uuid().v4(),
        type: MemoryType.fromJson(_selectedType),
        title: resolvedTitle,
        content: trimmedContent,
        mediaPath: savedMediaPath,
        aiAnalysis: cleanedAnalysis,
        tags: _tags
            .map(InputValidator.sanitizeTag)
            .where((tag) => tag.isNotEmpty)
            .toSet()
            .toList(),
        createdAt: isEditing ? widget.memoryToEdit!.createdAt : DateTime.now(),
        isPinned: isEditing ? widget.memoryToEdit!.isPinned : false,
        dontResurface: isEditing ? widget.memoryToEdit!.dontResurface : false,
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
      } else if (isEditing && widget.memoryToEdit?.reminderAt != null) {
        await ReminderService.instance.cancelReminder(memory.id);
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

  Future<String> _copyImageToAppDirectory(File source) async {
    final editPath = widget.memoryToEdit?.mediaPath;
    if (editPath != null && source.path == editPath) {
      return editPath;
    }

    if (!await source.exists()) {
      throw Exception('File not found');
    }

    final size = await source.length();
    const maxImageSize = 50 * 1024 * 1024;
    if (size > maxImageSize) {
      throw Exception('File too large');
    }

    final dir = await getApplicationDocumentsDirectory();
    final ext = source.path
        .split('.')
        .last
        .toLowerCase()
        .replaceAll(RegExp(r'[^a-z0-9]'), '');
    final safeExt = ext.isEmpty ? 'jpg' : ext;
    final newPath =
        '${dir.path}/img_${DateTime.now().millisecondsSinceEpoch}.$safeExt';
    await source.copy(newPath);
    return newPath;
  }

  String _compactTitle(String text) {
    final clean = InputValidator.sanitizeTitle(
      text,
    ).replaceAll(RegExp(r'\s+'), ' ').trim();
    if (clean.length <= 60) return clean;
    return '${clean.substring(0, 57).trim()}...';
  }

  String _titleFromText(String text) {
    final clean = InputValidator.sanitizeTitle(
      text,
    ).replaceAll(RegExp(r'\s+'), ' ').trim();
    if (clean.isEmpty) return '';
    final words = clean.split(' ');
    final title = words.take(6).join(' ');
    return title.length > 56 ? '${title.substring(0, 53).trim()}...' : title;
  }

  void _showSnack(String message) {
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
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
              maxHeight: media.size.height * 0.92,
            ),
            decoration: BoxDecoration(
              color: Colors.white.withOpacity(0.95),
              borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
              border: Border(
                top: BorderSide(
                  color: Colors.white.withOpacity(0.5),
                  width: 1,
                ),
              ),
              boxShadow: [
                BoxShadow(
                  color: AppTheme.primary.withOpacity(0.15),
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
                        _buildTypeSelector(),
                        const SizedBox(height: 16),
                        TextField(
                          controller: _titleController,
                          textInputAction: TextInputAction.next,
                          style: AppTheme.titleSm,
                          decoration: InputDecoration(
                            hintText: 'Title (optional)',
                            hintStyle: AppTheme.titleSm.copyWith(
                              color: AppTheme.onSurfaceVariant.withOpacity(0.7),
                            ),
                            border: InputBorder.none,
                            enabledBorder: InputBorder.none,
                            focusedBorder: InputBorder.none,
                            filled: false,
                            contentPadding: EdgeInsets.zero,
                          ),
                        ),
                        const SizedBox(height: 16),
                        if (_selectedType == 'text') _buildTextInput(),
                        if (_selectedType == 'voice') _buildVoiceRecorder(),
                        if (_selectedType == 'photo' ||
                            _selectedType == 'screenshot')
                          _buildImagePicker(),
                        const SizedBox(height: 16),
                        _buildContextAndReminderRow(),
                        if (_relatedMemories.isNotEmpty) ...[
                          const SizedBox(height: 16),
                          _buildRelatedMemoriesSection(),
                        ],
                        const SizedBox(height: 20),
                        _buildTagInput(),
                        const SizedBox(height: 28),
                        _buildSaveButton(),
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
          color: AppTheme.outlineVariant.withOpacity(0.5),
          borderRadius: BorderRadius.circular(1),
        ),
      ),
    );
  }

  Widget _buildHeader() {
    final editing = widget.memoryToEdit != null;
    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 8, 24, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                editing ? 'Edit Memory' : (_isFromShare ? 'Save Shared Content' : 'Capture Memory'),
                style: AppTheme.titleSm,
              ),
              Material(
                color: Colors.transparent,
                child: InkWell(
                  borderRadius: BorderRadius.circular(24),
                  hoverColor: AppTheme.surfaceVariant,
                  onTap: _isSaving ? null : () => Navigator.of(context).pop(),
                  child: const Padding(
                    padding: EdgeInsets.all(8.0),
                    child: Icon(Icons.close, size: 24, color: AppTheme.onSurface),
                  ),
                ),
              ),
            ],
          ),
          if (_isFromShare) ...[
            const SizedBox(height: 8),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
              decoration: BoxDecoration(
                color: AppTheme.secondary.withValues(alpha: 0.1),
                borderRadius: BorderRadius.circular(20),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.share_rounded, size: 14, color: AppTheme.secondary),
                  const SizedBox(width: 6),
                  Text(
                    'Shared from another app',
                    style: AppTheme.labelCaps.copyWith(
                      color: AppTheme.secondary,
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildTypeSelector() {
    final types = [
      {'key': 'text', 'icon': Icons.notes_rounded, 'label': 'Notes'},
      {'key': 'photo', 'icon': Icons.image_rounded, 'label': 'Image'},
      {'key': 'voice', 'icon': Icons.mic_rounded, 'label': 'Voice'},
    ];

    return GridView.count(
      padding: EdgeInsets.zero,
      crossAxisCount: 3,
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      mainAxisSpacing: 8,
      crossAxisSpacing: 8,
      childAspectRatio: 1.55,
      children: types.map((type) {
        final key = type['key'] as String;
        final isSelected = key == 'photo'
            ? (_selectedType == 'photo' || _selectedType == 'screenshot')
            : _selectedType == key;
        
        return Material(
          color: isSelected ? AppTheme.primaryContainer.withOpacity(0.1) : AppTheme.surface,
          borderRadius: BorderRadius.circular(12),
          child: InkWell(
            borderRadius: BorderRadius.circular(12),
            hoverColor: AppTheme.surfaceVariant,
            onTap: () => _changeType(key),
            child: Container(
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                  color: isSelected ? AppTheme.primaryContainer : Colors.transparent,
                  width: 2,
                ),
              ),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(
                    type['icon'] as IconData,
                    color: isSelected ? AppTheme.primary : AppTheme.onSurfaceVariant,
                    size: 22,
                  ),
                  const SizedBox(height: 6),
                  Text(
                    type['label'] as String,
                    style: AppTheme.labelCaps.copyWith(
                      color: isSelected ? AppTheme.primary : AppTheme.onSurfaceVariant,
                      fontSize: 11,
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      }).toList(),
    );
  }

  Widget _buildTextInput({bool showAiCard = true}) {
    final isFocused = _contentFocusNode.hasFocus;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Stack(
          children: [
            Container(
              constraints: const BoxConstraints(minHeight: 128),
              decoration: BoxDecoration(
                color: isFocused ? AppTheme.surfaceContainerLowest : AppTheme.surfaceContainerLow,
                borderRadius: BorderRadius.circular(12),
                border: Border(
                  bottom: BorderSide(
                    color: isFocused ? AppTheme.secondary : Colors.transparent,
                    width: 2,
                  ),
                ),
              ),
              padding: const EdgeInsets.all(16),
              child: TextField(
                controller: _contentController,
                focusNode: _contentFocusNode,
                minLines: 5,
                maxLines: null,
                style: AppTheme.bodyMd,
                decoration: InputDecoration(
                  hintText: 'What\'s on your mind?',
                  hintStyle: AppTheme.bodyMd.copyWith(
                    color: AppTheme.onSurfaceVariant.withOpacity(0.5),
                  ),
                  border: InputBorder.none,
                  enabledBorder: InputBorder.none,
                  focusedBorder: InputBorder.none,
                  filled: false,
                  contentPadding: EdgeInsets.zero,
                ),
              ),
            ),
            if (_isEnhancingText)
              Positioned(
                bottom: 12,
                right: 12,
                child: _buildAnalyzingBadge(),
              ),
          ],
        ),
        const SizedBox(height: 12),
        if (!_isEnhancingText && _aiAnalysis == null)
          ElevatedButton.icon(
            onPressed: _contentController.text.trim().length < 3
                ? null
                : _enhanceTextNote,
            icon: const Icon(Icons.auto_awesome, size: 18),
            label: const Text('Suggest title & tags'),
            style: ElevatedButton.styleFrom(
              backgroundColor: AppTheme.secondary,
              foregroundColor: Colors.white,
              disabledBackgroundColor: AppTheme.surfaceContainerHigh,
              disabledForegroundColor: AppTheme.outline,
              padding: const EdgeInsets.symmetric(vertical: 12),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
            ),
          ),
        if (showAiCard &&
            _aiAnalysis != null &&
            !_aiAnalysis!.hasStructuredVoice) ...[
          const SizedBox(height: 12),
          _buildAIResultCard(),
        ],
      ],
    );
  }

  Future<void> _enhanceTextNote() async {
    final text = _contentController.text.trim();
    if (text.isEmpty || _isEnhancingText) return;

    setState(() => _isEnhancingText = true);
    _pulseController.repeat(reverse: true);
    try {
      final analysis = await _llmService.enhanceTextNote(
        text,
        title: _titleController.text.trim(),
      );
      if (!mounted) return;
      if (_llmService.isFallbackAnalysis(analysis)) {
        ErrorHandler.showErrorSnackBar(
          context,
          message: _llmService.extractFallbackError(analysis),
          onRetry: _enhanceTextNote,
        );
        return;
      }
      setState(() {
        _aiAnalysis = analysis;
        // Auto-fill title if empty and AI returned something useful
        if (_titleController.text.trim().isEmpty &&
            analysis.description.isNotEmpty) {
          _titleController.text = _compactTitle(analysis.description);
        }
        // Merge AI-suggested tags
        for (final tag in analysis.tags) {
          final clean = InputValidator.sanitizeTag(tag);
          if (clean.isNotEmpty && !_tags.contains(clean)) {
            _tags.add(clean);
          }
        }
      });
    } catch (e) {
      if (!mounted) return;
      ErrorHandler.showErrorSnackBar(
        context,
        message: ErrorHandler.getUserMessage(e),
        onRetry: _enhanceTextNote,
      );
    } finally {
      if (mounted) {
        setState(() => _isEnhancingText = false);
        if (!_isRecording && !_isAnalyzing) _pulseController.stop();
      }
    }
  }

  Widget _buildAnalyzingBadge() {
    return AnimatedBuilder(
      animation: _pulseController,
      builder: (context, child) {
        return Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
          decoration: BoxDecoration(
            color: Colors.white.withOpacity(0.9),
            borderRadius: BorderRadius.circular(999),
            border: Border.all(
              color: AppTheme.secondary.withOpacity(0.2),
            ),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withOpacity(0.05),
                blurRadius: 8,
              ),
            ],
          ),
          child: Opacity(
            opacity: 0.6 + (_pulseController.value * 0.4),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(
                  Icons.auto_awesome,
                  size: 14,
                  color: AppTheme.secondary,
                ),
                const SizedBox(width: 6),
                Text(
                  'AI Analyzing...',
                  style: AppTheme.labelCaps.copyWith(
                    color: AppTheme.secondary,
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildVoiceRecorder() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          padding: const EdgeInsets.symmetric(vertical: 32),
          decoration: BoxDecoration(
            color: AppTheme.surfaceContainerLow,
            borderRadius: BorderRadius.circular(12),
          ),
          child: Column(
            children: [
              AnimatedBuilder(
                animation: _pulseController,
                builder: (context, child) {
                  return GestureDetector(
                    onTap: _isTranscribing ? null : _toggleRecording,
                    child: Container(
                      width: 64,
                      height: 64,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: _isRecording
                            ? AppTheme.typeVoice.withOpacity(
                                0.2 + _pulseController.value * 0.2,
                              )
                            : AppTheme.primary,
                        boxShadow: _isRecording
                            ? [
                                BoxShadow(
                                  color: AppTheme.typeVoice.withOpacity(0.4),
                                  blurRadius: 16 * _pulseController.value,
                                  spreadRadius: 8 * _pulseController.value,
                                )
                              ]
                            : [],
                      ),
                      child: Icon(
                        _isRecording ? Icons.stop : Icons.mic,
                        color: Colors.white,
                        size: 32,
                      ),
                    ),
                  );
                },
              ),
              const SizedBox(height: 16),
              if (_isRecording)
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    AnimatedBuilder(
                      animation: _pulseController,
                      builder: (context, child) {
                        return Container(
                          width: 8,
                          height: 8,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: Colors.red.withOpacity(
                              0.5 + (_pulseController.value * 0.5),
                            ),
                          ),
                        );
                      },
                    ),
                    const SizedBox(width: 8),
                    Text(
                      'Recording... ${_formatDuration(_recordingSeconds)}',
                      style: AppTheme.labelCaps.copyWith(color: AppTheme.error),
                    ),
                  ],
                )
              else if (_isTranscribing)
                Text(
                  'Transcribing...',
                  style: AppTheme.labelCaps.copyWith(color: AppTheme.typeVoice),
                )
              else if (_voicePath != null)
                Text(
                  _recordingSeconds > 0
                      ? 'Voice Note Recorded (${_formatDuration(_recordingSeconds)})'
                      : 'Voice Note Recorded',
                  style: AppTheme.labelCaps,
                )
              else
                Text(
                  'Tap to record',
                  style: AppTheme.labelCaps,
                ),
            ],
          ),
        ),
        if (!_isRecording && !_isTranscribing && _voicePath != null) ...[
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: _toggleVoicePreview,
                  icon: Icon(
                    _isPlayingPreview
                        ? Icons.stop_rounded
                        : Icons.play_arrow_rounded,
                  ),
                  label: Text(_isPlayingPreview ? 'Stop Preview' : 'Play Preview'),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: () => _transcribeVoice(_voicePath!),
                  icon: const Icon(Icons.auto_awesome),
                  label: const Text('Transcribe'),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: AppTheme.secondary,
                    side: const BorderSide(color: AppTheme.secondary),
                  ),
                ),
              ),
            ],
          ),
        ],
        if (_contentController.text.trim().isNotEmpty) ...[
          const SizedBox(height: 10),
          Align(
            alignment: Alignment.centerLeft,
            child: OutlinedButton.icon(
              onPressed: _isStructuringVoice
                  ? null
                  : () => _structureVoiceTranscript(silent: false),
              icon: _isStructuringVoice
                  ? const SizedBox(
                      width: 14,
                      height: 14,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.summarize_outlined, size: 17),
              label: Text(
                _isStructuringVoice
                    ? 'Structuring...'
                    : (_aiAnalysis?.hasStructuredVoice == true
                        ? 'Re-structure Voice Note'
                        : 'Structure with AI'),
              ),
            ),
          ),
        ],
        if (_aiAnalysis?.hasStructuredVoice == true) ...[
          const SizedBox(height: 12),
          _buildStructuredVoiceCard(_aiAnalysis!),
        ],
        const SizedBox(height: 16),
        if (_aiAnalysis?.hasStructuredVoice == true)
          InkWell(
            onTap: () =>
                setState(() => _showFullTranscript = !_showFullTranscript),
            borderRadius: BorderRadius.circular(8),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Row(
                children: [
                  Icon(
                    _showFullTranscript
                        ? Icons.expand_less_rounded
                        : Icons.expand_more_rounded,
                    size: 18,
                    color: AppTheme.primary,
                  ),
                  const SizedBox(width: 6),
                  Text(
                    _showFullTranscript
                        ? 'Hide full transcript'
                        : 'Show full transcript',
                    style: AppTheme.labelCaps.copyWith(
                      color: AppTheme.primary,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
              ),
            ),
          ),
        if (_aiAnalysis?.hasStructuredVoice != true || _showFullTranscript)
          _buildTextInput(),
      ],
    );
  }

  Widget _buildImagePicker() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (_selectedImages.isNotEmpty) ...[
          // Primary image preview (first image)
          Stack(
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(12),
                child: Image.file(
                  _selectedImages.first,
                  height: 240,
                  width: double.infinity,
                  fit: BoxFit.cover,
                  errorBuilder: (_, __, ___) => Container(
                    height: 240,
                    color: AppTheme.surfaceContainerLow,
                    child: const Center(
                      child: Icon(
                        Icons.broken_image,
                        color: AppTheme.outline,
                        size: 48,
                      ),
                    ),
                  ),
                ),
              ),
              if (_isAnalyzing)
                Positioned(
                  bottom: 12,
                  right: 12,
                  child: _buildAnalyzingBadge(),
                ),
              // Photo count badge
              if (_selectedImages.length > 1)
                Positioned(
                  top: 10,
                  left: 10,
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                    decoration: BoxDecoration(
                      color: Colors.black54,
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Text(
                      '${_selectedImages.length} photos',
                      style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w600),
                    ),
                  ),
                ),
            ],
          ),
          // Thumbnail strip for multiple images
          if (_selectedImages.length > 1) ...[
            const SizedBox(height: 10),
            SizedBox(
              height: 72,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                itemCount: _selectedImages.length,
                separatorBuilder: (_, __) => const SizedBox(width: 8),
                itemBuilder: (context, index) {
                  return Stack(
                    clipBehavior: Clip.none,
                    children: [
                      ClipRRect(
                        borderRadius: BorderRadius.circular(8),
                        child: Image.file(
                          _selectedImages[index],
                          width: 72,
                          height: 72,
                          fit: BoxFit.cover,
                          errorBuilder: (_, __, ___) => Container(
                            width: 72,
                            height: 72,
                            color: AppTheme.surfaceContainerLow,
                            child: const Icon(Icons.broken_image, size: 20, color: AppTheme.outline),
                          ),
                        ),
                      ),
                      // Remove button
                      Positioned(
                        top: -6,
                        right: -6,
                        child: GestureDetector(
                          onTap: () {
                            setState(() {
                              _selectedImages.removeAt(index);
                              _aiAnalysis = null;
                            });
                          },
                          child: Container(
                            width: 22,
                            height: 22,
                            decoration: BoxDecoration(
                              color: AppTheme.error,
                              shape: BoxShape.circle,
                              border: Border.all(color: Colors.white, width: 1.5),
                            ),
                            child: const Icon(Icons.close, size: 12, color: Colors.white),
                          ),
                        ),
                      ),
                    ],
                  );
                },
              ),
            ),
          ],
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(
                'Detected as:',
                style: AppTheme.bodyMd.copyWith(
                  fontSize: 12,
                  color: AppTheme.onSurfaceVariant,
                ),
              ),
              ChoiceChip(
                label: const Text('Photos'),
                selected: _selectedType == 'photo',
                onSelected: (_) => setState(() => _selectedType = 'photo'),
                visualDensity: VisualDensity.compact,
              ),
              ChoiceChip(
                label: const Text('Screenshots'),
                selected: _selectedType == 'screenshot',
                onSelected: (_) => setState(() => _selectedType = 'screenshot'),
                visualDensity: VisualDensity.compact,
              ),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: () => _pickImage(ImageSource.gallery),
                  icon: const Icon(Icons.add_photo_alternate, size: 18),
                  label: const Text('Add More'),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: () => _pickImage(ImageSource.camera),
                  icon: const Icon(Icons.camera_alt, size: 18),
                  label: const Text('Camera'),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          if (!_isAnalyzing && _aiAnalysis == null)
            ElevatedButton.icon(
              onPressed: _analyzeImage,
              icon: const Icon(Icons.auto_awesome),
              label: const Text('Analyze Image'),
              style: ElevatedButton.styleFrom(
                backgroundColor: AppTheme.secondary,
                foregroundColor: Colors.white,
              ),
            ),
        ] else ...[
          Row(
            children: [
              Expanded(
                child: Material(
                  color: AppTheme.surfaceContainerLow,
                  borderRadius: BorderRadius.circular(12),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(12),
                    onTap: () => _pickImage(ImageSource.gallery),
                    child: Container(
                      height: 120,
                      alignment: Alignment.center,
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          const Icon(Icons.photo_library, size: 32, color: AppTheme.primary),
                          const SizedBox(height: 8),
                          Text('Gallery', style: AppTheme.labelCaps),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Material(
                  color: AppTheme.surfaceContainerLow,
                  borderRadius: BorderRadius.circular(12),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(12),
                    onTap: () => _pickImage(ImageSource.camera),
                    child: Container(
                      height: 120,
                      alignment: Alignment.center,
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          const Icon(Icons.camera_alt, size: 32, color: AppTheme.primary),
                          const SizedBox(height: 8),
                          Text('Camera', style: AppTheme.labelCaps),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ],
        if (_aiAnalysis != null) ...[
          const SizedBox(height: 12),
          _buildAIResultCard(),
        ],
        const SizedBox(height: 16),
        _buildTextInput(showAiCard: false),
      ],
    );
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
          _showSnack('Location permission is needed to attach place & weather.');
        }
        return;
      }
      final ctx = await LocationContextService.instance.captureContext(
        onlyIfEnabled: false,
        includeWeather: true,
      );
      if (!mounted) return;
      if (ctx == null) {
        _showSnack('Could not determine location right now.');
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

  Future<void> _loadRelatedMemories(Memory target) async {
    try {
      final all = await _dbHelper.getMemories();
      final related = MemoryLinks.findRelatedMemories(target, all, limit: 3);
      if (!mounted) return;
      setState(() => _relatedMemories = related);
    } catch (_) {}
  }

  Future<void> _structureVoiceTranscript({required bool silent}) async {
    final transcript = _contentController.text.trim();
    if (transcript.isEmpty || _isStructuringVoice) return;

    setState(() => _isStructuringVoice = true);
    try {
      final analysis = await _llmService.structureVoiceTranscript(
        transcript,
        title: _titleController.text.trim(),
      );
      if (!mounted) return;
      setState(() {
        _aiAnalysis = analysis;
        if (_titleController.text.trim().isEmpty &&
            analysis.title.trim().isNotEmpty) {
          _titleController.text = analysis.title.trim();
        }
        for (final tag in analysis.tags) {
          final clean = InputValidator.sanitizeTag(tag);
          if (clean.isNotEmpty && !_tags.contains(clean)) {
            _tags.add(clean);
          }
        }
        _showFullTranscript = false;
      });
      if (!silent) {
        _showSnack('Voice note structured into summary & action items.');
      }
    } catch (e) {
      if (!mounted || silent) return;
      ErrorHandler.showErrorSnackBar(
        context,
        message: 'Could not structure voice note. ${ErrorHandler.getUserMessage(e)}',
        onRetry: () => _structureVoiceTranscript(silent: false),
      );
    } finally {
      if (mounted) setState(() => _isStructuringVoice = false);
    }
  }

  Future<void> _pickReminder() async {
    final now = DateTime.now();
    final tonight = DateTime(now.year, now.month, now.day, 20, 0);
    final tomorrowMorning = DateTime(now.year, now.month, now.day + 1, 9, 0);

    final selected = await showModalBottomSheet<DateTime?>(
      context: context,
      backgroundColor: AppTheme.surfaceContainerLowest,
      showDragHandle: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const ListTile(
              title: Text(
                'Set Reminder',
                style: TextStyle(fontWeight: FontWeight.w700),
              ),
            ),
            ListTile(
              leading: const Icon(Icons.timer_outlined),
              title: const Text('In 1 hour'),
              onTap: () => Navigator.of(ctx).pop(
                now.add(const Duration(hours: 1)),
              ),
            ),
            if (tonight.isAfter(now))
              ListTile(
                leading: const Icon(Icons.nightlight_round),
                title: const Text('Tonight at 8:00 PM'),
                onTap: () => Navigator.of(ctx).pop(tonight),
              ),
            ListTile(
              leading: const Icon(Icons.wb_sunny_outlined),
              title: const Text('Tomorrow at 9:00 AM'),
              onTap: () => Navigator.of(ctx).pop(tomorrowMorning),
            ),
            ListTile(
              leading: const Icon(Icons.event_rounded),
              title: const Text('Pick date & time...'),
              onTap: () async {
                final date = await showDatePicker(
                  context: ctx,
                  initialDate: _reminderAt ?? tomorrowMorning,
                  firstDate: now,
                  lastDate: now.add(const Duration(days: 365 * 5)),
                );
                if (date == null || !ctx.mounted) return;
                final time = await showTimePicker(
                  context: ctx,
                  initialTime: TimeOfDay.fromDateTime(
                    _reminderAt ?? tomorrowMorning,
                  ),
                );
                if (time == null || !ctx.mounted) return;
                Navigator.of(ctx).pop(
                  DateTime(date.year, date.month, date.day, time.hour, time.minute),
                );
              },
            ),
            if (_reminderAt != null)
              ListTile(
                leading: const Icon(Icons.clear_rounded, color: AppTheme.error),
                title: const Text(
                  'Clear reminder',
                  style: TextStyle(color: AppTheme.error),
                ),
                onTap: () => Navigator.of(ctx).pop(DateTime.fromMillisecondsSinceEpoch(0)),
              ),
          ],
        ),
      ),
    );

    if (selected == null || !mounted) return;
    if (selected.millisecondsSinceEpoch == 0) {
      setState(() => _reminderAt = null);
    } else {
      setState(() => _reminderAt = selected);
    }
  }

  Widget _buildContextAndReminderRow() {
    final locationLabel = [
      if (_locationName != null && _locationName!.trim().isNotEmpty)
        _locationName!.trim()
      else if (_latitude != null && _longitude != null)
        '${_latitude!.toStringAsFixed(2)}, ${_longitude!.toStringAsFixed(2)}',
      if (_weatherSummary != null && _weatherSummary!.trim().isNotEmpty)
        _weatherSummary!.trim(),
    ].join(' · ');

    final reminderLabel = _reminderAt != null
        ? DateFormat('MMM d, h:mm a').format(_reminderAt!)
        : null;

    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        InputChip(
          avatar: _isFetchingLocation
              ? const SizedBox(
                  width: 14,
                  height: 14,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : Icon(
                  Icons.location_on_outlined,
                  size: 16,
                  color: locationLabel.isNotEmpty
                      ? AppTheme.primary
                      : AppTheme.onSurfaceVariant,
                ),
          label: Text(
            locationLabel.isNotEmpty ? locationLabel : 'Add location',
            style: const TextStyle(fontSize: 12),
          ),
          onPressed: _isFetchingLocation ? null : _captureLocationNow,
          onDeleted: locationLabel.isNotEmpty
              ? () => setState(() {
                    _latitude = null;
                    _longitude = null;
                    _locationName = null;
                    _weatherSummary = null;
                  })
              : null,
        ),
        InputChip(
          avatar: Icon(
            reminderLabel != null
                ? Icons.notifications_active_rounded
                : Icons.notifications_none_rounded,
            size: 16,
            color: reminderLabel != null
                ? AppTheme.secondary
                : AppTheme.onSurfaceVariant,
          ),
          label: Text(
            reminderLabel ?? 'Add reminder',
            style: const TextStyle(fontSize: 12),
          ),
          onPressed: _pickReminder,
          onDeleted: reminderLabel != null
              ? () => setState(() => _reminderAt = null)
              : null,
        ),
      ],
    );
  }

  Widget _buildStructuredVoiceCard(AIAnalysis analysis) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppTheme.primary.withValues(alpha: 0.05),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppTheme.primary.withValues(alpha: 0.18)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.auto_awesome, size: 15, color: AppTheme.primary),
              const SizedBox(width: 6),
              Text(
                'Structured voice summary',
                style: AppTheme.labelCaps.copyWith(
                  color: AppTheme.primary,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
          if (analysis.summary.trim().isNotEmpty) ...[
            const SizedBox(height: 8),
            Text(
              analysis.summary.trim(),
              style: AppTheme.bodyMd.copyWith(fontWeight: FontWeight.w600),
            ),
          ],
          if (analysis.keyPoints.isNotEmpty) ...[
            const SizedBox(height: 10),
            Text(
              'Key points',
              style: AppTheme.labelCaps.copyWith(color: AppTheme.outline),
            ),
            const SizedBox(height: 4),
            ...analysis.keyPoints.map(
              (pt) => Padding(
                padding: const EdgeInsets.only(bottom: 3),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text('• ', style: TextStyle(fontWeight: FontWeight.bold)),
                    Expanded(child: Text(pt, style: AppTheme.bodyMd)),
                  ],
                ),
              ),
            ),
          ],
          if (analysis.actionItems.isNotEmpty) ...[
            const SizedBox(height: 10),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  'Action items',
                  style: AppTheme.labelCaps.copyWith(color: AppTheme.secondary),
                ),
                TextButton.icon(
                  onPressed: _pickReminder,
                  icon: const Icon(Icons.alarm_add_rounded, size: 14),
                  label: const Text('Remind me', style: TextStyle(fontSize: 11.5)),
                  style: TextButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                    padding: const EdgeInsets.symmetric(horizontal: 6),
                  ),
                ),
              ],
            ),
            ...analysis.actionItems.map(
              (item) => Padding(
                padding: const EdgeInsets.only(bottom: 3),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Icon(
                      Icons.check_box_outline_blank_rounded,
                      size: 15,
                      color: AppTheme.secondary,
                    ),
                    const SizedBox(width: 6),
                    Expanded(child: Text(item, style: AppTheme.bodyMd)),
                  ],
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildRelatedMemoriesSection() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            const Icon(Icons.hub_outlined, size: 16, color: AppTheme.primary),
            const SizedBox(width: 6),
            Text(
              'Related memories',
              style: AppTheme.labelCaps.copyWith(
                color: AppTheme.primary,
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 6,
          children: _relatedMemories.map((related) {
            return ActionChip(
              avatar: const Icon(Icons.link_rounded, size: 15),
              label: Text(
                related.title.isNotEmpty ? related.title : 'Memory',
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 12),
              ),
              onPressed: () {
                if (widget.onOpenRelated != null) {
                  Navigator.of(context).pop();
                  widget.onOpenRelated!(related);
                }
              },
            );
          }).toList(),
        ),
      ],
    );
  }

  Widget _buildAIResultCard() {
    final showSummary = _showAiSummaryField;
    final showOcr = _showAiOcrField;

    if (!showSummary && !showOcr) {
      return const SizedBox.shrink();
    }

    InputDecoration aiFieldDecoration(String hint) => InputDecoration(
          hintText: hint,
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
        );

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppTheme.secondary.withValues(alpha: 0.05),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppTheme.secondary.withValues(alpha: 0.2)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(
                Icons.auto_awesome,
                size: 16,
                color: AppTheme.secondary,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  showSummary ? 'AI summary' : 'Text in image',
                  style: AppTheme.labelCaps.copyWith(
                    color: AppTheme.secondary,
                    fontWeight: FontWeight.bold,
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
          if (showSummary) ...[
            const SizedBox(height: 10),
            TextField(
              controller: _aiSummaryController,
              minLines: 2,
              maxLines: 5,
              style: AppTheme.bodyMd.copyWith(
                color: AppTheme.onSurface,
                height: 1.45,
              ),
              decoration: aiFieldDecoration('Edit AI summary…'),
            ),
          ],
          if (showOcr) ...[
            if (showSummary) ...[
              const SizedBox(height: 12),
              Text(
                'Text in image',
                style: AppTheme.labelCaps.copyWith(
                  color: AppTheme.onSurfaceVariant,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 6),
            ] else
              const SizedBox(height: 10),
            TextField(
              controller: _aiOcrController,
              minLines: 3,
              maxLines: 10,
              style: AppTheme.bodyMd.copyWith(
                fontSize: 13.5,
                height: 1.45,
                color: AppTheme.onSurface,
              ),
              decoration: aiFieldDecoration('Edit extracted text…'),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildTagInput() {
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: [
          const Icon(Icons.local_offer, color: AppTheme.onTertiaryContainer, size: 20),
          const SizedBox(width: 12),
          ..._tags.map((tag) => Padding(
            padding: const EdgeInsets.only(right: 8),
            child: Chip(
              label: Text(tag),
              onDeleted: () => setState(() => _tags.remove(tag)),
              backgroundColor: AppTheme.tertiaryContainer.withOpacity(0.1),
              deleteIconColor: AppTheme.tertiaryContainer,
              labelStyle: AppTheme.labelCaps.copyWith(color: AppTheme.tertiaryContainer),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(8),
                side: const BorderSide(color: Colors.transparent),
              ),
            ),
          )),
          InkWell(
            borderRadius: BorderRadius.circular(8),
            onTap: () {
              showDialog(
                context: context,
                builder: (context) {
                  return AlertDialog(
                    title: const Text('Add Tag'),
                    content: TextField(
                      controller: _tagController,
                      decoration: const InputDecoration(hintText: 'Enter tag name'),
                      autofocus: true,
                      onSubmitted: (_) {
                        _addTag();
                        Navigator.pop(context);
                      },
                    ),
                    actions: [
                      TextButton(
                        onPressed: () => Navigator.pop(context),
                        child: const Text('Cancel'),
                      ),
                      TextButton(
                        onPressed: () {
                          _addTag();
                          Navigator.pop(context);
                        },
                        child: const Text('Add'),
                      ),
                    ],
                  );
                },
              );
            },
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(8),
                border: Border.all(
                  color: AppTheme.outlineVariant,
                  style: BorderStyle.solid, 
                ), 
              ),
              child: Row(
                children: [
                  const Icon(Icons.add, size: 16, color: AppTheme.onSurfaceVariant),
                  const SizedBox(width: 4),
                  Text('Tag', style: AppTheme.labelCaps.copyWith(color: AppTheme.onSurfaceVariant)),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  String _formatDuration(int totalSeconds) {
    final minutes = (totalSeconds ~/ 60).toString().padLeft(2, '0');
    final seconds = (totalSeconds % 60).toString().padLeft(2, '0');
    return '$minutes:$seconds';
  }

  Future<void> _toggleVoicePreview() async {
    final path = _voicePath;
    if (path == null) return;
    try {
      if (_isPlayingPreview) {
        await _audioPlayer.stop();
        if (mounted) setState(() => _isPlayingPreview = false);
      } else {
        await _audioPlayer.play(DeviceFileSource(path));
        if (mounted) setState(() => _isPlayingPreview = true);
      }
    } catch (e) {
      if (!mounted) return;
      ErrorHandler.showErrorSnackBar(
        context,
        message: ErrorHandler.getUserMessage(e),
      );
    }
  }

  Widget _buildSaveButton() {
    final enabled = !_isSaving && _canSave;
    return InkWell(
      onTap: enabled ? _saveMemory : null,
      borderRadius: BorderRadius.circular(12),
      child: Container(
        height: 56,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(12),
          gradient: enabled ? AppTheme.fabGradient : null,
          color: enabled ? null : AppTheme.surfaceContainerHigh,
          boxShadow: enabled
              ? [
                  BoxShadow(
                    color: AppTheme.primary.withValues(alpha: 0.2),
                    blurRadius: 20,
                    offset: const Offset(0, 4),
                  ),
                ]
              : [],
        ),
        child: Center(
          child: _isSaving
              ? const SizedBox(
                  width: 24,
                  height: 24,
                  child: CircularProgressIndicator(
                    color: Colors.white,
                    strokeWidth: 2,
                  ),
                )
              : Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(
                      Icons.save,
                      color: enabled ? Colors.white : AppTheme.outline,
                      size: 20,
                    ),
                    const SizedBox(width: 8),
                    Text(
                      'Save',
                      style: AppTheme.titleSm.copyWith(
                        color: enabled ? Colors.white : AppTheme.outline,
                      ),
                    ),
                  ],
                ),
        ),
      ),
    );
  }
}
