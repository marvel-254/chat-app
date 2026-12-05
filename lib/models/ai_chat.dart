enum AiChatRole { user, assistant }

class AiChatMessage {
  const AiChatMessage({required this.role, required this.content});

  final AiChatRole role;
  final String content;

  factory AiChatMessage.fromJson(Map<String, dynamic> json) {
    final role = switch (json['role']) {
      'user' => AiChatRole.user,
      'assistant' => AiChatRole.assistant,
      _ => throw const FormatException('Invalid chat message role.'),
    };
    final content = json['content'];
    if (content is! String || content.trim().isEmpty) {
      throw const FormatException('Invalid chat message content.');
    }
    return AiChatMessage(role: role, content: content);
  }

  Map<String, dynamic> toJson() => {
        'role': role.name,
        'content': content,
      };
}

class AiQuotaSnapshot {
  const AiQuotaSnapshot({
    required this.rateRemaining,
    required this.conversationRemaining,
    required this.dailyRemaining,
    this.rateResetAt,
    this.dailyResetAt,
  });

  final int rateRemaining;
  final int conversationRemaining;
  final int dailyRemaining;
  final DateTime? rateResetAt;
  final DateTime? dailyResetAt;

  factory AiQuotaSnapshot.fromJson(Map<String, dynamic> json) =>
      AiQuotaSnapshot(
        rateRemaining: _requiredCount(json['rateRemaining']),
        conversationRemaining: _requiredCount(json['conversationRemaining']),
        dailyRemaining: _requiredCount(json['dailyRemaining']),
        rateResetAt: _optionalDate(json['rateResetAt']),
        dailyResetAt: _optionalDate(json['dailyResetAt']),
      );
}

class AiChatResponse {
  const AiChatResponse({
    required this.assistantMessage,
    required this.conversationId,
    required this.saved,
    required this.limits,
  });

  final String assistantMessage;
  final String conversationId;
  final bool saved;
  final AiQuotaSnapshot limits;

  factory AiChatResponse.fromJson(Map<String, dynamic> json) {
    final assistantMessage = json['assistantMessage'];
    final conversationId = json['conversationId'];
    final saved = json['saved'];
    final limits = json['limits'];
    if (assistantMessage is! String ||
        assistantMessage.trim().isEmpty ||
        conversationId is! String ||
        saved is! bool ||
        limits is! Map) {
      throw const FormatException('Invalid chat response.');
    }
    return AiChatResponse(
      assistantMessage: assistantMessage,
      conversationId: conversationId,
      saved: saved,
      limits: AiQuotaSnapshot.fromJson(Map<String, dynamic>.from(limits)),
    );
  }
}

class AiSavedConversation {
  const AiSavedConversation({
    required this.id,
    required this.title,
    required this.updatedAt,
  });

  final String id;
  final String title;
  final DateTime updatedAt;

  factory AiSavedConversation.fromJson(Map<String, dynamic> json) {
    final id = json['id'];
    final title = json['title'];
    final updatedAt = json['updated_at'];
    if (id is! String || title is! String || updatedAt is! String) {
      throw const FormatException('Invalid saved conversation.');
    }
    final parsedDate = DateTime.tryParse(updatedAt);
    if (parsedDate == null) {
      throw const FormatException('Invalid saved conversation timestamp.');
    }
    return AiSavedConversation(
      id: id,
      title: title,
      updatedAt: parsedDate,
    );
  }
}

int _requiredCount(Object? value) {
  if (value is int && value >= 0) return value;
  if (value is num &&
      value.isFinite &&
      value >= 0 &&
      value == value.roundToDouble()) {
    return value.toInt();
  }
  throw const FormatException('Invalid quota count.');
}

DateTime? _optionalDate(Object? value) {
  if (value == null) return null;
  if (value is! String) {
    throw const FormatException('Invalid quota reset time.');
  }
  final date = DateTime.tryParse(value);
  if (date == null) {
    throw const FormatException('Invalid quota reset time.');
  }
  return date;
}

class AiProviderDisclosure {
  const AiProviderDisclosure({
    required this.providerName,
    required this.providerPrivacyUrl,
    this.retentionDescription,
    this.retentionUrl,
    this.dataProcessingDescription,
  });

  final String providerName;
  final String providerPrivacyUrl;
  final String? retentionDescription;
  final String? retentionUrl;
  final String? dataProcessingDescription;

  factory AiProviderDisclosure.fromJson(Map<String, dynamic> json) {
    final providerName = json['providerName'];
    final providerPrivacyUrl = json['providerPrivacyUrl'];
    if (providerName is! String || providerName.trim().isEmpty) {
      throw const FormatException('Invalid provider disclosure.');
    }
    if (providerPrivacyUrl is! String || providerPrivacyUrl.trim().isEmpty) {
      throw const FormatException('Invalid provider privacy URL.');
    }
    return AiProviderDisclosure(
      providerName: providerName,
      providerPrivacyUrl: providerPrivacyUrl,
      retentionDescription:
          json['retentionDescription'] as String?,
      retentionUrl: json['retentionUrl'] as String?,
      dataProcessingDescription:
          json['dataProcessingDescription'] as String?,
    );
  }

  Map<String, dynamic> toJson() => {
        'providerName': providerName,
        'providerPrivacyUrl': providerPrivacyUrl,
        'retentionDescription': retentionDescription,
        'retentionUrl': retentionUrl,
        'dataProcessingDescription': dataProcessingDescription,
      };
}

class AiQuotaDetails {
  const AiQuotaDetails({
    required this.quota,
    this.fetchedAt,
    this.refreshAvailable = false,
  });

  final AiQuotaSnapshot quota;
  final DateTime? fetchedAt;
  final bool refreshAvailable;

  factory AiQuotaDetails.fromJson(Map<String, dynamic> json) {
    final quotaJson = json['quota'];
    if (quotaJson is! Map) {
      throw const FormatException('Invalid quota details.');
    }
    return AiQuotaDetails(
      quota: AiQuotaSnapshot.fromJson(Map<String, dynamic>.from(quotaJson)),
      fetchedAt: _optionalDate(json['fetchedAt']),
      refreshAvailable: json['refreshAvailable'] == true,
    );
  }
}

class StarterPrompt {
  const StarterPrompt({
    required this.id,
    required this.label,
    required this.prompt,
    this.category,
  });

  final String id;
  final String label;
  final String prompt;
  final String? category;

  factory StarterPrompt.fromJson(Map<String, dynamic> json) {
    final id = json['id'];
    final label = json['label'];
    final prompt = json['prompt'];
    if (id is! String || id.trim().isEmpty) {
      throw const FormatException('Invalid starter prompt id.');
    }
    if (label is! String || label.trim().isEmpty) {
      throw const FormatException('Invalid starter prompt label.');
    }
    if (prompt is! String || prompt.trim().isEmpty) {
      throw const FormatException('Invalid starter prompt text.');
    }
    return StarterPrompt(
      id: id,
      label: label,
      prompt: prompt,
      category: json['category'] as String?,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'label': label,
        'prompt': prompt,
        'category': category,
      };
}
