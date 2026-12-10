class AppRelease {
  const AppRelease({
    required this.tag,
    required this.name,
    required this.notes,
    required this.publishedAt,
    required this.htmlUrl,
  });

  final String tag;
  final String name;
  final String notes;
  final DateTime? publishedAt;
  final String? htmlUrl;

  factory AppRelease.fromJson(Map<String, dynamic> json) {
    final tag = json['tag_name'];
    if (tag is! String || tag.trim().isEmpty) {
      throw const FormatException('GitHub release is missing a tag name.');
    }

    final publishedAt = json['published_at'];
    return AppRelease(
      tag: tag.trim(),
      name: json['name'] is String && (json['name'] as String).trim().isNotEmpty
          ? (json['name'] as String).trim()
          : tag.trim(),
      notes: json['body'] is String ? json['body'] as String : '',
      publishedAt:
          publishedAt is String ? DateTime.tryParse(publishedAt) : null,
      htmlUrl: json['html_url'] is String ? json['html_url'] as String : null,
    );
  }
}
