import 'dart:collection';

import 'package:flutter/foundation.dart';
import 'package:uuid/uuid.dart';

import '../../models/ai_chat.dart';
import '../../services/ai/ai_chat_service.dart';

class AiChatController extends ChangeNotifier {
  AiChatController({required AiChatService service}) : _service = service;

  final AiChatService _service;
  final List<AiChatMessage> _messages = [];
  final List<AiSavedConversation> _savedConversations = [];
  final List<StarterPrompt> _starterPrompts = [];
  String _conversationId = const Uuid().v4();
  String? _pendingText;
  String? _error;
  String? _historyError;
  AiQuotaSnapshot? _limits;
  AiProviderDisclosure? _providerDisclosure;
  DateTime? _quotaFetchedAt;
  bool _errorIsLimit = false;
  bool _saveHistory = false;
  bool _isSavedConversation = false;
  bool _isSending = false;
  bool _isLoadingHistory = false;
  bool _isLoadingSaved = false;
  bool _isLoadingQuota = false;
  bool _isLoadingProviderDisclosure = false;
  bool _isLoadingPrompts = false;
  bool _isRetryingHistory = false;
  bool _disposed = false;

  UnmodifiableListView<AiChatMessage> get messages =>
      UnmodifiableListView(_messages);
  UnmodifiableListView<AiSavedConversation> get savedConversations =>
      UnmodifiableListView(_savedConversations);
  UnmodifiableListView<StarterPrompt> get starterPrompts =>
      UnmodifiableListView(_starterPrompts);
  String get conversationId => _conversationId;
  String? get pendingText => _pendingText;
  String? get error => _error;
  String? get historyError => _historyError;
  bool get errorIsLimit => _errorIsLimit;
  AiQuotaSnapshot? get limits => _limits;
  AiProviderDisclosure? get providerDisclosure => _providerDisclosure;
  DateTime? get quotaFetchedAt => _quotaFetchedAt;
  bool get saveHistory => _saveHistory;
  bool get isSavedConversation => _isSavedConversation;
  bool get canChangeSaveHistory => !_isSending && !_isSavedConversation;
  bool get isSending => _isSending;
  bool get isLoadingHistory => _isLoadingHistory;
  bool get isLoadingSaved => _isLoadingSaved;
  bool get isLoadingQuota => _isLoadingQuota;
  bool get isLoadingProviderDisclosure => _isLoadingProviderDisclosure;
  bool get isLoadingPrompts => _isLoadingPrompts;
  bool get isRetryingHistory => _isRetryingHistory;

  bool get isAtLimit =>
      _limits != null &&
      (_limits!.rateRemaining <= 0 ||
          _limits!.conversationRemaining <= 0 ||
          _limits!.dailyRemaining <= 0);

  DateTime? get nextResetAt {
    final limits = _limits;
    if (limits == null) return null;
    final now = DateTime.now();
    final candidates = <DateTime>[];
    if (limits.dailyRemaining <= 0 && limits.dailyResetAt != null) {
      candidates.add(limits.dailyResetAt!);
    }
    if (limits.rateRemaining <= 0 && limits.rateResetAt != null) {
      candidates.add(limits.rateResetAt!);
    }
    if (candidates.isEmpty) return null;
    candidates.removeWhere((date) => date.isBefore(now));
    if (candidates.isEmpty) return null;
    candidates.sort();
    return candidates.first;
  }

  Future<bool> sendTurn(String text) async {
    final prompt = text.trim();
    if (prompt.isEmpty || _isSending) return false;

    _pendingText = prompt;
    _isSending = true;
    _error = null;
    _errorIsLimit = false;
    notifyListeners();

    final proposedMessages = [
      ..._messages,
      AiChatMessage(role: AiChatRole.user, content: prompt),
    ];
    try {
      final response = await _service.sendTurn(
        conversationId: _conversationId,
        messages: proposedMessages,
        saveHistory: _saveHistory,
      );
      if (response.conversationId != _conversationId) {
        throw const FormatException('Mismatched chat response.');
      }
      _messages
        ..add(proposedMessages.last)
        ..add(
          AiChatMessage(
            role: AiChatRole.assistant,
            content: response.assistantMessage,
          ),
        );
      _limits = response.limits;
      _quotaFetchedAt = DateTime.now();
      if (response.saved) _isSavedConversation = true;
      return true;
    } on AiChatFailure catch (failure) {
      _error = failure.message;
      _limits = failure.limits ?? _limits;
      if (failure.limits != null) _quotaFetchedAt = DateTime.now();
      _errorIsLimit = const {
        'rate_limit',
        'conversation_limit',
        'daily_limit',
      }.contains(failure.code);
      return false;
    } on FormatException catch (failure) {
      _error = 'Invalid response from Bestie. Please try again.';
      return false;
    } catch (error) {
      // Log the actual error for debugging
      debugPrint('Bestie sendTurn error: $error');
      _error = 'Bestie is temporarily unavailable. Please try again later.';
      _errorIsLimit = false;
      return false;
    } finally {
      _pendingText = null;
      _isSending = false;
      _notify();
    }
  }

