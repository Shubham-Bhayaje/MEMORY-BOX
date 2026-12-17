import 'dart:convert';

enum MemoryType {
  text,
  voice,
  photo,
  screenshot;

  String toJson() => name;
  static MemoryType fromJson(String value) => MemoryType.values.byName(value);
}

class AIAnalysis {
  final String title;
  final String description;
  final String extractedText;
  final List<String> extractedUrls;
  final List<String> tags;
  final String summary;
  final List<String> keyPoints;
  final List<String> actionItems;

  AIAnalysis({
    this.title = '',
    required this.description,
    required this.extractedText,
    required this.extractedUrls,
    required this.tags,
    this.summary = '',
    this.keyPoints = const [],
    this.actionItems = const [],
  });

  bool get hasStructuredVoice =>
      summary.trim().isNotEmpty ||
      keyPoints.isNotEmpty ||
      actionItems.isNotEmpty;

  Map<String, dynamic> toMap() {
    return {
      if (title.isNotEmpty) 'title': title,
      'description': description,
      'extracted_text': extractedText,
      'extracted_urls': extractedUrls,
      'tags': tags,
      if (summary.isNotEmpty) 'summary': summary,
      if (keyPoints.isNotEmpty) 'key_points': keyPoints,
      if (actionItems.isNotEmpty) 'action_items': actionItems,
    };
  }

  factory AIAnalysis.fromMap(Map<String, dynamic> map) {
    return AIAnalysis(
      title: (map['title'] ?? '').toString(),
      description: map['description'] ?? '',
      extractedText: map['extracted_text'] ?? '',
      extractedUrls: List<String>.from(map['extracted_urls'] ?? []),
      tags: List<String>.from(map['tags'] ?? []),
      summary: (map['summary'] ?? '').toString(),
      keyPoints: List<String>.from(map['key_points'] ?? []),
      actionItems: List<String>.from(map['action_items'] ?? []),
    );
  }

  String toJson() => json.encode(toMap());
  factory AIAnalysis.fromJson(String source) =>
      AIAnalysis.fromMap(json.decode(source));
}

class Memory {
  final String id;
  final MemoryType type;
  final String title;
  final String content;
  final String? mediaPath;
  final AIAnalysis? aiAnalysis;
  final List<String> tags;
  final DateTime createdAt;
  final bool isPinned;
  final bool dontResurface;
  final double? latitude;
  final double? longitude;
  final String? locationName;
  final String? weatherSummary;
  final DateTime? reminderAt;

  Memory({
    required this.id,
    required this.type,
    required this.title,
    required this.content,
    this.mediaPath,
    this.aiAnalysis,
    required this.tags,
    required this.createdAt,
    this.isPinned = false,
    this.dontResurface = false,
    this.latitude,
    this.longitude,
    this.locationName,
    this.weatherSummary,
    this.reminderAt,
  });

  bool get hasLocation =>
      (locationName != null && locationName!.trim().isNotEmpty) ||
      (latitude != null && longitude != null);

  bool get hasWeather =>
      weatherSummary != null && weatherSummary!.trim().isNotEmpty;

  /// Returns all media file paths for this memory.
  /// Supports pipe-separated multiple paths (`path1|path2`) as well as single paths.
  List<String> get mediaPaths {
    if (mediaPath == null || mediaPath!.trim().isEmpty) return [];
    if (mediaPath!.contains('|')) {
      return mediaPath!
          .split('|')
          .map((s) => s.trim())
          .where((s) => s.isNotEmpty)
          .toList();
    }
    return [mediaPath!];
  }

  /// Whether this memory contains more than one media attachment.
  bool get hasMultipleMedia => mediaPaths.length > 1;

  Memory copyWith({
    String? id,
    MemoryType? type,
    String? title,
    String? content,
    String? mediaPath,
    AIAnalysis? aiAnalysis,
    List<String>? tags,
    DateTime? createdAt,
    bool? isPinned,
    bool? dontResurface,
    double? latitude,
    double? longitude,
    String? locationName,
    String? weatherSummary,
    DateTime? reminderAt,
    bool clearReminder = false,
  }) {
    return Memory(
      id: id ?? this.id,
      type: type ?? this.type,
      title: title ?? this.title,
      content: content ?? this.content,
      mediaPath: mediaPath ?? this.mediaPath,
      aiAnalysis: aiAnalysis ?? this.aiAnalysis,
      tags: tags ?? this.tags,
      createdAt: createdAt ?? this.createdAt,
      isPinned: isPinned ?? this.isPinned,
      dontResurface: dontResurface ?? this.dontResurface,
      latitude: latitude ?? this.latitude,
      longitude: longitude ?? this.longitude,
      locationName: locationName ?? this.locationName,
      weatherSummary: weatherSummary ?? this.weatherSummary,
      reminderAt: clearReminder ? null : (reminderAt ?? this.reminderAt),
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'type': type.toJson(),
      'title': title,
      'content': content,
      'media_path': mediaPath,
      'ai_analysis': aiAnalysis?.toJson(),
      'tags': tags.join(','),
      'created_at': createdAt.toIso8601String(),
      'is_pinned': isPinned ? 1 : 0,
      'dont_resurface': dontResurface ? 1 : 0,
      'latitude': latitude,
      'longitude': longitude,
      'location_name': locationName,
      'weather_summary': weatherSummary,
      'reminder_at': reminderAt?.toIso8601String(),
    };
  }

  factory Memory.fromMap(Map<String, dynamic> map) {
    final aiAnalysisStr = map['ai_analysis'] as String?;
    final tagsStr = map['tags'] as String? ?? '';
    final reminderStr = map['reminder_at'] as String?;

    return Memory(
      id: map['id'],
      type: MemoryType.fromJson(map['type']),
      title: map['title'] ?? '',
      content: map['content'] ?? '',
      mediaPath: map['media_path'],
      aiAnalysis: aiAnalysisStr != null && aiAnalysisStr.isNotEmpty
          ? AIAnalysis.fromJson(aiAnalysisStr)
          : null,
      tags: tagsStr.isEmpty ? [] : tagsStr.split(','),
      createdAt: DateTime.parse(map['created_at']),
      isPinned: map['is_pinned'] == 1 || map['is_pinned'] == true,
      dontResurface:
          map['dont_resurface'] == 1 || map['dont_resurface'] == true,
      latitude: (map['latitude'] as num?)?.toDouble(),
      longitude: (map['longitude'] as num?)?.toDouble(),
      locationName: (map['location_name'] as String?)?.trim().isEmpty == true
          ? null
          : map['location_name'] as String?,
      weatherSummary:
          (map['weather_summary'] as String?)?.trim().isEmpty == true
              ? null
              : map['weather_summary'] as String?,
      reminderAt: reminderStr != null && reminderStr.trim().isNotEmpty
          ? DateTime.tryParse(reminderStr)
          : null,
    );
  }
}
