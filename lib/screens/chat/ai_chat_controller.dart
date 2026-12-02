import 'dart:collection';

import 'package:flutter/foundation.dart';
import 'package:uuid/uuid.dart';

import '../../models/ai_chat.dart';
import '../../services/ai_chat_service.dart';

class AiChatController extends ChangeNotifier {
  AiChatController({required AiChatService service}) : _service = service;

  final AiChatService _service;
  final List<AiChatMessage> _messages = [];
  final List<AiSavedConversation> _savedConversations = [];
  String _conversationId = const Uuid().v4();
  String? _pendingText;
  String? _error;
  String? _historyError;
  AiQuotaSnapshot? _limits;
  bool _errorIsLimit = false;
  bool _saveHistory = false;
  bool _isSavedConversation = false;
  bool _isSending = false;
  bool _isLoadingHistory = false;
  bool _isLoadingSaved = false;
  bool _disposed = false;

  UnmodifiableListView<AiChatMessage> get messages =>
      UnmodifiableListView(_messages);
  UnmodifiableListView<AiSavedConversation> get savedConversations =>
      UnmodifiableListView(_savedConversations);
  String get conversationId => _conversationId;
  String? get pendingText => _pendingText;
  String? get error => _error;
  String? get historyError => _historyError;
  bool get errorIsLimit => _errorIsLimit;
  AiQuotaSnapshot? get limits => _limits;
  bool get saveHistory => _saveHistory;
  bool get isSavedConversation => _isSavedConversation;
  bool get canChangeSaveHistory => !_isSending && !_isSavedConversation;
  bool get isSending => _isSending;
  bool get isLoadingHistory => _isLoadingHistory;
  bool get isLoadingSaved => _isLoadingSaved;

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
      if (response.saved) _isSavedConversation = true;
      return true;
    } on AiChatFailure catch (failure) {
      _error = failure.message;
      _limits = failure.limits ?? _limits;
      _errorIsLimit = const {
        'rate_limit',
        'conversation_limit',
        'daily_limit',
      }.contains(failure.code);
      return false;
    } catch (_) {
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