  void _notify() {
    if (_disposed) return;
    notifyListeners();
  }

  void setSaveHistory(bool value) {
    if (!canChangeSaveHistory || _saveHistory == value) return;
    _saveHistory = value;
    _notify();
  }

  void startNewConversation() {
    if (_isSending) return;
    _conversationId = const Uuid().v4();
    _messages.clear();
    _pendingText = null;
    _error = null;
    _errorIsLimit = false;
    _saveHistory = false;
    _isSavedConversation = false;
    _notify();
  }

  Future<void> loadStarterPrompts() async {
    if (_isLoadingPrompts) return;
    _isLoadingPrompts = true;
    _notify();
    try {
      final prompts = await _service.fetchStarterPrompts();
      _starterPrompts
        ..clear()
        ..addAll(prompts);
    } catch (_) {
      _starterPrompts.clear();
    } finally {
      _isLoadingPrompts = false;
      _notify();
    }
  }

  Future<void> loadQuota() async {
    if (_isLoadingQuota) return;
    _isLoadingQuota = true;
    _notify();
    try {
      final details = await _service.fetchQuotaDetails();
      if (details != null) {
        _limits = details.quota;
        _quotaFetchedAt = details.fetchedAt ?? DateTime.now();
      }
    } catch (_) {
    } finally {
      _isLoadingQuota = false;
      _notify();
    }
  }

  Future<void> loadProviderDisclosure() async {
    if (_isLoadingProviderDisclosure) return;
    _isLoadingProviderDisclosure = true;
    _notify();
    try {
      _providerDisclosure = await _service.fetchProviderDisclosure();
    } catch (_) {
      _providerDisclosure = null;
    } finally {
      _isLoadingProviderDisclosure = false;
      _notify();
    }
  }

  Future<void> loadSavedConversations() async {
    _isLoadingSaved = true;
    _historyError = null;
    _notify();
    try {
      final conversations = await _service.listSavedConversations();
      _savedConversations
        ..clear()
        ..addAll(conversations);
    } catch (_) {
      _historyError = 'Saved conversations could not be loaded.';
    } finally {
      _isLoadingSaved = false;
      _notify();
    }
  }

  Future<void> retryLoadSavedConversations() async {
    if (_isLoadingSaved || _isRetryingHistory) return;
    _isRetryingHistory = true;
    await loadSavedConversations();
    _isRetryingHistory = false;
    _notify();
  }

  Future<void> openSavedConversation(String conversationId) async {
    if (_isSending) return;
    _isLoadingHistory = true;
    _historyError = null;
    _notify();
    try {
      final messages = await _service.loadMessages(conversationId);
      if (messages.isNotEmpty && messages.last.role != AiChatRole.assistant) {
        throw const FormatException('Saved conversation is incomplete.');
      }
      _conversationId = conversationId;
      _messages
        ..clear()
        ..addAll(messages);
      _saveHistory = true;
      _isSavedConversation = true;
      _error = null;
      _errorIsLimit = false;
    } catch (_) {
      _historyError = 'This saved conversation could not be opened.';
    } finally {
      _isLoadingHistory = false;
      _notify();
    }
  }

  Future<void> deleteSavedConversation(String conversationId) async {
    _historyError = null;
    try {
      await _service.deleteConversation(conversationId);
      _savedConversations.removeWhere((item) => item.id == conversationId);
      if (_isSavedConversation && _conversationId == conversationId) {
        startNewConversation();
      }
    } catch (_) {
      _historyError = 'This saved conversation could not be deleted.';
    }
    _notify();
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
