import '../../services/calls.dart';
import 'dart:async';
import 'dart:math';
import 'dart:convert';
import 'package:http/http.dart' as http;
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:file_picker/file_picker.dart';
import 'package:audioplayers/audioplayers.dart';
import 'package:image_picker/image_picker.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:uuid/uuid.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';
import 'dart:math' as math;
import '../../theme/app_colors.dart' as app_colors;
import '../../services/supabase.dart';
import '../../services/attachment_media.dart';
import '../../services/chat_mime_type.dart';
import '../../services/presence.dart';
import '../../services/connection_monitor.dart';
import '../../services/message_outbox.dart';
import '../../services/offline_message_delivery.dart';
import '../../services/local_cache.dart';
import '../../services/offline_blob_store.dart';
import '../../chat/widgets.dart';
import '../../models/avatar_config.dart';
import '../../services/voice_note.dart';
import '../../services/voice_note_codec.dart';
import '../../services/voice_note_send.dart';
import '../../services/scheduled_messages.dart' as scheduled;
import '../../services/notification_preferences.dart';
import '../../services/legacy_message_codec.dart';
import '../../services/message_safety.dart';
import '../../services/message_preview.dart';
import '../../services/poll_message.dart';
import '../../services/secure_screen.dart';
import '../../models/profile.dart';
import '../../models/group.dart';
import '../../services/groups.dart';
import '../../models/pending_message.dart';
import '../../ui/states.dart';
import '../../ui/errors.dart';
import '../../ui/motion.dart';
import '../../posts/widgets/post_link_text.dart';
import '../../widgets/game_presence.dart';
import 'package:supabase_flutter/supabase_flutter.dart' hide Presence;
import 'widgets/avatar.dart';
import '../navigation/nav_sidebar.dart';
import '../../widgets/desktop_workspace_shell.dart';
import '../../widgets/notification_action.dart';
import '../../navigation/navigation_controller.dart';
import 'conversation_list_screen.dart';
import '../lock_gate.dart';
import '../../services/app_lock.dart';
import '../../widgets/cached_image.dart';
import '../../widgets/bro_glass_surface.dart';
import '../../widgets/bro_window_light.dart';
import '../../widgets/hold_to_delete_button.dart';
import '../../widgets/button_anchor_menu.dart';
import '../../widgets/unrolling_search_field.dart';
import '../../theme/bro_visual.dart';

const _adaptiveBreakpoint = 600.0;

BoxDecoration _chatCanvas(String name, {String? imageUrl}) =>
    app_colors.chatCanvas(name, imageUrl: imageUrl);

/// Rounded bubble surface colours shared by voice notes and poll messages.
const Color _kBubbleLight = Color(0xFF292B32);
const Color _kBubbleDark = Color(0xFF202127);

class ChatScreen extends StatefulWidget {
  final String conversationId;
  final Profile? initialPeer;
  const ChatScreen({super.key, required this.conversationId, this.initialPeer});
  @override
  State<ChatScreen> createState() => _ChatScreenState();
}

class _ChatScreenState extends State<ChatScreen> {
  final _ctrl = TextEditingController();
  late final FocusNode _focusNode = FocusNode();
  final _scroll = ScrollController();
  bool _selfTyping = false;
  DateTime? _lastTypingPulse;
  bool _sendingMessage = false;
  Timer? _typingTimer;
  late Profile? _peer = widget.initialPeer;
  Conversation? _cachedDirectConversation;
  String? _cachedDirectConversationAccountId;
  ChatGroup? _group;
  Map<String, ChatGroupMember> _groupMembers = {};
  StreamSubscription<void>? _groupChangesSub;
  StreamSubscription<Conversation?>? _requestChangesSub;
  DateTime? _requestStreamUpdatedAt;
  bool _conversationLocked = false;
  bool _conversationUnlocked = false;
  bool _lockReady = false;
  String? _peerTyping;
  Timer? _peerTypingTimer;
  String _chatBackground = 'default';
  String? _chatBackgroundImageUrl;
  Duration? _messageExpiry;
  bool _pinnedBannerDismissed = false;
  int _pinnedBannerIndex = 0;
  Message? _replyTo;
  final _pendingMessages = <String, PendingMessage>{}; // keyed by localId
  final _offlineDelivery = OfflineMessageDelivery();
  Timer? _draftSaveTimer;
  int _lastMarkedMessageCount = 0;
  String? _lastMarkedMessageId;
  List<Message> _cachedMessages = const [];
  bool _showJumpToBottom = false;
  String? _unreadDividerId;
  bool _unreadDividerResolved = false;
  String? _searchHighlightId;
  Timer? _searchHighlightTimer;
  final Map<String, DateTime?> _muteEnds = <String, DateTime?>{};
  bool _hasInitialScrolled = false;
  // ignore: prefer_function_declarations_over_variables
  late final VoidCallback _chatBackgroundListener = () => _loadChatBackground();
  late final VoidCallback _outboxConnectivityListener = _onConnectivityChanged;
  StreamSubscription<AuthState>? _outboxAuthSubscription;
  String? _outboxSenderId;

  void _onOutboxAuthChanged(AuthState _) {
    final senderId = Supa.currentUser?.id;
    if (!mounted || _outboxSenderId == senderId) return;
    _groupChangesSub?.cancel();
    _groupChangesSub = null;
    setState(() {
      _outboxSenderId = senderId;
      _pendingMessages.clear();
      _cachedDirectConversation = null;
      _cachedDirectConversationAccountId = null;
      _cachedMetadataActive = false;
      _isTwoPersonDm = false;
      _group = null;
      _groupMembers = {};
      _peer = widget.initialPeer;
      _conversationShapeLoaded = false;
      _conversationShapeError = null;
      _requestStatus = null;
      _requestDirection = null;
      _requestStateLoaded = false;
      _requestStateError = null;
      _callsSupported = false;
      _conversationLocked = false;
      _conversationUnlocked = false;
      _lockReady = false;
    });
    unawaited(_requestChangesSub?.cancel());
    _requestChangesSub = Supa.watchConversation(widget.conversationId).listen(
      _onConversationRequestChange,
      onError: _onConversationRequestError,
    );
    unawaited(_restorePendingMessages());
    unawaited(_loadPeer());
    unawaited(_checkConversationLock());
  }

  void _onOutboxRevision() {
    if (!mounted) return;
    final previous = Map<String, PendingMessage>.from(_pendingMessages);
    // The app-level coordinator may flush this chat while its screen is open.
    // Reconcile optimistic rows and any matching draft from that revision.
    unawaited(_reconcileOutboxRevision(previous));
  }

  Future<void> _reconcileOutboxRevision(
    Map<String, PendingMessage> previous,
  ) async {
    await _restorePendingMessages(flush: false);
    if (!mounted) return;
    final senderId = Supa.currentUser?.id;
    if (senderId == null) return;
    final remaining = _outboxFor(senderId)
        .map((item) => item.localId)
        .toSet();
    for (final entry in previous.entries) {
      final item = entry.value;
      if (item.senderId != senderId ||
          item.status != 'sending' ||
          remaining.contains(entry.key) ||
          item.content.startsWith('offline_attachment:')) {
        continue;
      }
      await _clearDraftAfterDelivery(item);
    }
  }

  void _onConnectivityChanged() {
    if (!mounted || !ConnectionMonitor.isOnline.value) return;
    unawaited(_flushOutbox());
    unawaited(Supa.refreshMessages(widget.conversationId));
    Supa.triggerConversationRefresh();
    final senderId = Supa.currentUser?.id;
    if (mounted && senderId != null) {
      // Local drafts are authoritative while offline. Publish the current
      // value once the connection is available; queued-message cleanup uses
      // the same conditional comparison to avoid erasing a newer draft.
      unawaited(Supa.saveDraft(widget.conversationId, _ctrl.text)
          .catchError((_) {}));
    }
  }

  List<PendingMessage> _outboxFor(String senderId) =>
      MessageOutbox.forConversation(widget.conversationId, senderId: senderId);

  Future<void> _restorePendingMessages({bool flush = true}) async {
    final senderId = Supa.currentUser?.id;
    if (senderId == null) {
      if (mounted) setState(() => _pendingMessages.clear());
      return;
    }
    await MessageOutbox.load();
    if (!mounted || Supa.currentUser?.id != senderId) return;
    final restored = _outboxFor(senderId);
    final restoredIds = restored.map((item) => item.localId).toSet();
    setState(() {
      // Remove rows acknowledged by an app-level flush as well as rows removed
      // by this screen. Never leave a sent optimistic bubble on screen.
      _pendingMessages.removeWhere((localId, item) =>
          item.senderId == senderId && !restoredIds.contains(localId));
      for (final item in restored) {
        _pendingMessages[item.localId] = item;
      }
    });
    if (flush && ConnectionMonitor.isOnline.value) {
      unawaited(_flushOutbox());
    }
  }

  Future<void> _deliverPending(PendingMessage item) =>
      _offlineDelivery.deliver(item);

  Future<void> _clearDraftAfterDelivery(PendingMessage item) async {
    if (item.content.startsWith('offline_attachment:') ||
        !mounted ||
        Supa.currentUser?.id != item.senderId ||
        item.conversationId != widget.conversationId) {
      return;
    }
    // If the user has started a different draft, leave both local and cloud
    // copies untouched. An empty composer is safe to reconcile as well.
    if (_ctrl.text.isNotEmpty && _ctrl.text.trim() != item.content.trim()) {
      return;
    }
    if (_ctrl.text.isNotEmpty) _ctrl.clear();
    setState(() => _replyTo = null);
    await LocalCache.clearDraftIfMatches(
      item.senderId,
      item.conversationId,
      item.content,
    );
    if (!mounted ||
        Supa.currentUser?.id != item.senderId ||
        item.conversationId != widget.conversationId) {
      return;
    }
    try {
      await Supa.clearDraftIfMatches(item.conversationId, item.content);
    } catch (_) {}
  }

  Future<void> _flushOutbox() async {
    final senderId = Supa.currentUser?.id;
    if (senderId == null || !ConnectionMonitor.isOnline.value) {
      return;
    }
    bool isSenderActive() =>
        ConnectionMonitor.isOnline.value && Supa.currentUser?.id == senderId;
    await MessageOutbox.flush(
      (item) async {
        await _deliverPending(item);
        await _clearDraftAfterDelivery(item);
        if (mounted &&
            isSenderActive() &&
            item.conversationId == widget.conversationId) {
          setState(() => _pendingMessages.remove(item.localId));
          _rollToBottom();
        }
        if (isSenderActive()) Supa.triggerConversationRefresh();
      },
      senderId: senderId,
      isSenderActive: isSenderActive,
    );
    if (!mounted || !isSenderActive()) return;
    final remaining = _outboxFor(senderId);
    setState(() {
      _pendingMessages
        ..clear()
        ..addEntries(remaining.map((item) => MapEntry(item.localId, item)));
    });
  }

  void _setReplyTo(Message message) {
    setState(() => _replyTo = message);
  }

  void _onScroll() {
    if (!_scroll.hasClients) return;
    final max = _scroll.position.maxScrollExtent;
    final current = _scroll.offset;
    final shouldShow = (max - current) > 350;
    if (shouldShow != _showJumpToBottom && mounted) {
      setState(() => _showJumpToBottom = shouldShow);
    }
  }

  void _jumpToBottom() {
    if (!_scroll.hasClients) return;
    _scroll.animateTo(
      _scroll.position.maxScrollExtent,
      duration: const Duration(milliseconds: 300),
      curve: Curves.easeOutCubic,
    );
  }

  String _expiryLabel(Duration value) => switch (value.inDays) {
        1 => '24 hours',
        7 => '7 days',
        30 => '30 days',
        _ => '${value.inDays} days',
      };

  @override
  void initState() {
    super.initState();
    Presence.focus(widget.initialPeer?.id);
    _loadPeer();
    _requestChangesSub = Supa.watchConversation(widget.conversationId).listen(
      _onConversationRequestChange,
      onError: _onConversationRequestError,
    );
    _loadChatBackground();
    _loadMessageExpiry();
    _loadDraft();
    Supa.onTyping(widget.conversationId, _onPeerTyping);
    _checkConversationLock();
    _ctrl.addListener(_onDraftChanged);
    _scroll.addListener(_onScroll);
    ConnectionMonitor.isOnline.addListener(_outboxConnectivityListener);
    MessageOutbox.revision.addListener(_onOutboxRevision);
    _outboxSenderId = Supa.currentUser?.id;
    _outboxAuthSubscription =
        Supa.authStateChanges.listen(_onOutboxAuthChanged);
    unawaited(_restorePendingMessages());
    Supa.chatBackgroundChanged.addListener(_chatBackgroundListener);
  }

  Future<void> _loadDraft() async {
    final senderId = Supa.currentUser?.id;
    if (senderId == null) return;
    try {
      // Local encrypted drafts are authoritative: an empty local draft means
      // the user cleared it and must not be overwritten by an older server one.
      final local = await LocalCache.loadDraft(senderId, widget.conversationId);
      if (local != null) {
        if (local.isNotEmpty &&
            mounted &&
            Supa.currentUser?.id == senderId &&
            _ctrl.text.isEmpty) {
          _ctrl.text = local;
        }
        return;
      }
      final draft = await Supa.loadDraft(widget.conversationId);
      if (mounted &&
          Supa.currentUser?.id == senderId &&
          draft != null &&
          draft.isNotEmpty &&
          _ctrl.text.isEmpty) {
        _ctrl.text = draft;
        await LocalCache.saveDraft(senderId, widget.conversationId, draft);
      }
    } catch (_) {}
  }

  void _onDraftChanged() {
    _draftSaveTimer?.cancel();
    final text = _ctrl.text;
    final senderId = Supa.currentUser?.id;
    if (senderId != null) {
      unawaited(LocalCache.saveDraft(senderId, widget.conversationId, text));
    }
    if (text.isEmpty) {
      // Clear draft when text is empty. This also fires on programmatic
      // clears (_ctrl.clear()) where the field's onChanged never runs, so
      // reset the typing indicator here to avoid an eternal "typing..."
      // on the peer's side.
      _typingTimer?.cancel();
      if (_selfTyping) {
        _selfTyping = false;
        unawaited(Supa.broadcastTyping(widget.conversationId, false));
      }
      if (ConnectionMonitor.isOnline.value) {
        unawaited(
          Supa.saveDraft(widget.conversationId, '').catchError((_) {}),
        );
      }
      return;
    }
    _draftSaveTimer = Timer(const Duration(seconds: 1), () {
      if (senderId == null ||
          Supa.currentUser?.id != senderId ||
          !ConnectionMonitor.isOnline.value) {
        return;
      }
      Supa.saveDraft(widget.conversationId, text).catchError((_) {});
    });
  }

  Future<void> _checkConversationLock() async {
    try {
      final isLocked = await Supa.isConversationLocked(widget.conversationId);
      if (mounted) {
        setState(() {
          _conversationLocked = isLocked;
          _lockReady = true;
        });
        // Prevent screenshots for all conversations (issue #81).
        // Locked conversations already enabled this; now we apply it broadly.
        await SecureScreen.enable();
      }
    } catch (_) {
      if (mounted) setState(() => _lockReady = true);
    }
  }

  Future<void> _loadMessageExpiry() async {
    try {
      final expiry = await Supa.getMessageExpiry(widget.conversationId);
      if (mounted) setState(() => _messageExpiry = expiry);
    } catch (_) {}
  }

  Future<void> _chooseMessageExpiry() async {
    const choices = <String, Duration?>{
      'Off': Duration.zero,
      '24 hours': Duration(hours: 24),
      '7 days': Duration(days: 7),
      '30 days': Duration(days: 30),
    };
    final selected = await showModalBottomSheet<Duration?>(
      context: context,
      backgroundColor: Theme.of(context).colorScheme.surface,
      builder: (sheetContext) => SafeArea(
          child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const ListTile(title: Text('Disappearing messages')),
          for (final entry in choices.entries)
            ListTile(
                title: Text(entry.key),
                onTap: () => Navigator.pop(sheetContext, entry.value)),
          const SizedBox(height: 8),
        ],
      )),
    );
    if (selected == null) return;
    try {
      await Supa.setMessageExpiry(widget.conversationId, selected);
      if (mounted) {
        setState(
            () => _messageExpiry = selected == Duration.zero ? null : selected);
      }
    } catch (_) {
      _unsupported("We couldn't update the disappearing-message timer.");
    }
  }

  Future<bool> _confirmIdentity(String reason) async {
    final ok = await AppLock.authenticate(reason: reason);
    if (ok) return true;
    if (!mounted) return false;
    var passed = false;
    await Navigator.of(context).push(MaterialPageRoute(
      fullscreenDialog: true,
      builder: (_) => LockGate(
        title: reason,
        reason: reason,
        onUnlocked: () {
          passed = true;
          if (Navigator.of(context).canPop()) Navigator.of(context).pop();
        },
      ),
    ));
    return passed;
  }

  Future<void> _lockConversation() async {
    if (!await _confirmIdentity('Lock this conversation')) return;
    try {
      await Supa.setConversationLocked(widget.conversationId, true);
      if (!mounted) return;
      setState(() {
        _conversationLocked = true;
        _conversationUnlocked = false;
      });
      await SecureScreen.enable();
      _unsupported('This chat is locked on this device.');
    } catch (e) {
      _unsupported(friendlyErrorMessage(e,
          fallback: "We couldn't lock this chat. Try again?"));
    }
  }

  Future<void> _unlockConversation() async {
    if (!await _confirmIdentity('Unlock this conversation')) return;
    try {
      await Supa.setConversationLocked(widget.conversationId, false);
      if (!mounted) return;
      setState(() {
        _conversationLocked = false;
        _conversationUnlocked = true;
      });
      await SecureScreen.disable();
      _unsupported('Chat unlocked.');
    } catch (e) {
      _unsupported(friendlyErrorMessage(e,
          fallback: "We couldn't unlock this chat. Try again?"));
    }
  }

  Future<void> _loadChatBackground() async {
    try {
      final profile = await Supa.getProfile(Supa.currentUser!.id);
      if (profile == null) return;
      final imagePath = profile.chatBackgroundImagePath;
      String? imageUrl;
      if (profile.chatBackground == 'custom' && imagePath != null) {
        imageUrl = await Supa.chatBackgroundUrl(imagePath);
      }
      if (mounted) {
        setState(() {
          _chatBackground = profile.chatBackground;
          _chatBackgroundImageUrl = imageUrl;
        });
      }
    } catch (e) {
      debugPrint('Failed to load chat background: $e');
    }
  }

  void _startCall({required bool video}) {
    if (_conversationShapeError != null) {
      _unsupported(_conversationShapeError!);
      return;
    }
    if (!_conversationShapeLoaded) {
      _unsupported('The conversation is still loading. Try again in a moment.');
      return;
    }
    if (_group != null) {
      _unsupported('Calls are currently available in direct chats only.');
      return;
    }
    if (!_canStartRequestCall) {
      _unsupported(_requestStatus == 'declined'
          ? 'This message request was declined.'
          : 'Accept the message request before starting a call.');
      return;
    }
    final peer = _peer;
    if (peer == null) {
      _unsupported(
          'The other person’s profile is still loading. Try again in a moment.');
      return;
    }
    context.push(Calls.route(widget.conversationId, Calls.newId(), video, true),
        extra: peer);
  }

  void _onPeerTyping(String userId, bool isTyping) {
    final currentUserId = Supa.currentUser?.id;
    if (!mounted || currentUserId == null || userId == currentUserId) return;

    // A direct chat accepts typing only from its peer. Group chats accept any
    // signed-in member; the server only routes typing events to participants.
    if (_group == null && _peer != null && userId != _peer!.id) {
      return;
    }

    if (isTyping) {
      setState(() => _peerTyping = userId);
      _peerTypingTimer?.cancel();
      _peerTypingTimer = Timer(const Duration(seconds: 4), () {
        if (mounted) setState(() => _peerTyping = null);
      });
    } else {
      _peerTypingTimer?.cancel();
      if (mounted && _peerTyping == userId) setState(() => _peerTyping = null);
    }
  }

  bool _callsSupported = false;
  bool _isTwoPersonDm = false;
  bool _cachedMetadataActive = false;
  bool _conversationShapeLoaded = false;
  String? _conversationShapeError;
  String? _requestStatus;
  String? _requestDirection;
  String? _requestStateError;
  bool _requestStateLoaded = false;
  bool _requestActionBusy = false;

  bool get _isIncomingRequest =>
      _requestStatus == 'pending' && _requestDirection == 'incoming';

  bool get _isOutgoingRequest =>
      _requestStatus == 'pending' && _requestDirection == 'outgoing';

  bool get _canParticipateInRequest =>
      _conversationShapeLoaded &&
      _conversationShapeError == null &&
      (_group != null ||
          (_requestStatus == null ||
              _requestStatus == 'accepted' ||
              _isOutgoingRequest));

  bool get _canStartRequestCall =>
      _group == null &&
      _isTwoPersonDm &&
      _conversationShapeLoaded &&
      _conversationShapeError == null &&
      _requestStateLoaded &&
      _requestStateError == null &&
      (_requestStatus == null || _requestStatus == 'accepted');

  void _onConversationRequestChange(Conversation? conversation) {
    if (!mounted || _group != null) return;
    final updatedAt = conversation?.updatedAt;
    if (updatedAt == _requestStreamUpdatedAt &&
        conversation?.requestStatus == _requestStatus &&
        conversation?.requestDirection == _requestDirection) {
      return;
    }
    _requestStreamUpdatedAt = updatedAt;
    // A declined incoming request disappears from the conversation view. The
    // RPC still has its state, so reload when the row vanishes as well.
    if (conversation == null && !_requestStateLoaded) return;
    unawaited(_loadRequestState());
  }

  void _onConversationRequestError(Object _) {
    if (!mounted || _group != null) return;
    final cached = _cachedDirectConversation;
    if (cached != null) {
      _applyCachedDirectConversation(cached);
      return;
    }
    setState(() {
      _requestStateError = "Couldn't check this message request. Try again.";
      _requestStateLoaded = true;
      _callsSupported = false;
    });
  }

  /// Direct chats have durable peer/request metadata in [LocalCache]. Group
  /// metadata does not yet have an equivalent account-scoped durable cache.
  Future<Conversation?> _loadCachedDirectConversation() async {
    final accountId = Supa.currentUser?.id;
    if (accountId == null) return null;
    final conversations = await LocalCache.loadConversations(accountId);
    if (!mounted || Supa.currentUser?.id != accountId) return null;
    final cached = conversations
        ?.where((conversation) =>
            conversation.id == widget.conversationId && !conversation.isGroup)
        .firstOrNull;
    if (cached != null) _cachedDirectConversationAccountId = accountId;
    return cached;
  }

  void _applyCachedDirectConversation(Conversation conversation) {
    if (!mounted || conversation.isGroup) return;
    final accountId = Supa.currentUser?.id;
    final cachedAccountId = _cachedDirectConversationAccountId;
    if (accountId == null ||
        cachedAccountId == null ||
        accountId != cachedAccountId) {
      return;
    }
    setState(() {
      _cachedDirectConversation = conversation;
      _cachedMetadataActive = true;
      _peer = conversation.toPeerProfile() ?? _peer;
      _requestStatus = conversation.requestStatus;
      _requestDirection = conversation.requestDirection;
      _requestStateError = null;
      _requestStateLoaded = true;
      _conversationShapeLoaded = true;
      _conversationShapeError = null;
      _conversationLocked = conversation.isLocked;
      _conversationUnlocked = false;
      _lockReady = true;
      // Calls still require a fresh cloud check; cached metadata must never
      // make an offline call appear available.
      _callsSupported = false;
    });
  }

  Future<void> _loadRequestState() async {
    if (!mounted) return;
    final cached = _cachedDirectConversation;
    if (!ConnectionMonitor.isOnline.value && cached != null) {
      _applyCachedDirectConversation(cached);
      return;
    }
    setState(() {
      _requestStatus = null;
      _requestDirection = null;
      _requestStateError = null;
      _requestStateLoaded = false;
      _callsSupported = false;
    });
    try {
      final state =
          await Supa.getConversationRequestState(widget.conversationId);
      if (!mounted) return;
      setState(() {
        _requestStatus = state['request_status'] as String?;
        _requestDirection = state['request_direction'] as String?;
        _requestStateError = null;
        _requestStateLoaded = true;
        _cachedMetadataActive = false;
        _callsSupported = _isTwoPersonDm && _canStartRequestCall;
      });
    } catch (e) {
      if (!mounted) return;
      final cached = _cachedDirectConversation;
      if (cached != null) {
        _applyCachedDirectConversation(cached);
        return;
      }
      final missingRpc = e is PostgrestException &&
          (e.code == 'PGRST202' ||
              e.message.toLowerCase().contains('could not find the function'));
      setState(() {
        // During a rolling deploy, an older server has no request state and
        // retains the legacy behavior. Other failures remain visible/retryable.
        _requestStateError = missingRpc
            ? null
            : "Couldn't check this message request. Try again.";
        _requestStateLoaded = true;
      });
    }
  }

  Future<void> _acceptRequest() async => _respondToRequest(accept: true);

  Future<void> _declineRequest() async => _respondToRequest(accept: false);

  Future<void> _respondToRequest({required bool accept}) async {
    if (_requestActionBusy) return;
    setState(() => _requestActionBusy = true);
    try {
      if (accept) {
        await Supa.acceptMessageRequest(widget.conversationId);
      } else {
        await Supa.declineMessageRequest(widget.conversationId);
      }
      Supa.triggerConversationRefresh();
      await _loadRequestState();
    } catch (e) {
      _unsupported(friendlyErrorMessage(e,
          fallback: accept
              ? "Couldn't accept that request. Please try again."
              : "Couldn't decline that request. Please try again."));
    } finally {
      if (mounted) setState(() => _requestActionBusy = false);
    }
  }

  Future<void> _retryDeclinedRequest() async {
    final peerId = _peer?.id;
    if (peerId == null || _requestActionBusy) return;
    setState(() => _requestActionBusy = true);
    try {
      await Supa.getOrCreateDM(peerId);
      Supa.triggerConversationRefresh();
      await _loadRequestState();
    } catch (e) {
      _unsupported(friendlyErrorMessage(e,
          fallback: "Couldn't retry that message request. Please try again."));
    } finally {
      if (mounted) setState(() => _requestActionBusy = false);
    }
  }

  Future<void> _loadPeer() async {
    var shapeLoaded = false;
    _cachedDirectConversation = null;
    _cachedDirectConversationAccountId = null;
    _cachedMetadataActive = false;
    if (mounted) {
      setState(() {
        _conversationShapeLoaded = false;
        _conversationShapeError = null;
        _callsSupported = false;
      });
    } else {
      _conversationShapeLoaded = false;
      _conversationShapeError = null;
    }
    final cached = await _loadCachedDirectConversation();
    if (cached != null) _applyCachedDirectConversation(cached);
    try {
      final group = await Groups.getGroupForConversation(widget.conversationId);
      if (!mounted) return;
      if (group != null) {
        final members = await Groups.getGroupMembers(group.id);
        if (!mounted) return;
        shapeLoaded = true;
        setState(() {
          _group = group;
          _groupMembers = {for (final m in members) m.userId: m};
          _peer = null;
          _isTwoPersonDm = false;
          _conversationShapeLoaded = true;
          _conversationShapeError = null;
          _callsSupported = false;
          _requestStatus = null;
          _requestDirection = null;
          _requestStateError = null;
          _requestStateLoaded = true;
        });
        _groupChangesSub ??= Groups.watchGroupChanges(group.id).listen((_) {
          if (mounted) unawaited(_loadPeer());
        });
        return;
      }
      // The conversation may have stopped being a group. Do not let the old
      // group shape bypass the direct-message request gate on this reload.
      _group = null;
      _groupMembers = {};
      _groupChangesSub?.cancel();
      _groupChangesSub = null;
      final me = Supa.currentUser?.id;
      if (me == null) {
        if (mounted) {
          setState(() =>
              _conversationShapeError = 'Sign in to open this conversation.');
        }
        return;
      }
      final ids = await Supa.client
          .from('conversation_participants')
          .select('user_id')
          .eq('conversation_id', widget.conversationId)
          .not('user_id', 'eq', me)
          .limit(2);
      if (!mounted) return;
      final otherIds = (ids as List).cast<Map<String, dynamic>>();
      final uid = otherIds.firstOrNull?['user_id'] as String?;
      var isTwoPersonDm = otherIds.length == 1 && uid != null;
      if (isTwoPersonDm) {
        final circleRows = await Supa.client
            .from('conversation_participants_extra')
            .select('circle_id')
            .eq('conversation_id', widget.conversationId)
            .not('circle_id', 'is', null)
            .limit(1);
        if (!mounted) return;
        isTwoPersonDm = (circleRows as List).isEmpty;
      }
      shapeLoaded = true;
      setState(() {
        _isTwoPersonDm = isTwoPersonDm;
        _conversationShapeLoaded = true;
        _conversationShapeError = null;
      });
      if (uid != null) {
        Presence.focus(uid);
        try {
          final profile = await Supa.getProfile(uid);
          if (mounted) {
            setState(() => _peer = profile ?? _peer);
          }
        } catch (_) {
          // The initial peer remains usable for rendering. A profile failure
          // does not make an otherwise known conversation's composer unsafe.
        }
      }
    } catch (_) {
      if (mounted && !shapeLoaded) {
        final cached = _cachedDirectConversation;
        if (cached != null) {
          _applyCachedDirectConversation(cached);
        } else {
          setState(() {
            _conversationShapeLoaded = false;
            _conversationShapeError =
                "Couldn't load this conversation. Try again.";
            _callsSupported = false;
          });
        }
      }
    } finally {
      if (mounted && _group == null) {
        await _loadRequestState();
        if (mounted) {
          final canCall = !_cachedMetadataActive && _canStartRequestCall;
          if (_callsSupported != canCall) {
            setState(() => _callsSupported = canCall);
          }
        }
      }
    }
  }

  _MessageRow _messageRowFor(
    List<Message> display,
    int index,
    Map<String, Message> replyTargetById,
  ) {
    final msg = display[index];
    final member = _groupMembers[msg.senderId];
    // Resolve the reply target once per row with a map lookup instead of a
    // linear scan over the whole list inside the row builder (was O(rows x
    // messages) per rebuild). The map is built once per list rebuild.
    final replyTarget = msg.replyToId != null
        ? replyTargetById[msg.replyToId]
        : null;
    return _MessageRow(
      msg: msg,
      prev: index > 0 ? display[index - 1] : null,
      next: index + 1 < display.length ? display[index + 1] : null,
      peerId: _group == null ? _peer?.id : msg.senderId,
      peerAvatarUrl: _group == null ? _peer?.avatarUrl : member?.avatarUrl,
      peerName: _group == null
          ? (_peer?.peerInitial ?? '?')
          : (member?.displayName.isNotEmpty == true
              ? member!.displayName
              : 'Member'),
      peerDigitalConfig: _group == null ? _peer?.avatarConfig : null,
      isGroup: _group != null,
      senderName: _group == null ? null : member?.displayName,
      senderAvatarUrl: _group == null ? null : member?.avatarUrl,
      me: Supa.currentUser?.id ?? '',
      onLongPress: _showMessageActions,
      onReactionTap: _toggleReaction,
      replyTarget: replyTarget,
      pendingStatus: _pendingMessages[msg.id]?.status,
      highlightId: _searchHighlightId,
    );
  }

  @override
  void dispose() {
    _ctrl.removeListener(_onDraftChanged);
    unawaited(SecureScreen.disable());
    // Ensure the peer doesn't see an eternal "typing..." indicator: cancel
    // the pulse timer and broadcast false before tearing down the channel.
    _typingTimer?.cancel();
    if (_selfTyping) {
      _selfTyping = false;
      unawaited(Supa.broadcastTyping(widget.conversationId, false));
    }
    Supa.unsubscribeTyping(widget.conversationId);
    _groupChangesSub?.cancel();
    unawaited(_requestChangesSub?.cancel());
    Presence.unfocus(_group == null ? _peer?.id : null);
    _ctrl.dispose();
    _scroll.removeListener(_onScroll);
    _scroll.dispose();
    _focusNode.dispose();
    _peerTypingTimer?.cancel();
    _draftSaveTimer?.cancel();
    _searchHighlightTimer?.cancel();
    ConnectionMonitor.isOnline.removeListener(_outboxConnectivityListener);
    MessageOutbox.revision.removeListener(_onOutboxRevision);
    unawaited(_outboxAuthSubscription?.cancel());
    Supa.chatBackgroundChanged.removeListener(_chatBackgroundListener);
    super.dispose();
  }

  Future<void> _openVoiceNote() async {
    HapticFeedback.lightImpact();
    final outcome = await showDialog<VoiceNoteOutcome>(
      context: context,
      builder: (dialogContext) =>
          _VoiceNoteDialog(conversationId: widget.conversationId),
    );
    if (outcome == null || !outcome.isSuccess || !mounted) return;
    final senderId = Supa.currentUser?.id;
    if (senderId == null || Supa.currentUser?.id != senderId) return;
    final now = DateTime.now();
    final localId = const Uuid().v4();
    final pending = voiceNotePendingMessage(
      outcome: outcome,
      conversationId: widget.conversationId,
      senderId: senderId,
      localId: localId,
      now: now,
      expiry: _messageExpiry,
    );
    try {
      await _addPending(pending);
      await Supa.sendMessage(
        widget.conversationId,
        pending.content,
        expiry: _messageExpiry,
        expectedSenderId: senderId,
        messageId: localId,
      );
      _removePending(localId);
      if (Supa.currentUser?.id != senderId) return;
      // Trigger chat list refresh so the sender sees the updated preview
      Supa.triggerConversationRefresh();
    } catch (e) {
      _markPendingFailed(pending);
      if (mounted && Supa.currentUser?.id == senderId) {
        _unsupported(friendlyErrorMessage(e,
            fallback:
                "That voice note didn't go through. It's still in the box if you want to retry."));
      }
    }
  }

  Future<void> _send() async {
    if (!_conversationShapeLoaded || _conversationShapeError != null) {
      _unsupported(_conversationShapeError ??
          'The conversation is still loading. Please try again.');
      return;
    }
    if (_group == null &&
        (!_requestStateLoaded ||
            _requestStateError != null ||
            !_canParticipateInRequest)) {
      _unsupported(_requestStatus == 'declined'
          ? 'This message request was declined.'
          : _isIncomingRequest
              ? 'Accept the message request before replying.'
              : 'The message request state is still loading.');
      return;
    }
    HapticFeedback.lightImpact();
    final draft = _ctrl.text;
    final content = draft.trim();
    final senderId = Supa.currentUser?.id;
    if (senderId == null ||
        content.isEmpty ||
        _sendingMessage ||
        !mounted ||
        Supa.currentUser?.id != senderId) {
      return;
    }
    if (!ConnectionMonitor.isOnline.value) {
      final validationError = MessageSafety.validateEnvelope(content) ??
          MessageSafety.validateContent(content, checkRateLimit: false);
      if (validationError != null) {
        _unsupported(validationError);
        return;
      }
    }

    setState(() => _sendingMessage = true);
    _typingTimer?.cancel();
    _selfTyping = false;
    unawaited(Supa.broadcastTyping(widget.conversationId, false));
    final replyToId = _replyTo?.id;
    final localId = const Uuid().v4();
    final expiresAt =
        _messageExpiry == null ? null : DateTime.now().add(_messageExpiry!);
    final pending = PendingMessage(
      localId: localId,
      conversationId: widget.conversationId,
      senderId: senderId,
      content: content,
      createdAt: DateTime.now(),
      expiresAt: expiresAt,
      replyToId: replyToId,
    );
    try {
      await _addPending(pending);
      if (!ConnectionMonitor.isOnline.value) {
        // Persist first, then acknowledge the optimistic bubble locally. The
        // app-level coordinator will deliver it when connectivity returns.
        pending.status = 'queued';
        await MessageOutbox.update(pending);
        if (mounted && Supa.currentUser?.id == senderId) {
          if (_ctrl.text == draft) _ctrl.clear();
          setState(() => _replyTo = null);
        }
        unawaited(LocalCache.clearDraftIfMatches(
          senderId,
          widget.conversationId,
          content,
        ));
        _unsupported(
            'No connection. Your message is saved and will send when you are back online.');
        return;
      }
      await Supa.sendMessage(
        widget.conversationId,
        content,
        expiry: _messageExpiry,
        replyToId: replyToId,
        expectedSenderId: senderId,
        messageId: localId,
      );
      _removePending(localId);
      if (Supa.currentUser?.id != senderId) return;
      // Trigger chat list refresh so the sender sees the updated preview
      Supa.triggerConversationRefresh();
      if (!mounted) return;
      if (_ctrl.text == draft) _ctrl.clear();
      unawaited(LocalCache.saveDraft(senderId, widget.conversationId, ''));
      setState(() => _replyTo = null);
      unawaited(Supa.saveDraft(widget.conversationId, '').catchError((_) {}));
      _rollToBottom();
    } catch (e) {
      if (!ConnectionMonitor.isOnline.value) {
        final validationError = MessageSafety.validateEnvelope(content) ??
            MessageSafety.validateContent(content, checkRateLimit: false);
        if (validationError != null) {
          _removePending(localId);
          if (mounted && Supa.currentUser?.id == senderId) {
            _unsupported(validationError);
          }
          return;
        }
      }
      _markPendingFailed(pending);
      if (!ConnectionMonitor.isOnline.value) {
        // A connection can drop during the initial attempt. Keep the durable
        // entry retryable; reconnect synchronization will try it again.
        pending.status = 'queued';
        unawaited(MessageOutbox.update(pending));
        if (mounted && Supa.currentUser?.id == senderId) {
          _unsupported(
              'No connection. Your message is saved and will send when you are back online.');
        }
      } else if (mounted && Supa.currentUser?.id == senderId) {
        _unsupported(friendlyErrorMessage(e,
            fallback:
                "That message didn't go through. It's still in the box if you want to retry."));
      }
    } finally {
      if (mounted) setState(() => _sendingMessage = false);
    }
  }

  /// Pending (optimistic) messages keyed by their local id. These are the
  /// messages sent before the server echoed them back, rendered as a pending
  /// bubble until they reach the server.
  Future<void> _addPending(PendingMessage pm) async {
    if (mounted) {
      setState(() => _pendingMessages[pm.localId] = pm);
    } else {
      _pendingMessages[pm.localId] = pm;
    }
    await MessageOutbox.put(pm);
  }

  void _removePending(String localId) {
    if (mounted) {
      setState(() => _pendingMessages.remove(localId));
    } else {
      _pendingMessages.remove(localId);
    }
    unawaited(MessageOutbox.remove(localId));
  }

  void _markPendingFailed(PendingMessage item) {
    if (item.status == 'sent') return;
    item.status = 'failed';
    item.retryCount += 1;
    unawaited(MessageOutbox.update(item));
    if (mounted && Supa.currentUser?.id == item.senderId) setState(() {});
  }

  /// The messages the UI should render: server rows merged with in-flight
  /// pending rows, deduplicated and sorted oldest-to-newest.
  List<Message> _displayMessages(List<Message> serverMessages) {
    final senderId = Supa.currentUser?.id;
    final pending = _pendingMessages.values
        .where((pm) =>
            pm.senderId == senderId &&
            (pm.status == 'sending' ||
                pm.status == 'queued' ||
                pm.status == 'failed'))
        .toList();
    final byId = <String, Message>{};
    for (final m in serverMessages) {
      if (!byId.containsKey(m.id)) byId[m.id] = m;
    }
    for (final pm in pending) {
      byId[pm.localId] = pm.toOptimisticMessage();
    }
    final merged = <Message>[];
    final seen = <String>{};
    for (final m in byId.values) {
      if (seen.add(m.id)) merged.add(m);
    }
    merged.sort((a, b) => a.createdAt.compareTo(b.createdAt));
    return merged;
  }

  void _resolveUnreadDivider(List<Message> messages) {
    if (_unreadDividerResolved || messages.isEmpty) return;
    final currentUserId = Supa.currentUser?.id;
    if (currentUserId == null) return;
    _unreadDividerId = firstUnreadInboundMessageId(messages, currentUserId);
    _unreadDividerResolved = true;
  }

  /// Mark unread messages as read. Called once when the chat opens and again
  /// when new messages arrive (detected by comparing the message count/id).
  void _markUnreadAsReadIfNeeded(List<Message> messages) {
    final currentUserId = Supa.currentUser?.id;
    if (messages.isEmpty || currentUserId == null) return;
    // Only mark if the message list changed since the last time we marked read.
    // This avoids calling the RPC on every rebuild.
    final lastId = messages.last.id;
    final listChanged = messages.length != _lastMarkedMessageCount ||
        lastId != _lastMarkedMessageId;
    if (!listChanged) return;
    // Check if there are any unread inbound messages
    final hasUnread = messages
        .any((m) => m.senderId != currentUserId && m.readAt == null);
    if (!hasUnread) return;
    _lastMarkedMessageCount = messages.length;
    _lastMarkedMessageId = lastId;
    // Reset the unread divider so it recomputes on the next emission
    // with updated read states.
    _unreadDividerResolved = false;
    // The RPC marks all unread messages in the conversation at once.
    unawaited(Supa.markRead(widget.conversationId));
  }

  void _onTypingChanged(String text) {
    if (text.trim().isEmpty) {
      _typingTimer?.cancel();
      if (_selfTyping) {
        _selfTyping = false;
        unawaited(Supa.broadcastTyping(widget.conversationId, false));
      }
      return;
    }
    final now = DateTime.now();
    final pulse = !_selfTyping ||
        _lastTypingPulse == null ||
        now.difference(_lastTypingPulse!) >= const Duration(milliseconds: 1500);
    if (pulse) {
      _selfTyping = true;
      _lastTypingPulse = now;
      unawaited(Supa.broadcastTyping(widget.conversationId, true));
    }
    _typingTimer?.cancel();
    _typingTimer = Timer(const Duration(seconds: 2), () {
      _selfTyping = false;
      unawaited(Supa.broadcastTyping(widget.conversationId, false));
    });
  }

  void _rollToBottom() {
    if (!_scroll.hasClients) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_scroll.hasClients) return;
      _scroll.animateTo(_scroll.position.maxScrollExtent,
          duration: const Duration(milliseconds: 250), curve: Curves.easeOut);
    });
  }

  /// Scroll to roughly the position of [messageIndex] out of [totalMessages].
  /// Optionally highlight the message at [highlightId] after scroll.
  void _scrollToMessage(int messageIndex, int totalMessages,
      {String? highlightId}) {
    if (!_scroll.hasClients || totalMessages == 0) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_scroll.hasClients) return;
      final max = _scroll.position.maxScrollExtent;
      final target =
          (messageIndex / (totalMessages - 1).clamp(1, 999999)) * max;
      _scroll.animateTo(target.clamp(0.0, max),
          duration: const Duration(milliseconds: 350), curve: Curves.easeInOut);
    });
    if (highlightId != null) {
      _searchHighlightTimer?.cancel();
      setState(() => _searchHighlightId = highlightId);
      _searchHighlightTimer = Timer(const Duration(seconds: 3), () {
        if (mounted) setState(() => _searchHighlightId = null);
      });
    }
  }

  Future<void> _refreshChat() async {
    Supa.triggerConversationRefresh();
    await Supa.refreshMessages(widget.conversationId);
  }

  void _onRetry() {
    if (mounted) setState(() {});
    unawaited(_refreshChat());
  }

  void _unsupported(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message), behavior: SnackBarBehavior.floating),
    );
  }

  Future<void> _showOutbox() async {
    final senderId = Supa.currentUser?.id;
    if (senderId == null) return;
    await MessageOutbox.load();
    if (!mounted || Supa.currentUser?.id != senderId) return;
    final items = _outboxFor(senderId)
        .where((item) => item.status == 'failed' || item.status == 'queued')
        .toList();
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: Theme.of(context).colorScheme.surface,
      builder: (sheetContext) => StreamBuilder<AuthState>(
        stream: Supa.authStateChanges,
        builder: (context, _) {
          if (Supa.currentUser?.id != senderId) return const SizedBox.shrink();
          return _buildOutboxSheet(sheetContext, items, senderId);
        },
      ),
    );
  }

  Future<void> _showScheduledMessages() async {
    final senderId = Supa.currentUser?.id;
    if (senderId == null || !mounted) return;
    List<scheduled.ScheduledMessage> items = [];
    String? error;
    try {
      items = (await scheduled.ScheduledMessages.list())
          .where((item) =>
              item.senderId == senderId &&
              item.conversationId == widget.conversationId)
          .toList()
        ..sort((a, b) => a.scheduledAt.compareTo(b.scheduledAt));
    } catch (e) {
      error = friendlyErrorMessage(e,
          fallback: "Couldn't load scheduled messages.");
    }
    if (!mounted) return;

    await showDialog<void>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: const Text('Scheduled messages'),
          content: SizedBox(
            width: double.maxFinite,
            child: error != null
                ? Text(error)
                : items.isEmpty
                    ? const Text('Nothing is scheduled in this chat.')
                    : ListView.builder(
                        shrinkWrap: true,
                        itemCount: items.length,
                        itemBuilder: (_, index) {
                          final item = items[index];
                          return ListTile(
                            contentPadding: EdgeInsets.zero,
                            title: Text(item.content,
                                maxLines: 2, overflow: TextOverflow.ellipsis),
                            subtitle: Text(
                              'Sends ${DateFormat.yMMMd().add_jm().format(item.scheduledAt.toLocal())}',
                            ),
                            trailing: IconButton(
                              tooltip: 'Cancel',
                              icon: const Icon(PhosphorIconsRegular.trash),
                              onPressed: () async {
                                try {
                                  await scheduled.ScheduledMessages.cancel(
                                      item.id);
                                  setDialogState(() => items.remove(item));
                                } catch (e) {
                                  if (mounted) {
                                    _unsupported(friendlyErrorMessage(e,
                                        fallback:
                                            "Couldn't cancel the scheduled message."));
                                  }
                                }
                              },
                            ),
                          );
                        },
                      ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('Close'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildOutboxSheet(
    BuildContext sheetContext,
    List<PendingMessage> items,
    String senderId,
  ) =>
      SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
          child: items.isEmpty
              ? const SizedBox(
                  height: 80,
                  child: Center(child: Text('No messages waiting to send.')),
                )
              : Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text('Message outbox',
                        style: TextStyle(
                            color: Theme.of(context).colorScheme.onSurface,
                            fontSize: 17,
                            fontWeight: FontWeight.w700)),
                    const SizedBox(height: 8),
                    for (final item in items)
                      ListTile(
                        contentPadding: EdgeInsets.zero,
                        leading: Icon(
                          item.status == 'failed'
                              ? PhosphorIconsRegular.warningCircle
                              : PhosphorIconsRegular.paperPlaneTilt,
                          color: item.status == 'failed'
                              ? Colors.orangeAccent
                              : Theme.of(context).colorScheme.primary,
                        ),
                        title: Text(item.content,
                            maxLines: 2, overflow: TextOverflow.ellipsis),
                        subtitle: Text(item.status == 'failed'
                            ? 'Waiting for retry'
                            : 'Waiting for connection'),
                        trailing: IconButton(
                          tooltip: 'Retry now',
                          icon: const Icon(PhosphorIconsRegular.arrowClockwise),
                          onPressed: () async {
                            if (Supa.currentUser?.id != senderId) return;
                            item.status = 'queued';
                            await MessageOutbox.update(item);
                            if (mounted && Supa.currentUser?.id == senderId) {
                              setState(
                                  () => _pendingMessages[item.localId] = item);
                            }
                            if (sheetContext.mounted) {
                              Navigator.pop(sheetContext);
                            }
                            if (Supa.currentUser?.id == senderId) {
                              await _flushOutbox();
                            }
                          },
                        ),
                      ),
                  ],
                ),
        ),
      );

  Future<Map<String, DateTime?>> _fetchMuteEnds() async {
    final user = Supa.currentUser;
    if (user == null) return <String, DateTime?>{};
    try {
      final row = await Supabase.instance.client
          .from('bro_notification_preferences')
          .select('muted_conversations')
          .eq('user_id', user.id)
          .maybeSingle();
      final raw = row?['muted_conversations'];
      if (raw is! Map) return <String, DateTime?>{};
      final result = <String, DateTime?>{};
      raw.forEach((key, value) {
        if (key is! String) return;
        final until = value is Map ? value['until'] : null;
        result[key] = until == null ? null : DateTime.tryParse('$until');
      });
      return result;
    } catch (e) {
      debugPrint('Could not load notification mutes: $e');
      return <String, DateTime?>{};
    }
  }

  Future<void> _setConversationMute(DateTime? until) async {
    final conversationId = widget.conversationId;
    try {
      await Supabase.instance.client.rpc('set_conversation_mute', params: {
        'p_conversation_id': conversationId,
        'p_until': until?.toUtc().toIso8601String(),
      });
      if (!mounted) return;
      setState(() {
        if (until == null) {
          _muteEnds.remove(conversationId);
        } else {
          _muteEnds[conversationId] = until;
        }
      });
    } catch (e) {
      if (mounted) {
        _unsupported(friendlyErrorMessage(e,
            fallback: "Couldn't update notification mutes. Please try again."));
      }
    }
  }

  Future<void> _showMuteOptions(BuildContext sheetContext) async {
    final options = <(String, DateTime?, IconData)>[
      ('Unmute', null, PhosphorIconsRegular.bellRinging),
      (
        'Mute for 8 hours',
        DateTime.now().add(const Duration(hours: 8)),
        PhosphorIconsRegular.timer
      ),
      (
        'Mute for 1 week',
        DateTime.now().add(const Duration(days: 7)),
        PhosphorIconsRegular.calendarBlank
      ),
      (
        'Mute always',
        DateTime(2099, 12, 31, 23, 59),
        PhosphorIconsRegular.bellSlash
      ),
    ];
    await showModalBottomSheet<void>(
      context: sheetContext,
      backgroundColor: Theme.of(sheetContext).colorScheme.surface,
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Padding(
              padding: EdgeInsets.fromLTRB(20, 16, 20, 8),
              child: Align(
                alignment: Alignment.centerLeft,
                child: Text(
                  'Notifications',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
                ),
              ),
            ),
            for (final option in options)
              ListTile(
                leading: Icon(option.$3),
                title: Text(option.$1),
                onTap: () {
                  Navigator.pop(context);
                  unawaited(_setConversationMute(option.$2));
                },
              ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
  }

  String _muteLabel(DateTime? until) {
    if (until == null) return '';
    final now = DateTime.now();
    if (until.isAfter(now)) {
      final diff = until.difference(now);
      if (diff < const Duration(hours: 1)) return ' · ${diff.inMinutes}m';
      if (diff < const Duration(days: 1)) return ' · ${diff.inHours}h';
      if (diff < const Duration(days: 30)) return ' · ${diff.inDays}d';
    }
    return ' · always';
  }

  /// Per-conversation alert overrides (sound + previews). These live in
  /// `bro_notification_preferences.per_conversation` and feed the same
  /// deterministic policy the push layer uses — but they are presentation
  /// only, so no message content is ever stored.
  Future<void> _showNotificationControls(BuildContext sheetContext) async {
    final conversationId = widget.conversationId;
    final user = Supa.currentUser;
    if (user == null) return;
    late final NotificationPreferences prefs;
    try {
      prefs = await NotificationPreferencesService.load(user.id);
    } catch (_) {
      prefs = const NotificationPreferences();
    }
    if (!mounted || !sheetContext.mounted) return;
    final current =
        prefs.forConversation(conversationId) ?? const <String, dynamic>{};
    final sound = current['sound'] as bool? ?? prefs.soundEnabled;
    final previews = current['previews'] as bool? ?? prefs.previewsEnabled;

    // Captured into a local so the sheet builder is not built from a context
    // that is stale across the async gap above.
    final dialogContext = sheetContext;
    await showModalBottomSheet<void>(
      context: dialogContext,
      backgroundColor: Theme.of(dialogContext).colorScheme.surface,
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Padding(
              padding: EdgeInsets.fromLTRB(20, 16, 20, 8),
              child: Align(
                alignment: Alignment.centerLeft,
                child: Text(
                  'Conversation notifications',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
                ),
              ),
            ),
            SwitchListTile(
              secondary: const Icon(PhosphorIconsRegular.speakerHigh),
              title: const Text('Sound'),
              subtitle: Text(sound == prefs.soundEnabled
                  ? 'Using global setting'
                  : 'Overrides the global sound setting'),
              value: sound,
              onChanged: (v) async {
                await NotificationPreferencesService.setConversationSound(
                    user.id, conversationId, v);
                if (mounted) setState(() {});
              },
            ),
            SwitchListTile(
              secondary: const Icon(PhosphorIconsRegular.eye),
              title: const Text('Message previews'),
              subtitle: Text(previews == prefs.previewsEnabled
                  ? 'Using global setting'
                  : 'Overrides the global preview setting'),
              value: previews,
              onChanged: (v) async {
                await NotificationPreferencesService.setConversationPreviews(
                    user.id, conversationId, v);
                if (mounted) setState(() {});
              },
            ),
            ListTile(
              leading: const Icon(PhosphorIconsRegular.bellSlash),
              title: const Text('Mute this conversation'),
              subtitle: const Text('Stop all alerts, even mentions'),
              onTap: () {
                Navigator.pop(context);
                _showMuteOptions(context);
              },
            ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
  }

  Future<void> _showChatMenu(BuildContext context) async {
    final muteEnds = await _fetchMuteEnds();
    if (!mounted) return;
    final conversationId = widget.conversationId;
    final mutedUntil = muteEnds[conversationId];
    final dialogContext = context;
    // ignore: use_build_context_synchronously
    showModalBottomSheet(
      // ignore: use_build_context_synchronously
      context: dialogContext,
      // ignore: use_build_context_synchronously
      backgroundColor: Theme.of(dialogContext).colorScheme.surface,
      builder: (_) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            _MenuTile(
              icon: PhosphorIconsRegular.magnifyingGlass,
              label: 'Search in conversation',
              onTap: () {
                Navigator.pop(context);
                WidgetsBinding.instance.addPostFrameCallback((_) {
                  if (mounted) _showSearchSheet(context);
                });
              },
            ),
            if (_pendingMessages.values.any(
                (item) => item.status == 'failed' || item.status == 'queued'))
              _MenuTile(
                icon: PhosphorIconsRegular.trayArrowUp,
                label: 'Message outbox',
                onTap: () {
                  Navigator.pop(context);
                  _showOutbox();
                },
              ),
            _MenuTile(
              icon: PhosphorIconsRegular.bellSlash,
              label: mutedUntil == null
                  ? 'Mute notifications'
                  : 'Notifications muted${_muteLabel(mutedUntil)}',
              onTap: () {
                Navigator.pop(context);
                _showMuteOptions(context);
              },
            ),
            _MenuTile(
              icon: PhosphorIconsRegular.slidersHorizontal,
              label: 'Notification controls',
              onTap: () {
                Navigator.pop(context);
                WidgetsBinding.instance.addPostFrameCallback((_) {
                  if (mounted) _showNotificationControls(context);
                });
              },
            ),
            _MenuTile(
              icon: PhosphorIconsRegular.paperPlaneTilt,
              label: 'Scheduled messages',
              onTap: () {
                Navigator.pop(context);
                WidgetsBinding.instance.addPostFrameCallback((_) {
                  if (mounted) _showScheduledMessages();
                });
              },
            ),
            _MenuTile(
              icon: PhosphorIconsRegular.timer,
              label:
                  'Disappearing messages${_messageExpiry == null ? '' : ' · ${_expiryLabel(_messageExpiry!)}'}',
              onTap: () {
                Navigator.pop(context);
                _chooseMessageExpiry();
              },
            ),
            _MenuTile(
              icon: _group != null ? PhosphorIconsRegular.info : PhosphorIconsRegular.user,
              label: _group != null ? 'Group info' : 'View profile',
              onTap: () {
                Navigator.pop(context);
                final group = _group;
                final peer = _peer;
                WidgetsBinding.instance.addPostFrameCallback((_) {
                  if (!mounted) return;
                  if (group != null) {
                    context.push('/groups/${group.id}');
                    return;
                  }
                  if (peer == null) {
                    _unsupported(
                        "That profile is still loading. Try again in a moment.");
                    return;
                  }
                  context.push('/profile/${peer.id}');
                });
              },
            ),
            if (_group == null)
              _MenuTile(
                icon: PhosphorIconsRegular.sparkle,
                label: 'Friendship timeline',
                onTap: () {
                  Navigator.pop(context);
                  final peer = _peer;
                  WidgetsBinding.instance.addPostFrameCallback((_) {
                    if (!mounted) return;
                    if (peer == null) {
                      _unsupported(
                          "That friendship is still loading. Try again in a moment.");
                      return;
                    }
                    context.push('/friendship-timeline/${peer.id}',
                        extra: peer);
                  });
                },
              ),
            if (!_conversationLocked)
              _MenuTile(
                icon: PhosphorIconsRegular.lock,
                label: 'Lock conversation',
                onTap: () {
                  Navigator.pop(context);
                  WidgetsBinding.instance.addPostFrameCallback((_) {
                    if (mounted) _lockConversation();
                  });
                },
              )
            else
              _MenuTile(
                icon: PhosphorIconsRegular.lockOpen,
                label: 'Unlock conversation',
                onTap: () {
                  Navigator.pop(context);
                  WidgetsBinding.instance.addPostFrameCallback((_) {
                    if (mounted) _unlockConversation();
                  });
                },
              ),
            if (_group == null) ...[
              _MenuTile(
                icon: PhosphorIconsRegular.flag,
                label: 'Report user',
                onTap: () {
                  Navigator.pop(context);
                  WidgetsBinding.instance.addPostFrameCallback((_) {
                    if (mounted) _reportUser();
                  });
                },
              ),
              _MenuTile(
                icon: PhosphorIconsRegular.prohibit,
                label: 'Block user',
                onTap: () {
                  Navigator.pop(context);
                  WidgetsBinding.instance.addPostFrameCallback((_) {
                    if (mounted) _blockUser();
                  });
                },
              ),
            ],
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
  }

  Future<void> _reportUser() async {
    if (_group != null) return;
    final peer = _peer;
    if (peer == null) {
      _unsupported("That profile is still loading. Try again in a moment.");
      return;
    }
    final detailsCtrl = TextEditingController();
    String chosen = 'spam';
    try {
      final submitted = await showDialog<bool>(
        context: context,
        builder: (ctx) => StatefulBuilder(
          builder: (ctx, setLocal) => AlertDialog(
            backgroundColor: Theme.of(context).colorScheme.surface,
            title: Text('Report @${peer.username}',
                style:
                    TextStyle(color: Theme.of(context).colorScheme.onSurface)),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Why are you reporting this person?',
                      style: TextStyle(
                          color: Theme.of(context).colorScheme.onSurfaceVariant,
                          fontSize: 13)),
                  const SizedBox(height: 8),
                  RadioGroup<String>(
                    groupValue: chosen,
                    onChanged: (v) {
                      if (v == null) return;
                      setLocal(() => chosen = v);
                    },
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        for (final option in const [
                          ('spam', 'Spam'),
                          ('harassment', 'Harassment'),
                          ('hate', 'Hate or abuse'),
                          ('other', 'Something else'),
                        ])
                          RadioListTile<String>(
                            dense: true,
                            value: option.$1,
                            title: Text(option.$2,
                                style: TextStyle(
                                    color: Theme.of(context)
                                        .colorScheme
                                        .onSurface)),
                          ),
                      ],
                    ),
                  ),
                  TextField(
                    controller: detailsCtrl,
                    maxLines: 3,
                    style: TextStyle(
                        color: Theme.of(context).colorScheme.onSurface),
                    decoration: const InputDecoration(
                      labelText: 'Details (optional)',
                      hintText: 'What happened?',
                    ),
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(
                  onPressed: () => Navigator.pop(ctx, false),
                  child: const Text('Cancel')),
              FilledButton(
                  onPressed: () => Navigator.pop(ctx, true),
                  child: const Text('Submit report')),
            ],
          ),
        ),
      );
      if (submitted != true) return;
      await Supa.reportUser(
        userId: peer.id,
        reason: chosen,
        details:
            detailsCtrl.text.trim().isEmpty ? null : detailsCtrl.text.trim(),
      );
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Thanks. We received your report.')));
      }
    } catch (e) {
      _unsupported(friendlyErrorMessage(e,
          fallback: "We couldn't send that report. Try again?"));
    } finally {
      detailsCtrl.dispose();
    }
  }

  Future<void> _blockUser() async {
    if (_group != null) return;
    final peer = _peer;
    if (peer == null) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: Theme.of(context).colorScheme.surface,
        title: Text('Block @${peer.username}?',
            style: TextStyle(color: Theme.of(context).colorScheme.onSurface)),
        content: Text(
            'You will no longer receive messages or calls from this person.',
            style: TextStyle(
                color: Theme.of(context).colorScheme.onSurfaceVariant)),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancel')),
          TextButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Block', style: TextStyle(color: Colors.red))),
        ],
      ),
    );
    if (confirmed == true) {
      await Supa.blockUser(peer.id);
      if (mounted && context.canPop()) context.pop(); // Close the chat screen
    }
  }

  Future<void> _showReactionPicker(Message message) async {
    // If the message already has reactions, toggle them directly by tapping
    // the reaction row. This picker is only for adding new reactions.
    await showModalBottomSheet(
      context: context,
      backgroundColor: Theme.of(context).colorScheme.surface,
      builder: (sheetContext) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.all(16),
              child: Text(
                'React to message',
                style: TextStyle(
                    color: Theme.of(context).colorScheme.onSurface,
                    fontSize: 16,
                    fontWeight: FontWeight.w600),
              ),
            ),
            const Divider(height: 1),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              child: Wrap(
                spacing: 12,
                runSpacing: 12,
                children: const [
                  '👍',
                  '❤️',
                  '😂',
                  '😮',
                  '😢',
                  '😡',
                  '🎉',
                  '👏',
                  '🙏',
                  '🔥',
                ]
                    .asMap()
                    .entries
                    .map((entry) => FadeSlideIn(
                          index: entry.key,
                          child: _ReactionPickerItem(emoji: entry.value),
                        ))
                    .toList(),
              ),
            ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    ).then((emoji) async {
      if (mounted && emoji is String) {
        try {
          await Supa.addReaction(message.id, emoji);
        } catch (_) {
          if (mounted) _unsupported('Could not add reaction.');
        }
      }
    });
  }

  /// Toggle a reaction on a message (add if not present, remove if present).
  Future<void> _toggleReaction(String messageId, String emoji) async {
    final reactions = await Supa.getReactions(messageId);
    final me = Supa.currentUser;
    if (me == null) return;
    final hasReacted =
        reactions.any((r) => r['emoji'] == emoji && r['user_id'] == me.id);
    if (hasReacted) {
      await Supa.removeReaction(messageId, emoji);
    } else {
      if (mounted) {
        await Supa.addReaction(messageId, emoji);
      }
    }
  }

  /// Show the edit history for a message.
  Future<void> _showEditHistory(Message message) async {
    try {
      final history = await Supa.fetchEditHistory(message.id);
      if (!mounted) return;
      showDialog(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: const Text('Edit history'),
          content: SizedBox(
            width: double.maxFinite,
            child: ListView.builder(
              shrinkWrap: true,
              itemCount: history.length,
              itemBuilder: (context, index) {
                final entry = history[index];
                final editedAt = DateTime.parse(entry['edited_at'] as String);
                return Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Edit ${index + 1} · ${_formatDateTime(editedAt)}',
                        style: TextStyle(
                            color:
                                Theme.of(context).colorScheme.onSurfaceVariant,
                            fontSize: 12,
                            fontWeight: FontWeight.w500),
                      ),
                      const SizedBox(height: 4),
                      Container(
                        padding: const EdgeInsets.all(8),
                        decoration: BoxDecoration(
                          color: Theme.of(context)
                              .colorScheme
                              .surfaceContainerHighest,
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Before:',
                              style: const TextStyle(
                                  color: Colors.redAccent,
                                  fontSize: 11,
                                  fontWeight: FontWeight.w500),
                            ),
                            Text(
                              entry['previous_content'] as String,
                              style: TextStyle(
                                  color:
                                      Theme.of(context).colorScheme.onSurface,
                                  fontSize: 14),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              'After:',
                              style: const TextStyle(
                                  color: Colors.green,
                                  fontSize: 11,
                                  fontWeight: FontWeight.w500),
                            ),
                            Text(
                              entry['new_content'] as String,
                              style: TextStyle(
                                  color:
                                      Theme.of(context).colorScheme.onSurface,
                                  fontSize: 14),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                );
              },
            ),
          ),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(dialogContext),
                child: const Text('Close'))
          ],
        ),
      );
    } catch (e) {
      if (mounted) {
        _unsupported(
            friendlyErrorMessage(e, fallback: "Couldn't load edit history."));
      }
    }
  }

  String _formatDateTime(DateTime dt) {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final date = DateTime(dt.year, dt.month, dt.day);
    final diff = date.difference(today).inDays;
    final time =
        '${dt.hour.toString().padLeft(2, '0')}:${dt.minute.toString().padLeft(2, '0')}';
    if (diff == 0) return 'Today at $time';
    if (diff == -1) return 'Yesterday at $time';
    return '${dt.month}/${dt.day}/${dt.year} at $time';
  }

  Future<void> _showMessageActions(Message message) async {
    final isMine = message.senderId == Supa.currentUser!.id;
    // Editing stays out of the UI until message revisions are handled safely.
    final messageAge = DateTime.now().difference(message.createdAt);
    final canDeleteForEveryone =
        isMine && messageAge <= const Duration(hours: 1);
    final action = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: Theme.of(context).colorScheme.surface,
      builder: (sheetContext) => SafeArea(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
        if (isMine)
          ListTile(
              leading: Icon(message.pinnedAt == null
                  ? PhosphorIconsRegular.pushPin
                  : PhosphorIconsFill.pushPin),
              title: Text(
                  message.pinnedAt == null ? 'Pin message' : 'Unpin message'),
              onTap: () {
                HapticFeedback.selectionClick();
                Navigator.pop(sheetContext, 'pin');
              }),
        if (canDeleteForEveryone)
          ListTile(
              leading: const Icon(PhosphorIconsRegular.trash,
                  color: Colors.redAccent),
              title: const Text('Delete for everyone',
                  style: TextStyle(color: Colors.redAccent)),
              onTap: () {
                HapticFeedback.heavyImpact();
                Navigator.pop(sheetContext, 'delete_for_everyone');
              }),
        ListTile(
            leading: const Icon(PhosphorIconsRegular.trash, color: Colors.redAccent),
            title: const Text('Delete for me',
                style: TextStyle(color: Colors.redAccent)),
            onTap: () {
              HapticFeedback.heavyImpact();
              Navigator.pop(sheetContext, 'delete');
            }),
        ListTile(
            leading: const Icon(PhosphorIconsRegular.smiley),
            title: const Text('Add reaction'),
            onTap: () {
              HapticFeedback.selectionClick();
              Navigator.pop(sheetContext, 'react');
            }),
        if (message.editedAt != null)
          ListTile(
              leading: const Icon(PhosphorIconsRegular.clockCounterClockwise),
              title: const Text('View edit history'),
              onTap: () => Navigator.pop(sheetContext, 'edit_history')),
        ListTile(
            leading: const Icon(PhosphorIconsRegular.arrowCounterClockwise),
            title: const Text('Reply'),
            onTap: () {
              HapticFeedback.selectionClick();
              Navigator.pop(sheetContext, 'reply');
            }),
        // A poll snapshot belongs to its original message and poll row. Do
        // not offer forwarding that would copy it into another conversation.
        if (message.contentFormat != LegacyMessageCodec.poll)
          ListTile(
              leading: const Icon(PhosphorIconsRegular.arrowRight),
              title: const Text('Forward'),
              onTap: () => Navigator.pop(sheetContext, 'forward')),
        ListTile(
            leading: const Icon(PhosphorIconsRegular.copy),
            title: const Text('Copy'),
            onTap: () => Navigator.pop(sheetContext, 'copy')),
        const SizedBox(height: 8),
      ])),
    );
    try {
      if (action == 'pin') {
        await Supa.setMessagePinned(message.id, message.pinnedAt == null);
      }
      if (action == 'copy') {
        await Clipboard.setData(ClipboardData(text: message.content));
      }
      if (action == 'edit_history' && mounted) {
        await _showEditHistory(message);
      }
      if (action == 'delete_for_everyone' && mounted) {
        final confirm = await showDialog<bool>(
            context: context,
            builder: (dialogContext) => AlertDialog(
                  title: const Text('Delete for everyone'),
                  content: const Text(
                      'This will remove the message for all participants. This action cannot be undone.'),
                  actions: [
                    TextButton(
                        onPressed: () => Navigator.pop(dialogContext, false),
                        child: const Text('Cancel')),
                    HoldToDeleteButton(
                        label: 'Delete for everyone',
                        semanticsLabel: 'Hold to delete for everyone',
                        onConfirm: () => Navigator.pop(dialogContext, true))
                  ],
                ));
        if (confirm == true) {
          await Supa.deleteMessageForEveryone(message.id);
        }
      }
      if (action == 'delete' && mounted) {
        final confirm = await showDialog<bool>(
            context: context,
            builder: (dialogContext) => AlertDialog(
                  title: const Text('Delete for me'),
                  content: const Text(
                      'This will remove the message only from your view.'),
                  actions: [
                    TextButton(
                        onPressed: () => Navigator.pop(dialogContext, false),
                        child: const Text('Cancel')),
                    HoldToDeleteButton(
                        label: 'Delete',
                        semanticsLabel: 'Hold to delete',
                        onConfirm: () => Navigator.pop(dialogContext, true))
                  ],
                ));
        if (confirm == true) {
          await Supa.deleteMessage(message.id);
        }
      }
      if (action == 'react') {
        _showReactionPicker(message);
      }
      if (action == 'reply' && mounted) {
        setState(() => _replyTo = message);
      }
      if (action == 'forward' && mounted) {
        await _showForwardSheet(message);
      }
    } catch (e) {
      if (mounted) {
        _unsupported(friendlyErrorMessage(e,
            fallback: "We couldn't update that message. Please try again."));
      }
    }
  }

  void _showAttachSheet(BuildContext context) {
    HapticFeedback.selectionClick();
    showModalBottomSheet(
      context: context,
      backgroundColor: Theme.of(context).colorScheme.surface,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (_) => SafeArea(
        child: Padding(
          padding: EdgeInsets.fromLTRB(
              20, 12, 20, 24 + MediaQuery.of(context).viewInsets.bottom),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 36,
                height: 4,
                decoration: BoxDecoration(
                  color: Theme.of(context)
                      .colorScheme
                      .onSurfaceVariant
                      .withValues(alpha: 0.35),
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
              const SizedBox(height: 18),
              // Wrap grid so the sheet never overflows on narrow screens and
              // consume the full width on tablets/desktop. Each tile keeps a
              // comfortable minimum tap target.
              Wrap(
                spacing: 8,
                runSpacing: 16,
                alignment: WrapAlignment.center,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  _AttachActionItem(
                    icon: PhosphorIconsRegular.images,
                    label: 'Gallery',
                    color: Theme.of(context).colorScheme.tertiary,
                    onTap: () {
                      Navigator.pop(context);
                      _pickPhoto();
                    },
                  ),
                  _AttachActionItem(
                    icon: PhosphorIconsRegular.camera,
                    label: 'Camera',
                    color: Theme.of(context).colorScheme.secondary,
                    onTap: () {
                      Navigator.pop(context);
                      _pickPhoto(camera: true);
                    },
                  ),
                  _AttachActionItem(
                    icon: PhosphorIconsRegular.file,
                    label: 'Document',
                    color: Theme.of(context).colorScheme.primary,
                    onTap: () {
                      Navigator.pop(context);
                      _pickDocument();
                    },
                  ),
                  _AttachActionItem(
                    icon: PhosphorIconsRegular.gif,
                    label: 'GIF',
                    color: Theme.of(context).colorScheme.tertiary,
                    onTap: () {
                      Navigator.pop(context);
                      _showGifPicker();
                    },
                  ),
                  _AttachActionItem(
                    icon: PhosphorIconsRegular.sparkle,
                    label: 'Stickers',
                    color: Theme.of(context).colorScheme.primary,
                    iconColor: Theme.of(context).colorScheme.onPrimary,
                    onTap: () {
                      Navigator.pop(context);
                      _showStickerPicker();
                    },
                  ),
                  _AttachActionItem(
                    icon: PhosphorIconsRegular.chartBar,
                    label: 'Poll',
                    color: Theme.of(context).colorScheme.primary,
                    onTap: () {
                      Navigator.pop(context);
                      _showPollComposer();
                    },
                  ),
                  _AttachActionItem(
                    icon: PhosphorIconsRegular.paperPlaneTilt,
                    label: 'Schedule',
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                    onTap: () {
                      Navigator.pop(context);
                      _showSchedulePicker();
                    },
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// Show an emoji picker bottom sheet and insert the chosen emoji.
  void _showEmojiPicker() {
    HapticFeedback.selectionClick();
    showModalBottomSheet(
      context: context,
      backgroundColor: Theme.of(context).colorScheme.surface,
      builder: (_) => SafeArea(
        child: SizedBox(
          height: 300,
          child: _EmojiPicker(onEmojiSelected: (emoji) {
            _ctrl.text += emoji;
            _ctrl.selection = TextSelection.fromPosition(
              TextPosition(offset: _ctrl.text.length),
            );
            Navigator.pop(context);
          }),
        ),
      ),
    );
  }

  /// Pick a date and time, then queue the current draft for server delivery.
  Future<void> _showSchedulePicker() async {
    final content = _ctrl.text.trim();
    if (content.isEmpty) {
      _unsupported('Type a message first.');
      return;
    }
    if (content.length > 4000) {
      _unsupported('Scheduled messages must be 4000 characters or less.');
      return;
    }

    final now = DateTime.now();
    final next = now.add(const Duration(hours: 1));
    final date = await showDatePicker(
      context: context,
      initialDate: next,
      firstDate: DateTime(now.year, now.month, now.day),
      lastDate: now.add(const Duration(days: 365)),
    );
    if (date == null || !mounted) return;

    final time = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(next),
    );
    if (time == null || !mounted) return;

    final scheduledAt = DateTime(
      date.year,
      date.month,
      date.day,
      time.hour,
      time.minute,
    );
    if (!scheduledAt.isAfter(DateTime.now())) {
      _unsupported('Pick a time in the future.');
      return;
    }

    final reply = _replyTo;
    try {
      await scheduled.ScheduledMessages.schedule(
        conversationId: widget.conversationId,
        content: content,
        scheduledAt: scheduledAt,
        replyToId: reply?.id,
      );
      if (!mounted) return;
      _ctrl.clear();
      setState(() => _replyTo = null);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Scheduled for ${DateFormat.yMMMd().add_jm().format(scheduledAt)}',
          ),
          behavior: SnackBarBehavior.floating,
        ),
      );
    } catch (e) {
      if (!mounted) return;
      _unsupported(friendlyErrorMessage(e,
          fallback: "Couldn't schedule that message. Please try again."));
    }
  }

  Future<void> _showGifPicker() async {
    if (!mounted) return;
    const configuredApiKey = String.fromEnvironment('GIPHY_API_KEY');
    final apiKey = configuredApiKey.trim();
    if (apiKey.isEmpty) {
      _unsupported(
          'GIF search is not configured. Build with GIPHY_API_KEY to enable it.');
      return;
    }
    final sheetHeight =
        (MediaQuery.of(context).size.height * 0.78).clamp(280.0, 620.0);
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Theme.of(context).colorScheme.surface,
      builder: (sheetContext) => SafeArea(
        child: SizedBox(
          height: sheetHeight,
          child: _GifPicker(
            apiKey: apiKey,
            onGifSelected: (url) async {
              Navigator.pop(sheetContext);
              await _sendGif(url);
            },
          ),
        ),
      ),
    );
  }

  Future<void> _sendGif(String giphyUrl) async {
    final senderId = Supa.currentUser?.id;
    if (senderId == null) return;
    try {
      final attachment = await Supa.uploadAttachmentFromUrl(
          widget.conversationId, giphyUrl, 'gif');
      if (!mounted || Supa.currentUser?.id != senderId) return;
      await Supa.sendMessage(
          widget.conversationId, 'attachment:${jsonEncode(attachment)}');
      if (mounted) _rollToBottom();
    } catch (e) {
      if (mounted) {
        _unsupported(friendlyErrorMessage(e,
            fallback: "Couldn't send that GIF. Please try again."));
      }
    }
  }

  /// Show a sticker picker and send the chosen sticker.
  Future<void> _showStickerPicker() async {
    if (!mounted) return;
    await showModalBottomSheet(
      context: context,
      backgroundColor: Theme.of(context).colorScheme.surface,
      builder: (_) => SafeArea(
        child: SizedBox(
          height: 350,
          child: _StickerPicker(onStickerSelected: (sticker) async {
            Navigator.pop(context);
            try {
              // Send sticker as a large emoji text message
              await Supa.sendMessage(widget.conversationId, sticker);
              if (mounted) _rollToBottom();
            } catch (e) {
              if (mounted) {
                _unsupported(friendlyErrorMessage(e,
                    fallback: "Couldn't send that sticker. Please try again."));
              }
            }
          }),
        ),
      ),
    );
  }

  Future<void> _sendAttachment(
      Uint8List bytes, String name, String mimeType) async {
    final senderId = Supa.currentUser?.id;
    if (senderId == null) return;
    if (chatAttachmentTooLarge(bytes.length)) {
      _unsupported('Files must be 20 MB or smaller.');
      return;
    }
    final kind = mimeType.startsWith('image/')
        ? 'image'
        : mimeType.startsWith('video/')
            ? 'video'
            : 'file';
    final localId = const Uuid().v4();
    final staged = await OfflineBlobStore.write(localId, bytes);
    if (!staged) {
      if (!ConnectionMonitor.isOnline.value) {
        _unsupported(
            "We couldn't save that file on this device. Please try again when you have storage available.");
        return;
      }
      await _uploadAndSendAttachmentDirect(bytes, name, mimeType);
      return;
    }
    final item = PendingMessage(
      localId: localId,
      conversationId: widget.conversationId,
      senderId: senderId,
      content: 'offline_attachment:${jsonEncode({
            'name': name,
            'mime_type': mimeType,
            'kind': kind,
            'size': bytes.length,
          })}',
      createdAt: DateTime.now(),
      status: 'queued',
    );
    await _addPending(item);
    if (!mounted || Supa.currentUser?.id != senderId) return;
    setState(() {});
    _rollToBottom();
    if (!ConnectionMonitor.isOnline.value) {
      _unsupported(
          'No connection. The file is saved and will send when you are back online.');
      return;
    }
    await _flushOutbox();
    if (!mounted || Supa.currentUser?.id != senderId) return;
    final failed = _pendingMessages[localId]?.status == 'failed';
    if (failed) {
      _unsupported(
          "That file didn't go through. It's in the outbox so you can retry.");
    }
  }

  Future<void> _uploadAndSendAttachmentDirect(
      Uint8List bytes, String name, String mimeType) async {
    Map<String, dynamic>? uploadedAttachment;
    try {
      uploadedAttachment = await Supa.uploadAttachment(
          widget.conversationId, bytes, name, mimeType);
      final content = 'attachment:${jsonEncode(uploadedAttachment)}';
      await Supa.sendMessage(widget.conversationId, content);
      if (mounted) _rollToBottom();
    } catch (e) {
      // Upload succeeded but send failed: clean up the orphaned attachment object
      if (uploadedAttachment != null) {
        await Supa.deleteAttachment(uploadedAttachment['path'] as String);
      }
      if (mounted) {
        _unsupported(friendlyErrorMessage(e,
            fallback: "Couldn't send that file. Please try again."));
      }
    }
  }

  Future<void> _pickPhoto({bool camera = false}) async {
    try {
      final picker = ImagePicker();
      final file = camera
          ? await picker.pickImage(
              source: ImageSource.camera, imageQuality: 85, maxWidth: 1920)
          : await picker.pickMedia(imageQuality: 85, maxWidth: 1920);
      if (file == null) return;
      await _sendAttachment(
          await file.readAsBytes(), file.name, chatMimeType(file.name));
    } catch (_) {
      _unsupported("We couldn't open your photos. Please try again.");
    }
  }

  Future<void> _pickDocument() async {
    try {
      final files = await FilePicker.pickFiles(type: FileType.any);
      if (files.isEmpty) return;
      final file = files.first;
      final bytes = await file.readAsBytes();
      if (chatAttachmentTooLarge(bytes.length)) {
        _unsupported('Files must be 20 MB or smaller.');
        return;
      }
      await _sendAttachment(bytes, file.name, chatMimeType(file.name));
    } catch (_) {
      _unsupported("We couldn't open that file. Please try again.");
    }
  }

  /// Show the poll creation bottom sheet.
  Future<void> _showPollComposer() async {
    if (!mounted) return;
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: Theme.of(context).colorScheme.surface,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (_) => _PollComposerSheet(
        conversationId: widget.conversationId,
        onCreated: () {
          if (mounted) _rollToBottom();
        },
      ),
    );
  }

  /// Show the forward-to conversation picker.
  Future<void> _showForwardSheet(Message message) async {
    if (!mounted) return;
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: Theme.of(context).colorScheme.surface,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (_) => _ForwardSheet(
        sourceMessage: message,
        onForwarded: () {
          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(content: Text('Message forwarded')),
            );
          }
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_lockReady && _conversationLocked && !_conversationUnlocked) {
      return LockGate(
        title: 'This chat is locked',
        reason: 'Unlock this conversation',
        onUnlocked: () => setState(() => _conversationUnlocked = true),
      );
    }
    return PopScope(
        canPop: false,
        onPopInvokedWithResult: (didPop, _) {
          if (didPop) return;
          NavigationController.backTo(context, '/conversations');
        },
        child: Focus(
          autofocus: true,
          onKeyEvent: _onRootKeyEvent,
          child: LayoutBuilder(builder: (context, constraints) {
            final scope = AppNavigationScope.maybeOf(context);
            final width = scope?.viewportWidth ?? (constraints.maxWidth.isFinite
                ? constraints.maxWidth : MediaQuery.sizeOf(context).width);
            if (width >= app_colors.desktopWideBreakpoint) {
              return Scaffold(
                body: DesktopWorkspaceShell(
                  navIndex: 0,
                  ambientEnabled: false,
                  ambientTexture: false,
                  showDetailHeader: false,
                  detailPaneKey: ValueKey(widget.conversationId),
                  listPane: ConversationListPane(
                    embedded: true,
                    selectedId: widget.conversationId,
                    onConversationSelected: (conv) => NavigationController.openChat(
                      context, conv.id, extra: conv.toPeerProfile(), replace: true,
                    ),
                  ),
                  detailPane: Scaffold(
                    appBar: _buildChatAppBar(showBackButton: false),
                    body: _buildChatBody(embedded: true),
                  ),
                ),
              );
            }
            return Scaffold(
              appBar: _buildChatAppBar(),
              body: _buildChatBody(embedded: false),
            );
          }),
        ));
  }

  KeyEventResult _onRootKeyEvent(FocusNode node, KeyEvent event) {
    if (event is KeyDownEvent &&
        event.logicalKey == LogicalKeyboardKey.escape) {
      NavigationController.backTo(context, '/conversations');
      return KeyEventResult.handled;
    }
    // '?' = Shift + Slash, or Ctrl/Cmd + ? to show the shortcuts cheatsheet.
    if (event is KeyDownEvent && event.logicalKey == LogicalKeyboardKey.slash) {
      final pressed = HardwareKeyboard.instance.logicalKeysPressed;
      final ctrl = pressed.contains(LogicalKeyboardKey.controlLeft) ||
          pressed.contains(LogicalKeyboardKey.controlRight);
      final meta = pressed.contains(LogicalKeyboardKey.metaLeft) ||
          pressed.contains(LogicalKeyboardKey.metaRight);
      final shift = pressed.contains(LogicalKeyboardKey.shiftLeft) ||
          pressed.contains(LogicalKeyboardKey.shiftRight);
      if (ctrl || meta || shift) {
        _showShortcutsCheatsheet();
        return KeyEventResult.handled;
      }
    }
    return KeyEventResult.ignored;
  }

  void _showShortcutsCheatsheet() {
    showDialog<void>(
      context: context,
      barrierDismissible: true,
      builder: (context) {
        final entries = <(String, String)>[
          ('Esc', 'Back to conversations'),
          ('/', 'Focus search'),
          ('↑ / ↓', 'Navigate conversations'),
          ('Enter', 'Open conversation'),
          ('Ctrl+Enter', 'Send message'),
          ('Ctrl+Shift+P', 'Pin message'),
          ('Ctrl+R', 'Reply to selected'),
          ('Ctrl+?', 'Show this help'),
        ];
        return AlertDialog(
          title: const Text('Keyboard shortcuts'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final (key, action) in entries)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 6),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(action,
                          style: TextStyle(
                              color: Theme.of(context)
                                  .colorScheme
                                  .onSurfaceVariant)),
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 8, vertical: 3),
                        decoration: BoxDecoration(
                          color: Theme.of(context)
                              .colorScheme
                              .surfaceContainerHighest,
                          borderRadius: BorderRadius.circular(6),
                          border: Border.all(
                              color: Theme.of(context).colorScheme.outline),
                        ),
                        child: Text(key,
                            style:
                                const TextStyle(fontWeight: FontWeight.w600)),
                      ),
                    ],
                  ),
                ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Got it'),
            ),
          ],
        );
      },
    );
  }

  Widget _buildDesktopChatMenu() {
    final mutedUntil = _muteEnds[widget.conversationId];
    final hasOutboxItems = _pendingMessages.values.any(
      (item) => item.status == 'failed' || item.status == 'queued',
    );
    return ButtonAnchorMenu<String>(
      tooltip: 'More options',
      items: [
        AnchoredMenuItem<String>(
          value: 'search',
          label: 'Search in conversation',
          icon: PhosphorIconsRegular.magnifyingGlass,
        ),
        if (hasOutboxItems)
          AnchoredMenuItem<String>(
            value: 'outbox',
            label: 'Message outbox',
            icon: PhosphorIconsRegular.trayArrowUp,
          ),
        AnchoredMenuItem<String>(
          value: 'mute',
          label: mutedUntil == null
              ? 'Mute notifications'
              : 'Notifications muted${_muteLabel(mutedUntil)}',
          icon: PhosphorIconsRegular.bellSlash,
        ),
        AnchoredMenuItem<String>(
          value: 'notifications',
          label: 'Notification controls',
          icon: PhosphorIconsRegular.slidersHorizontal,
        ),
        AnchoredMenuItem<String>(
          value: 'scheduled',
          label: 'Scheduled messages',
          icon: PhosphorIconsRegular.paperPlaneTilt,
        ),
        AnchoredMenuItem<String>(
          value: 'expiry',
          label:
              'Disappearing messages${_messageExpiry == null ? '' : ' · ${_expiryLabel(_messageExpiry!)}'}',
          icon: PhosphorIconsRegular.timer,
        ),
        AnchoredMenuItem<String>(
          value: 'profile',
          label: _group != null ? 'Group info' : 'View profile',
          icon: _group != null ? PhosphorIconsRegular.info : PhosphorIconsRegular.user,
        ),
        if (_group == null)
          AnchoredMenuItem<String>(
            value: 'timeline',
            label: 'Friendship timeline',
            icon: PhosphorIconsRegular.sparkle,
          ),
        AnchoredMenuItem<String>(
          value: _conversationLocked ? 'unlock' : 'lock',
          label: _conversationLocked ? 'Unlock conversation' : 'Lock conversation',
          icon: _conversationLocked
              ? PhosphorIconsRegular.lockOpen
              : PhosphorIconsRegular.lock,
        ),
        if (_group == null) ...[
          AnchoredMenuItem<String>(
            value: 'report',
            label: 'Report user',
            icon: PhosphorIconsRegular.flag,
          ),
          AnchoredMenuItem<String>(
            value: 'block',
            label: 'Block user',
            icon: PhosphorIconsRegular.prohibit,
            destructive: true,
          ),
        ],
      ],
      onSelected: (action) {
        switch (action) {
          case 'search':
            _showSearchSheet(context);
            break;
          case 'outbox':
            _showOutbox();
            break;
          case 'mute':
            _showMuteOptions(context);
            break;
          case 'notifications':
            _showNotificationControls(context);
            break;
          case 'scheduled':
            _showScheduledMessages();
            break;
          case 'expiry':
            _chooseMessageExpiry();
            break;
          case 'profile':
            final group = _group;
            final peer = _peer;
            if (group != null) {
              context.push('/groups/${group.id}');
            } else if (peer != null) {
              context.push('/profile/${peer.id}');
            } else {
              _unsupported('That profile is still loading. Try again in a moment.');
            }
            break;
          case 'timeline':
            final peer = _peer;
            if (peer == null) {
              _unsupported('That profile is still loading. Try again in a moment.');
            } else {
              context.push('/friendship-timeline/${peer.id}', extra: peer);
            }
            break;
          case 'lock':
            _lockConversation();
            break;
          case 'unlock':
            _unlockConversation();
            break;
          case 'report':
            _reportUser();
            break;
          case 'block':
            _blockUser();
            break;
        }
      },
    );
  }

  PreferredSizeWidget _buildChatAppBar({bool showBackButton = true}) {
    return AppBar(
      titleSpacing: 0,
      backgroundColor: Colors.transparent,
      flexibleSpace: const BroGlassSurface(
        borderRadius: 0,
        borderWidth: 0,
        blurSigma: 18,
        opacity: 0.72,
        enableShadow: false,
      ),
      automaticallyImplyLeading: showBackButton,
      leading: showBackButton
          ? IconButton(
              icon: const Icon(PhosphorIconsRegular.arrowLeft, size: 20),
              tooltip: 'Back to chats',
              onPressed: () => NavigationController.backTo(context, '/conversations'),
            )
          : null,
      title: InkWell(
        onTap: () {
          final group = _group;
          if (group != null) {
            context.push('/groups/${group.id}');
            return;
          }
          final peer = _peer;
          if (peer != null) context.push('/profile/${peer.id}');
        },
        borderRadius: BorderRadius.circular(8),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 2),
          child: Row(
            children: [
              if (_group != null)
                Avatar(
                  name: _group!.name.isEmpty
                      ? 'G'
                      : _group!.name[0].toUpperCase(),
                  url: Groups.avatarUrl(_group!.avatarPath),
                  size: 38,
                )
              else
                // Per-peer online state: a refresh of an unrelated peer no
                // longer rebuilds the chat header.
                ValueListenableBuilder<bool>(
                  key: const ValueKey('presence-avatar'),
                  valueListenable: Presence.watchOnline(_peer?.id),
                  builder: (_, online, ___) => Avatar(
                    name: _peer?.peerInitial ?? '?',
                    url: _peer?.avatarUrl,
                    digitalConfig: _peer?.avatarConfig,
                    size: 38,
                    showOnlineDot: _peerTyping == null && online,
                  ),
                ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      _group?.name ?? _peer?.label ?? 'Chat',
                      style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w600,
                          color: Theme.of(context).colorScheme.onSurface),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    if (_group != null)
                      Text(
                        '${_group!.memberCount} ${_group!.memberCount == 1 ? 'member' : 'members'} · Private group',
                        style: TextStyle(
                          fontSize: 12,
                          color: Theme.of(context).colorScheme.onSurfaceVariant,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      )
                    else
                      _PeerStatusLine(
                        typing: _peerTyping != null,
                        peerId: _peer?.id,
                        fallback: _peer != null
                            ? '@${_peer!.username}'
                            : 'Direct message',
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
      actions: [
        _ActionBtn(PhosphorIconsRegular.magnifyingGlass,
            tooltip: 'Search in conversation',
            onTap: () => _showSearchSheet(context)),
        if (_callsSupported) ...[
          _ActionBtn(PhosphorIconsRegular.videoCamera,
              tooltip: 'Video call', onTap: () => _startCall(video: true)),
          _ActionBtn(PhosphorIconsRegular.phoneCall,
              tooltip: 'Voice call', onTap: () => _startCall(video: false)),
        ],
        const NotificationAction(),
        if (MediaQuery.sizeOf(context).width >=
            app_colors.desktopWideBreakpoint)
          _buildDesktopChatMenu()
        else
          _ActionBtn(PhosphorIconsRegular.dotsThreeVertical,
              tooltip: 'More options', onTap: () => _showChatMenu(context)),
        const SizedBox(width: 6),
      ],
    );
  }

  /// Full-text search within this conversation.
  Future<void> _showSearchSheet(BuildContext context) async {
    if (!mounted) return;
    final results = await showModalBottomSheet<List<Map<String, dynamic>>>(
      context: context,
      backgroundColor: Theme.of(context).colorScheme.surface,
      isScrollControlled: true,
      isDismissible: true,
      enableDrag: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (_) => _SearchSheet(conversationId: widget.conversationId),
    );
    if (results == null || results.isEmpty || !mounted) return;
    final messageId = results.first['id'] as String?;
    if (messageId == null) return;
    final messages = _loadedMessages;
    final index = messages.indexWhere((m) => m.id == messageId);
    if (index >= 0) {
      _scrollToMessage(index, messages.length, highlightId: messageId);
    }
  }

  List<Message> get _loadedMessages {
    // The current in-memory messages list used by the thread builders.
    return _cachedMessages;
  }

  Widget _buildChatBody({required bool embedded}) {
    final body = Column(
      children: [
        Expanded(
          child: LayoutBuilder(
            builder: (context, constraints) =>
                constraints.maxWidth > _adaptiveBreakpoint
                    ? _buildLargeScreenChat(
                        context,
                        compactRail: constraints.maxWidth <
                            app_colors.desktopBreakpoint,
                        embedded: embedded,
                      )
                    : _buildSmallScreenChat(context),
          ),
        ),
      ],
    );
    return DefaultTextStyle(
      style: BroType.bodySmall(Theme.of(context)),
      // The desktop shell already supplies its ambient layer. Avoid painting
      // the same light twice when the chat is embedded in that workspace.
      child: embedded ? body : BroWindowLight(child: body),
    );
  }

  Widget _buildComposer() {
    if (_conversationShapeError != null) {
      return _MessageRequestNotice(
        message: _conversationShapeError!,
        onRetry: _loadPeer,
      );
    }
    if (!_conversationShapeLoaded) {
      return const _MessageRequestNotice(
          message: 'Checking conversation…');
    }
    if (_group == null) {
      if (_requestStateError != null) {
        return _MessageRequestNotice(
          message: _requestStateError!,
          onRetry: _loadRequestState,
        );
      }
      if (!_requestStateLoaded) {
        return const _MessageRequestNotice(
            message: 'Checking message request…');
      }
      if (_isIncomingRequest) {
        return _MessageRequestNotice(
          message:
              '${_peer?.label ?? 'This person'} wants to start a conversation.',
          onAccept: _acceptRequest,
          onDecline: _declineRequest,
          busy: _requestActionBusy,
        );
      }
      if (_requestStatus == 'declined') {
        return _MessageRequestNotice(
          message: _requestDirection == 'outgoing' && _peer?.id != null
              ? 'This message request was declined. You can send a new request.'
              : 'This message request was declined.',
          onRetry: _requestDirection == 'outgoing' && _peer?.id != null
              ? _retryDeclinedRequest
              : null,
          busy: _requestActionBusy,
        );
      }
    }
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (_isOutgoingRequest)
          const _MessageRequestNotice(
              message: 'Request sent. You can send the first message.'),
        _Composer(
          focusNode: _focusNode,
          controller: _ctrl,
          onSend: _send,
          onTypingChanged: _onTypingChanged,
          onAttach: () => _showAttachSheet(context),
          onVoice: () => _openVoiceNote(),
          onEmoji: _showEmojiPicker,
        ),
      ],
    );
  }

  Widget _buildSmallScreenChat(BuildContext context) {
    return StreamBuilder<List<Message>>(
      stream: Supa.watchMessages(widget.conversationId),
      builder: (context, snapshot) {
        final messages = snapshot.data ?? [];
        _cachedMessages = messages;
        _resolveUnreadDivider(messages);
        final display = _displayMessages(messages);
        // Scroll to bottom on initial load
        if (!_hasInitialScrolled && display.isNotEmpty && _scroll.hasClients) {
          _hasInitialScrolled = true;
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (_scroll.hasClients) {
              _scroll.jumpTo(_scroll.position.maxScrollExtent);
            }
          });
        }
        final pinnedMessages = messages
            .where((m) => m.pinnedAt != null)
            .toList()
          ..sort((a, b) => (b.pinnedAt!).compareTo(a.pinnedAt!));
        final showBanner = pinnedMessages.isNotEmpty && !_pinnedBannerDismissed;

        return Column(
          children: [
            // Pinned message banner
            AnimatedSwitcher(
              duration: const Duration(milliseconds: 220),
              transitionBuilder: (child, anim) => SizeTransition(
                sizeFactor: anim,
                alignment: Alignment.topCenter,
                child: FadeTransition(opacity: anim, child: child),
              ),
              child: showBanner
                  ? _PinnedMessagesBanner(
                      key: const ValueKey('banner'),
                      pinnedMessages: pinnedMessages,
                      currentIndex: _pinnedBannerIndex.clamp(
                          0, pinnedMessages.length - 1),
                      onTap: () {
                        final idx = _pinnedBannerIndex.clamp(
                            0, pinnedMessages.length - 1);
                        final msg = pinnedMessages[idx];
                        final msgIdx = messages.indexOf(msg);
                        if (msgIdx >= 0) {
                          _scrollToMessage(msgIdx, messages.length);
                        }
                        setState(() {
                          _pinnedBannerIndex =
                              (_pinnedBannerIndex + 1) % pinnedMessages.length;
                        });
                      },
                      onLongPress: () => _showPinnedMessagesSheet(
                        context,
                        pinnedMessages,
                        (i, total) {
                          final msg = pinnedMessages[
                              i.clamp(0, pinnedMessages.length - 1)];
                          final msgIdx = messages.indexOf(msg);
                          if (msgIdx >= 0) {
                            _scrollToMessage(msgIdx, messages.length);
                          }
                        },
                        (msg) async {
                          await Supa.setMessagePinned(msg.id, false);
                        },
                      ),
                      onDismiss: () =>
                          setState(() => _pinnedBannerDismissed = true),
                    )
                  : const SizedBox.shrink(key: ValueKey('no-banner')),
            ),
            Expanded(
              child: Container(
                decoration: _chatCanvas(_chatBackground,
                    imageUrl: _chatBackgroundImageUrl),
                child: SkeletonHandoff(
                  loading: snapshot.connectionState == ConnectionState.waiting &&
                      display.isEmpty,
                  skeleton: const BubbleSkeleton(),
                  child: Builder(builder: (context) {
                  if (snapshot.hasError && display.isEmpty) {
                    return _ErrorState(
                        message: "Couldn't load this chat",
                        detail: kLoadFailedDetail,
                        onRetry: _onRetry);
                  }
                  if (display.isEmpty) {
                    return _EmptyState(
                      focusNode: _focusNode,
                      peerName: _group?.name ?? _peer?.label,
                      onSayHello: () {
                        _ctrl.text = 'Hey! 👋';
                        _send();
                      },
                    );
                  }
                  _markUnreadAsReadIfNeeded(messages);
                  // Precompute the reply-target index map and the unread-divider
                  // position once per rebuild. The list builder previously did a
                  // linear scan per item (O(n) per row => O(n^2) per rebuild) and
                  // each row re-scanned the list for its reply target.
                  final replyTargetById = <String, Message>{
                    for (final m in display) m.id: m,
                  };
                  final dividerIndex = _unreadDividerId == null
                      ? -1
                      : display.indexWhere((m) => m.id == _unreadDividerId);
                  return Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 600),
                      child: Stack(
                        children: [
                          RefreshIndicator(
                            onRefresh: _refreshChat,
                            child: ListView.builder(
                              controller: _scroll,
                              physics: elasticScrollPhysics(context),
                              padding: const EdgeInsets.symmetric(
                                  horizontal: BroSpacing.sm, vertical: BroSpacing.sm),
                              itemCount: display.length +
                                  (_unreadDividerId == null ? 0 : 1),
                              itemBuilder: (_, index) {
                                if (dividerIndex >= 0 &&
                                    index == dividerIndex) {
                                  return const UnreadDivider();
                                }
                                final i =
                                    dividerIndex >= 0 && index > dividerIndex
                                        ? index - 1
                                        : index;
                                return FadeSlideIn(
                                  index: i,
                                  child: _messageRowFor(
                                      display, i, replyTargetById),
                                );
                              },
                            ),
                          ),
                          Positioned(
                            bottom: 12,
                            right: 16,
                            child: AnimatedScale(
                              scale: _showJumpToBottom ? 1.0 : 0.0,
                              duration: const Duration(milliseconds: 220),
                              curve: Curves.easeOutBack,
                              child: AnimatedOpacity(
                                opacity: _showJumpToBottom ? 1.0 : 0.0,
                                duration: const Duration(milliseconds: 160),
                                child: PressScale(
                                  onTap: _jumpToBottom,
                                  child: Container(
                                    width: 40,
                                    height: 40,
                                    decoration: BoxDecoration(
                                      color: Theme.of(context)
                                          .colorScheme
                                          .surfaceContainerHighest,
                                      shape: BoxShape.circle,
                                      border: Border.all(
                                        color: Theme.of(context)
                                            .colorScheme
                                            .primary
                                            .withValues(alpha: 0.4),
                                        width: 1.2,
                                      ),
                                      boxShadow: [
                                        BoxShadow(
                                          color: Colors.black
                                              .withValues(alpha: 0.4),
                                          blurRadius: 10,
                                          offset: const Offset(0, 3),
                                        ),
                                      ],
                                    ),
                                    child: Center(
                                      child: Icon(
                                        PhosphorIconsRegular.caretDown,
                                        color: Theme.of(context)
                                            .colorScheme
                                            .primary,
                                        size: 26,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  );
                }),
              ),
            ),
            ),
            if (_peerTyping != null) const _TypingIndicator(),
            if (_replyTo != null)
              _ReplyPreviewBar(
                message: _replyTo!,
                onCancel: () => setState(() => _replyTo = null),
              ),
            _buildComposer(),
          ],
        );
      },
    );
  }

  Widget _buildLargeScreenChat(BuildContext context,
      {bool compactRail = false, bool embedded = false}) {
    final content = StreamBuilder<List<Message>>(
      stream: Supa.watchMessages(widget.conversationId),
      builder: (context, snapshot) {
        final messages = snapshot.data ?? [];
        _cachedMessages = messages;
        _resolveUnreadDivider(messages);
        final display = _displayMessages(messages);
        // Scroll to bottom on initial load
        if (!_hasInitialScrolled && display.isNotEmpty && _scroll.hasClients) {
          _hasInitialScrolled = true;
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (_scroll.hasClients) {
              _scroll.jumpTo(_scroll.position.maxScrollExtent);
            }
          });
        }
        final pinnedMessages = messages
            .where((m) => m.pinnedAt != null)
            .toList()
          ..sort((a, b) => (b.pinnedAt!).compareTo(a.pinnedAt!));
        final showBanner = pinnedMessages.isNotEmpty && !_pinnedBannerDismissed;

        return Column(
          children: [
            // Pinned message banner
            AnimatedSwitcher(
              duration: const Duration(milliseconds: 220),
              transitionBuilder: (child, anim) => SizeTransition(
                sizeFactor: anim,
                alignment: Alignment.topCenter,
                child: FadeTransition(opacity: anim, child: child),
              ),
              child: showBanner
                  ? _PinnedMessagesBanner(
                      key: const ValueKey('banner'),
                      pinnedMessages: pinnedMessages,
                      currentIndex: _pinnedBannerIndex.clamp(
                          0, pinnedMessages.length - 1),
                      onTap: () {
                        final idx = _pinnedBannerIndex.clamp(
                            0, pinnedMessages.length - 1);
                        final msg = pinnedMessages[idx];
                        final msgIdx = messages.indexOf(msg);
                        if (msgIdx >= 0) {
                          _scrollToMessage(msgIdx, messages.length);
                        }
                        setState(() {
                          _pinnedBannerIndex =
                              (_pinnedBannerIndex + 1) % pinnedMessages.length;
                        });
                      },
                      onLongPress: () => _showPinnedMessagesSheet(
                        context,
                        pinnedMessages,
                        (i, total) {
                          final msg = pinnedMessages[
                              i.clamp(0, pinnedMessages.length - 1)];
                          final msgIdx = messages.indexOf(msg);
                          if (msgIdx >= 0) {
                            _scrollToMessage(msgIdx, messages.length);
                          }
                        },
                        (msg) async {
                          await Supa.setMessagePinned(msg.id, false);
                        },
                      ),
                      onDismiss: () =>
                          setState(() => _pinnedBannerDismissed = true),
                    )
                  : const SizedBox.shrink(key: ValueKey('no-banner')),
            ),
            Expanded(
              child: Container(
                decoration: _chatCanvas(_chatBackground,
                    imageUrl: _chatBackgroundImageUrl),
                child: SkeletonHandoff(
                  loading: snapshot.connectionState == ConnectionState.waiting &&
                      display.isEmpty,
                  skeleton: const BubbleSkeleton(),
                  child: Builder(builder: (context) {
                  if (snapshot.hasError && display.isEmpty) {
                    return _ErrorState(
                        message: "Couldn't load this chat",
                        detail: kLoadFailedDetail,
                        onRetry: _onRetry);
                  }
                  if (display.isEmpty) {
                    return _EmptyState(
                      focusNode: _focusNode,
                      peerName: _group?.name ?? _peer?.label,
                      onSayHello: () {
                        _ctrl.text = 'Hey! 👋';
                        _send();
                      },
                    );
                  }
                  _markUnreadAsReadIfNeeded(messages);
                  // Precompute per-rebuild lookups (see the small-screen path):
                  // reply targets via map and the unread-divider index once,
                  // instead of a linear scan per list item.
                  final replyTargetById = <String, Message>{
                    for (final m in display) m.id: m,
                  };
                  final dividerIndex = _unreadDividerId == null
                      ? -1
                      : display.indexWhere((m) => m.id == _unreadDividerId);
                  return Center(
                    child: ConstrainedBox(
                      constraints: BoxConstraints(
                        maxWidth: compactRail ? 680 : 760,
                      ),
                      child: Stack(
                        children: [
                          RefreshIndicator(
                            onRefresh: _refreshChat,
                            child: ListView.builder(
                              controller: _scroll,
                              physics: elasticScrollPhysics(context),
                              padding: const EdgeInsets.symmetric(
                                  horizontal: BroSpacing.sm, vertical: BroSpacing.sm),
                              itemCount: display.length +
                                  (_unreadDividerId == null ? 0 : 1),
                              itemBuilder: (_, index) {
                                if (dividerIndex >= 0 &&
                                    index == dividerIndex) {
                                  return const UnreadDivider();
                                }
                                final i =
                                    dividerIndex >= 0 && index > dividerIndex
                                        ? index - 1
                                        : index;
                                return FadeSlideIn(
                                  index: i,
                                  child: _messageRowFor(
                                      display, i, replyTargetById),
                                );
                              },
                            ),
                          ),
                          Positioned(
                            bottom: 12,
                            right: 16,
                            child: AnimatedScale(
                              scale: _showJumpToBottom ? 1.0 : 0.0,
                              duration: const Duration(milliseconds: 220),
                              curve: Curves.easeOutBack,
                              child: AnimatedOpacity(
                                opacity: _showJumpToBottom ? 1.0 : 0.0,
                                duration: const Duration(milliseconds: 160),
                                child: PressScale(
                                  onTap: _jumpToBottom,
                                  child: Container(
                                    width: 40,
                                    height: 40,
                                    decoration: BoxDecoration(
                                      color: Theme.of(context)
                                          .colorScheme
                                          .surfaceContainerHighest,
                                      shape: BoxShape.circle,
                                      border: Border.all(
                                        color: Theme.of(context)
                                            .colorScheme
                                            .primary
                                            .withValues(alpha: 0.4),
                                        width: 1.2,
                                      ),
                                      boxShadow: [
                                        BoxShadow(
                                          color: Colors.black
                                              .withValues(alpha: 0.4),
                                          blurRadius: 10,
                                          offset: const Offset(0, 3),
                                        ),
                                      ],
                                    ),
                                    child: Center(
                                      child: Icon(
                                        PhosphorIconsRegular.caretDown,
                                        color: Theme.of(context)
                                            .colorScheme
                                            .primary,
                                        size: 26,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  );
                }),
              ),
            ),
            ),
            if (_peerTyping != null) const _TypingIndicator(),
            if (_replyTo != null)
              _ReplyPreviewBar(
                message: _replyTo!,
                onCancel: () => setState(() => _replyTo = null),
              ),
            _buildComposer(),
          ],
        );
      },
    );
    if (embedded || AppNavigationScope.maybeOf(context) != null) return content;
    return Row(
      children: [
        NavSidebar(compact: compactRail, collapsible: !compactRail),
        Expanded(child: content),
      ],
    );
  }
}

class _MessageRequestNotice extends StatelessWidget {
  const _MessageRequestNotice({
    required this.message,
    this.onRetry,
    this.onAccept,
    this.onDecline,
    this.busy = false,
  });

  final String message;
  final Future<void> Function()? onRetry;
  final Future<void> Function()? onAccept;
  final Future<void> Function()? onDecline;
  final bool busy;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final hasActions = onRetry != null || onAccept != null || onDecline != null;
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.fromLTRB(12, 8, 12, 0),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: scheme.outlineVariant),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(
                onRetry != null ? PhosphorIconsRegular.warningCircle : PhosphorIconsRegular.envelope,
                color: onRetry != null ? scheme.error : scheme.primary,
                size: 20,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  message,
                  style: TextStyle(
                    color: onRetry != null ? scheme.error : scheme.onSurface,
                    fontSize: 13,
                    height: 1.35,
                  ),
                ),
              ),
              if (busy) ...[
                const SizedBox(width: 8),
                const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
              ],
            ],
          ),
          if (hasActions) ...[
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                if (onDecline != null)
                  TextButton(
                    onPressed: busy ? null : () => onDecline!(),
                    child: const Text('Decline'),
                  ),
                if (onAccept != null)
                  FilledButton.tonal(
                    onPressed: busy ? null : () => onAccept!(),
                    child: const Text('Accept'),
                  ),
                if (onRetry != null)
                  TextButton(
                    onPressed: () => onRetry!(),
                    child: const Text('Retry'),
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

class _EmptyState extends StatelessWidget {
  const _EmptyState({this.peerName, this.onSayHello, this.focusNode});
  final FocusNode? focusNode;
  final String? peerName;
  final VoidCallback? onSayHello;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 72,
              height: 72,
              decoration: BoxDecoration(
                color: Theme.of(context).colorScheme.surface,
                shape: BoxShape.circle,
                border:
                    Border.all(color: Theme.of(context).colorScheme.outline),
              ),
              child: Center(
                child: Icon(PhosphorIconsRegular.handWaving,
                    color: Theme.of(context).colorScheme.primary, size: 36),
              ),
            ),
            const SizedBox(height: 16),
            Text(
              peerName != null ? 'Say hello to $peerName!' : 'No messages yet',
              style: TextStyle(
                color: Theme.of(context).colorScheme.onSurface,
                fontSize: 17,
                fontWeight: FontWeight.w600,
              ),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 6),
            Text(
              'Break the ice with a message or a quick wave.',
              style: TextStyle(
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                  fontSize: 13),
              textAlign: TextAlign.center,
            ),
            if (onSayHello != null) ...[
              const SizedBox(height: 18),
              FilledButton.tonalIcon(
                onPressed: () {
                  onSayHello?.call();
                  focusNode?.requestFocus();
                },
                style: FilledButton.styleFrom(
                  backgroundColor:
                      Theme.of(context).colorScheme.surfaceContainerHighest,
                  foregroundColor: Theme.of(context).colorScheme.onSurface,
                ),
                icon: const Text('👋', style: TextStyle(fontSize: 16)),
                label: const Text('Wave hello',
                    style: TextStyle(fontWeight: FontWeight.w600)),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _ErrorState extends StatelessWidget {
  const _ErrorState(
      {required this.message, this.detail, required this.onRetry});
  final String message;
  final String? detail;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(PhosphorIconsRegular.cloudSlash,
                color: Theme.of(context).colorScheme.onSurfaceVariant,
                size: 48),
            const SizedBox(height: 12),
            Text(message,
                textAlign: TextAlign.center,
                style: TextStyle(
                    color: Theme.of(context).colorScheme.onSurface,
                    fontSize: 16,
                    fontWeight: FontWeight.w600)),
            if (detail != null) ...[
              const SizedBox(height: 6),
              Text(detail!,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                      fontSize: 13,
                      height: 1.4)),
            ],
            const SizedBox(height: 20),
            OutlinedButton.icon(
              onPressed: onRetry,
              icon: const Icon(PhosphorIconsRegular.arrowClockwise),
              label: const Text('Try again'),
            ),
          ],
        ),
      ),
    );
  }
}

class _PeerStatusLine extends StatelessWidget {
  const _PeerStatusLine({
    required this.typing,
    required this.peerId,
    required this.fallback,
  });
  final bool typing;
  final String? peerId;
  final String fallback;

  @override
  Widget build(BuildContext context) {
    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 180),
      child: typing
          ? Row(
              key: ValueKey('typing'),
              mainAxisSize: MainAxisSize.min,
              children: [
                Text('typing',
                    style: TextStyle(
                        fontSize: 12,
                        color: Theme.of(context).colorScheme.primary)),
                SizedBox(width: 4),
                _TypingDots(
                    color: Theme.of(context).colorScheme.primary, size: 4),
              ],
            )
          : ValueListenableBuilder<int>(
              key: const ValueKey('presence'),
              // Per-peer version: only this conversation's peer changes rebuild
              // the status line (online toggle / last-seen / game tag).
              valueListenable: Presence.watchPeerVersion(peerId),
              builder: (_, __, ___) {
                final game = Presence.game(peerId)?.playingLabel;
                if (game != null) {
                  return GamePresenceTag(
                      label: game,
                      color: Theme.of(context).colorScheme.primary);
                }
                final presence = Presence.label(peerId) ?? fallback;
                final online = Presence.isOnline(peerId);
                return Text(
                  presence,
                  style: TextStyle(
                    fontSize: 12,
                    color: online
                        ? Theme.of(context).colorScheme.tertiary
                        : Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                );
              },
            ),
    );
  }
}

class _TypingDots extends StatefulWidget {
  const _TypingDots({this.color, this.size = 6});
  final Color? color;
  final double size;

  @override
  State<_TypingDots> createState() => _TypingDotsState();
}

class _TypingDotsState extends State<_TypingDots>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl;
  bool? _reduceMotion;
  Color get dotColor =>
      widget.color ?? Theme.of(context).colorScheme.onSurfaceVariant;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(
        vsync: this, duration: const Duration(milliseconds: 900));
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final reduceMotion = reduceMotionOf(context);
    if (_reduceMotion == reduceMotion) return;
    _reduceMotion = reduceMotion;
    if (reduceMotion) {
      _ctrl.stop();
    } else {
      _ctrl.repeat();
    }
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (reduceMotionOf(context)) {
      return Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (var i = 0; i < 3; i++) ...[
            if (i > 0) SizedBox(width: widget.size * 0.45),
            _dot(i, animate: false),
          ],
        ],
      );
    }
    return AnimatedBuilder(
      animation: _ctrl,
      builder: (_, __) {
        return Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (var i = 0; i < 3; i++) ...[
              if (i > 0) SizedBox(width: widget.size * 0.45),
              _dot(i, animate: true),
            ],
          ],
        );
      },
    );
  }

  Widget _dot(int index, {required bool animate}) {
    final t = (_ctrl.value + index / 3) % 1;
    final bounce = animate ? (t < 0.5 ? t : 1 - t) * 2 : 0.0;
    final lift = animate ? (bounce * 3) - 0.4 : 0.0;
    final opacity = animate ? 0.35 + bounce * 0.65 : 0.65;
    return Transform.translate(
      offset: Offset(0, -lift),
      child: Container(
        width: widget.size,
        height: widget.size,
        decoration: BoxDecoration(
          color: dotColor.withValues(alpha: opacity),
          shape: BoxShape.circle,
        ),
      ),
    );
  }
}

/// Animated message status indicator with spring pop-in for optimistic→confirmed transition.
class _MessageStatusIndicator extends StatefulWidget {
  const _MessageStatusIndicator({
    required this.pendingStatus,
    required this.readByPeer,
  });
  final String? pendingStatus;
  final bool readByPeer;

  @override
  State<_MessageStatusIndicator> createState() =>
      _MessageStatusIndicatorState();
}

class _MessageStatusIndicatorState extends State<_MessageStatusIndicator>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl;
  late final Animation<double> _scaleAnim;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 400),
    );
    _scaleAnim = Tween<double>(begin: 0.0, end: 1.0).animate(
      CurvedAnimation(
        parent: _ctrl,
        curve: Curves.elasticOut,
      ),
    );
    _ctrl.forward();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Read reduce-motion after mount (MediaQuery is inherited; not in initState).
    if (reduceMotionOf(context)) {
      _ctrl.value = 1.0;
    }
  }

  @override
  void didUpdateWidget(_MessageStatusIndicator oldWidget) {
    super.didUpdateWidget(oldWidget);
    final wasSending = oldWidget.pendingStatus == 'sending';
    final isNowConfirmed = widget.pendingStatus != 'sending' &&
        widget.pendingStatus != 'queued' &&
        widget.pendingStatus != 'failed';
    if (wasSending && isNowConfirmed) {
      // Spring pop-in on confirmation
      if (reduceMotionOf(context)) {
        _ctrl.value = 1.0;
      } else {
        _ctrl.forward(from: 0.0);
      }
    }
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isSending = widget.pendingStatus == 'sending';
    final isQueued = widget.pendingStatus == 'queued';
    final isFailed = widget.pendingStatus == 'failed';
    Widget icon;
    if (isSending) {
      icon = SizedBox(
        width: 10,
        height: 10,
        child: CircularProgressIndicator(
          strokeWidth: 1.5,
          color: Theme.of(context).colorScheme.onPrimary.withValues(alpha: 0.6),
        ),
      );
    } else if (isQueued) {
      icon = Icon(PhosphorIconsRegular.clock,
          size: 13,
          color:
              Theme.of(context).colorScheme.onPrimary.withValues(alpha: 0.7));
    } else if (isFailed) {
      icon = Icon(PhosphorIconsRegular.xCircle,
          size: 13, color: Colors.red.shade900);
    } else {
      icon = Icon(
        widget.readByPeer
            ? PhosphorIconsRegular.checks
            : PhosphorIconsRegular.check,
        size: 13,
        color: widget.readByPeer
            ? Theme.of(context).colorScheme.onPrimary
            : Theme.of(context).colorScheme.onPrimary.withValues(alpha: 0.7),
      );
    }

    return ScaleTransition(
      scale: _scaleAnim,
      child: SizedBox(
        width: 13,
        height: 13,
        child: Center(child: icon),
      ),
    );
  }
}

class _TypingIndicator extends StatelessWidget {
  const _TypingIndicator();

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
      child: Align(
        alignment: Alignment.centerLeft,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          decoration: BoxDecoration(
            color: Theme.of(context).colorScheme.surfaceContainerHighest.withValues(alpha: 0.58),
            borderRadius: const BorderRadius.only(
              topLeft: Radius.circular(16),
              topRight: Radius.circular(16),
              bottomRight: Radius.circular(16),
              bottomLeft: Radius.circular(4),
            ),
            border: Border.all(color: Theme.of(context).colorScheme.outline),
          ),
          child: _TypingDots(
              color: Theme.of(context).colorScheme.onSurfaceVariant, size: 7),
        ),
      ),
    );
  }
}

class _MessageRow extends StatelessWidget {
  const _MessageRow(
      {required this.msg,
      this.prev,
      this.next,
      this.peerId,
      this.peerAvatarUrl,
      this.peerName = '?',
      this.peerDigitalConfig,
      this.isGroup = false,
      this.senderName,
      this.senderAvatarUrl,
      required this.me,
      required this.onLongPress,
      this.onReactionTap,
      this.replyTarget,
      this.pendingStatus,
      this.highlightId});
  final Message msg;
  final Message? prev;
  final Message? next;
  final String? peerId;
  final String? peerAvatarUrl;
  final String peerName;
  final AvatarConfig? peerDigitalConfig;
  final bool isGroup;
  final String? senderName;
  final String? senderAvatarUrl;
  final String me;
  final ValueChanged<Message> onLongPress;
  final void Function(String messageId, String emoji)? onReactionTap;
  final String? highlightId;
  /// Pre-resolved reply-to message (built once per list rebuild). Replaces a
  /// per-row linear scan over the full list.
  final Message? replyTarget;
  final String? pendingStatus;

  bool get _nowDateLine =>
      prev == null || !_sameDay(prev!.createdAt, msg.createdAt);
  bool get _groupPrev =>
      prev != null && prev!.senderId == msg.senderId && !_nowDateLine;
  bool get _groupNext =>
      next != null &&
      next!.senderId == msg.senderId &&
      _sameDay(msg.createdAt, next!.createdAt);
  bool get mine => msg.senderId == me;

  static bool _sameDay(DateTime a, DateTime b) =>
      a.year == b.year && a.month == b.month && a.day == b.day;

  @override
  Widget build(BuildContext context) {
    final showAvatar = isGroup
        ? !mine && !_groupNext
        : showMessageBubbleAvatar(
            mine: mine,
            groupedNext: _groupNext,
            peerId: peerId,
            senderId: msg.senderId,
          );
    final displayName = senderName ?? peerName;
    final displayAvatar = senderAvatarUrl ?? peerAvatarUrl;
    final bubble = _Bubble(
      msg: msg,
      groupedTop: _groupPrev,
      groupedBottom: _groupNext,
      mine: mine,
      onLongPress: () => onLongPress(msg),
      onReactionTap: onReactionTap,
      pendingStatus: pendingStatus,
      replyTarget: replyTarget,
      highlightId: highlightId,
    );
    final bubbleChild = showAvatar
        ? Row(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              MessageBubbleAvatar(
                name: displayName,
                url: displayAvatar,
                digitalConfig: isGroup ? null : peerDigitalConfig,
              ),
              Flexible(child: bubble),
            ],
          )
        : bubble;

    // Swipe to reply: right-to-left for own messages, left-to-right for others
    void onSwipeToReply() {
      // Find the ChatScreen state and set reply target
      final chatState = context.findAncestorStateOfType<_ChatScreenState>();
      chatState?._setReplyTo(msg);
    }

    final swipeChild = Dismissible(
      key: ValueKey('swipe_reply_${msg.id}'),
      direction:
          mine ? DismissDirection.startToEnd : DismissDirection.endToStart,
      confirmDismiss: (_) async {
        onSwipeToReply();
        return false; // Don't actually dismiss, just trigger reply
      },
      background: Container(
        alignment: mine ? Alignment.centerLeft : Alignment.centerRight,
        padding: const EdgeInsets.symmetric(horizontal: 20),
        decoration: BoxDecoration(
          color: Theme.of(context).colorScheme.primary.withValues(alpha: 0.15),
          borderRadius: BorderRadius.circular(18),
        ),
        child: Icon(
          PhosphorIconsRegular.arrowCounterClockwise,
          color: Theme.of(context).colorScheme.primary,
          size: 24,
        ),
      ),
      child: bubbleChild,
    );

    final showSenderName = isGroup && !mine && !_groupPrev;
    final content = showSenderName
        ? Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.only(left: 36, bottom: 3),
                child: Text(
                  displayName,
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    color: Theme.of(context).colorScheme.primary,
                  ),
                ),
              ),
              swipeChild,
            ],
          )
        : swipeChild;

    return Column(
      crossAxisAlignment:
          mine ? CrossAxisAlignment.end : CrossAxisAlignment.start,
      children: [
        if (_nowDateLine) _DateLine(ts: msg.createdAt),
        TweenAnimationBuilder<double>(
          tween: Tween<double>(begin: 0, end: 1),
          duration: const Duration(milliseconds: 320),
          curve: Curves.easeOutCubic,
          builder: (context, progress, child) => Opacity(
            opacity: progress,
            child: Transform.translate(
              offset: Offset(
                (mine ? 1 : -1) * 10 * (1 - progress),
                7 * (1 - progress),
              ),
              child: child,
            ),
          ),
          child: content,
        ),
      ],
    );
  }
}

class _DateLine extends StatelessWidget {
  const _DateLine({required this.ts});
  final DateTime ts;
  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    String label;
    if (_MessageRow._sameDay(now, ts)) {
      label = 'Today';
    } else if (_MessageRow._sameDay(
        now.subtract(const Duration(days: 1)), ts)) {
      label = 'Yesterday';
    } else {
      label = '${ts.day} ${_months[ts.month - 1]}';
    }
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 14),
      child: Center(
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
          decoration: BoxDecoration(
            color: Theme.of(context).colorScheme.surface.withValues(alpha: 0.58),
            borderRadius: BorderRadius.circular(20),
            border: Border.all(
                color: Theme.of(context).colorScheme.outline.withValues(alpha: 0.35)),
          ),
          child: Text(label,
              style: TextStyle(
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                  fontSize: 12)),
        ),
      ),
    );
  }
}

const _months = [
  'Jan',
  'Feb',
  'Mar',
  'Apr',
  'May',
  'Jun',
  'Jul',
  'Aug',
  'Sep',
  'Oct',
  'Nov',
  'Dec'
];

class _ReactionsRow extends StatelessWidget {
  const _ReactionsRow({
    required this.reactions,
    required this.mine,
    this.onTap,
  });
  final List<Map<String, dynamic>> reactions;
  final bool mine;
  final ValueChanged<String>? onTap;

  Map<String, int> get _counts {
    final counts = <String, int>{};
    for (final r in reactions) {
      final emoji = r['emoji'] as String;
      counts[emoji] = (counts[emoji] ?? 0) + 1;
    }
    return counts;
  }

  bool _hasUserReacted(String emoji) {
    final me = Supa.currentUser;
    if (me == null) return false;
    return reactions.any((r) => r['emoji'] == emoji && r['user_id'] == me.id);
  }

  @override
  Widget build(BuildContext context) {
    final counts = _counts;
    final uniqueEmojis = counts.keys.toList();
    final mutedColor = mine
        ? Theme.of(context).colorScheme.onPrimary.withValues(alpha: 0.5)
        : Theme.of(context).colorScheme.onSurfaceVariant;
    return Wrap(
      spacing: 4,
      runSpacing: 2,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: uniqueEmojis.map((emoji) {
        final count = counts[emoji]!;
        final hasReacted = _hasUserReacted(emoji);
        return GestureDetector(
          onTap: onTap != null ? () => onTap!(emoji) : null,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 150),
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
            decoration: BoxDecoration(
              color: hasReacted
                  ? Theme.of(context)
                      .colorScheme
                      .primary
                      .withValues(alpha: 0.15)
                  : Theme.of(context)
                      .colorScheme
                      .surfaceContainerLowest
                      .withValues(alpha: 0.5),
              borderRadius: BorderRadius.circular(12),
              border: hasReacted
                  ? Border.all(
                      color: Theme.of(context).colorScheme.primary, width: 1)
                  : Border.all(
                      color: Colors.white.withValues(alpha: 0.08), width: 0.5),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(emoji, style: const TextStyle(fontSize: 13)),
                const SizedBox(width: 4),
                AnimatedSwitcher(
                  duration: reduceMotionOf(context)
                      ? Duration.zero
                      : const Duration(milliseconds: 140),
                  transitionBuilder: (child, animation) => ScaleTransition(
                    scale: animation.drive(
                      Tween<double>(begin: 0.8, end: 1),
                    ),
                    child: FadeTransition(
                      opacity: animation,
                      child: child,
                    ),
                  ),
                  child: Text(
                    count.toString(),
                    key: ValueKey(count),
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                      color: hasReacted
                          ? Theme.of(context).colorScheme.primary
                          : mutedColor,
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      }).toList(),
    );
  }
}

class _VoiceMessage extends StatefulWidget {
  const _VoiceMessage({required this.content, required this.mine});
  final String content;
  final bool mine;

  @override
  State<_VoiceMessage> createState() => _VoiceMessageState();
}

class _VoiceMessageState extends State<_VoiceMessage> {
  static _VoiceMessageState? _currentlyPlaying;

  final AudioPlayer _player = AudioPlayer();
  String? _path;
  String? _url;
  String? _error;
  bool _ready = false;
  bool _playing = false;
  Duration _position = Duration.zero;
  Duration _duration = Duration.zero;
  double _playbackRate = 1.0;
  late final List<double> _waveformHeights;
  StreamSubscription? _posSub;
  StreamSubscription? _durSub;
  StreamSubscription? _completeSub;
  int _parseGeneration = 0;
  int _playbackRequest = 0;
  Future<void> _playbackInFlight = Future.value();

  @override
  void initState() {
    super.initState();
    unawaited(_parse());
    _waveformHeights = _generateWaveform();
  }

  @override
  void didUpdateWidget(covariant _VoiceMessage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.content == widget.content) return;
    _parseGeneration++;
    _playbackRequest++;
    _posSub?.cancel();
    _durSub?.cancel();
    _completeSub?.cancel();
    if (_playing) {
      unawaited(_player.pause().catchError((_) {}));
    }
    _playing = false;
    _position = Duration.zero;
    _duration = Duration.zero;
    if (_VoiceMessageState._currentlyPlaying == this) {
      _VoiceMessageState._currentlyPlaying = null;
    }
    _url = null;
    _ready = false;
    _error = null;
    unawaited(_parse());
  }

  /// The message carries a private bucket object path, not a playable URL.
  Future<void> _parse() async {
    final generation = ++_parseGeneration;
    final path = decodeVoiceNotePath(widget.content);
    if (!mounted) return;
    if (path == null) {
      setState(() {
        _url = null;
        _ready = false;
        _error = 'This voice note is unavailable.';
      });
      return;
    }
    try {
      final url = await Supa.attachmentUrl(path);
      if (!mounted || generation != _parseGeneration) return;
      setState(() {
        _path = path;
        _url = url;
        _ready = true;
        _error = null;
      });
    } catch (_) {
      if (!mounted || generation != _parseGeneration) return;
      setState(() {
        _url = null;
        _ready = false;
        _error = 'Could not load voice note.';
      });
    }
  }

  /// Deterministic pseudo-random waveform so every message gets a stable,
  /// unique-looking pattern without storing any data.
  List<double> _generateWaveform() {
    final seed = _path?.hashCode ?? widget.content.hashCode;
    final rng = Random(seed);
    return List.generate(40, (_) => 0.15 + rng.nextDouble() * 0.85);
  }

  void _attachStreams() {
    _posSub?.cancel();
    _durSub?.cancel();
    _completeSub?.cancel();

    _posSub = _player.onPositionChanged.listen((pos) {
      if (!mounted) return;
      setState(() => _position = pos);
    });

    _durSub = _player.onDurationChanged.listen((dur) {
      if (!mounted) return;
      setState(() => _duration = dur);
    });

    _completeSub = _player.onPlayerComplete.listen((_) {
      if (!mounted) return;
      setState(() {
        _playing = false;
        _position = Duration.zero;
      });
      _VoiceMessageState._currentlyPlaying = null;
    });
  }

  Future<void> _toggle() {
    final previous = _playbackInFlight;
    final request = ++_playbackRequest;
    final operation = _toggleAfter(previous, request);
    _playbackInFlight = operation;
    return operation;
  }

  Future<void> _toggleAfter(Future<void> previous, int request) async {
    try {
      await previous;
    } catch (_) {
      // A prior playback failure must not block a newer request.
    }
    if (!mounted || request != _playbackRequest) return;
    if (_url == null) {
      await _parse();
      if (!mounted || request != _playbackRequest || _url == null) return;
    }
    // Validate URL before playing: reject non-http/https schemes and URLs
    // with obvious format problems to avoid WebAudioError crashes on bad audio.
    final url = _url!;
    final uri = Uri.tryParse(url);
    if (uri == null || !(uri.scheme == 'https' || uri.scheme == 'http')) {
      if (mounted) {
        setState(() => _error = 'Unsupported audio URL. Please try again.');
      }
      return;
    }
    try {
      if (_playing) {
        await _player.pause();
        if (!mounted || request != _playbackRequest) return;
        setState(() => _playing = false);
        if (_VoiceMessageState._currentlyPlaying == this) {
          _VoiceMessageState._currentlyPlaying = null;
        }
      } else {
        // Only one voice note plays at a time: pause any other bubble first.
        if (_VoiceMessageState._currentlyPlaying != null &&
            _VoiceMessageState._currentlyPlaying != this) {
          final other = _VoiceMessageState._currentlyPlaying!;
          await other._player.pause();
          if (!mounted || request != _playbackRequest) return;
          if (other.mounted) {
            other.setState(() => other._playing = false);
          }
        }
        _VoiceMessageState._currentlyPlaying = this;

        _attachStreams();
        await _player.setPlaybackRate(_playbackRate);
        if (!mounted || request != _playbackRequest) return;
        await _player.play(UrlSource(url));
        if (!mounted || request != _playbackRequest) {
          try {
            await _player.pause();
          } catch (_) {
            // The message may already have been disposed.
          }
          return;
        }
        setState(() {
          _playing = true;
          _error = null;
        });
      }
    } on PlatformException catch (e) {
      // Catch WebAudio errors (e.g. MEDIA_ELEMENT_ERROR: Format error) and
      // show a friendly toast instead of letting it crash to Sentry.
      debugPrint('Audio playback failed: $e');
      if (mounted && request == _playbackRequest) {
        setState(() {
          _playing = false;
          _error = 'Audio format not supported on this device.';
        });
      }
      if (_VoiceMessageState._currentlyPlaying == this) {
        _VoiceMessageState._currentlyPlaying = null;
      }
    } catch (_) {
      if (mounted && request == _playbackRequest) {
        setState(() {
          _playing = false;
          _error = 'Could not play voice note.';
        });
      }
      if (_VoiceMessageState._currentlyPlaying == this) {
        _VoiceMessageState._currentlyPlaying = null;
      }
    }
  }

  Future<void> _seekTo(Duration position) async {
    if (_url == null) return;
    await _player.seek(position);
    if (mounted) setState(() => _position = position);
  }

  Future<void> _cyclePlaybackRate() async {
    const rates = [1.0, 1.5, 2.0];
    final idx = rates.indexOf(_playbackRate);
    final nextRate = rates[(idx + 1) % rates.length];
    try {
      await _player.setPlaybackRate(nextRate);
      if (mounted) setState(() => _playbackRate = nextRate);
    } catch (_) {
      // Playback rate unsupported on this platform; silently stay at 1x.
    }
  }

  String _formatDuration(Duration d) {
    final mm = d.inMinutes.remainder(60).toString().padLeft(2, '0');
    final ss = d.inSeconds.remainder(60).toString().padLeft(2, '0');
    return '$mm:$ss';
  }

  @override
  void dispose() {
    _parseGeneration++;
    _playbackRequest++;
    _posSub?.cancel();
    _durSub?.cancel();
    _completeSub?.cancel();
    _player.dispose();
    if (_VoiceMessageState._currentlyPlaying == this) {
      _VoiceMessageState._currentlyPlaying = null;
    }
    super.dispose();
  }

  String _filename() {
    final path = _path ?? decodeVoiceNotePath(widget.content) ?? '';
    final last = path.split('/').last;
    return last.isEmpty ? 'voice note' : last;
  }

  @override
  Widget build(BuildContext context) {
    final barColor = widget.mine
        ? Theme.of(context).colorScheme.onPrimary
        : Theme.of(context).colorScheme.onSurface;
    final mutedColor = widget.mine
        ? Theme.of(context).colorScheme.onPrimary.withValues(alpha: 0.5)
        : Theme.of(context).colorScheme.onSurfaceVariant;
    final progress = _duration.inMilliseconds > 0
        ? (_position.inMilliseconds / _duration.inMilliseconds).clamp(0.0, 1.0)
        : 0.0;

    return Container(
      constraints: const BoxConstraints(maxWidth: 420),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        gradient: widget.mine
            ? LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [
                  Theme.of(context).colorScheme.primary,
                  Theme.of(context).colorScheme.primary.withValues(alpha: 0.85),
                ],
              )
            : LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [_kBubbleLight, _kBubbleDark],
              ),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: widget.mine
              ? Colors.white.withValues(alpha: 0.2)
              : Colors.white.withValues(alpha: 0.07),
        ),
        boxShadow: [
          BoxShadow(
            color: widget.mine
                ? Theme.of(context).colorScheme.primary.withValues(alpha: 0.13)
                : Colors.black.withValues(alpha: 0.16),
            blurRadius: 12,
            offset: const Offset(0, 5),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Icon(PhosphorIconsRegular.fileAudio,
                  color: Theme.of(context).colorScheme.onPrimary, size: 18),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  _filename(),
                  style: TextStyle(
                      color: widget.mine
                          ? Theme.of(context).colorScheme.onPrimary
                          : Theme.of(context).colorScheme.onSurface,
                      fontSize: 12,
                      fontWeight: FontWeight.w600),
                ),
              ),
              IconButton(
                icon: Icon(
                  _playing ? PhosphorIconsFill.pause : PhosphorIconsRegular.play,
                  size: 20,
                  color: widget.mine
                      ? Theme.of(context).colorScheme.onPrimary
                      : Theme.of(context).colorScheme.onSurface,
                ),
                onPressed: _toggle,
                tooltip: _playing ? 'Pause' : 'Play',
              ),
            ],
          ),
          if (_error != null)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(
                _error!,
                style: const TextStyle(color: Colors.redAccent, fontSize: 11),
              ),
            )
          else if (_ready) ...[
            const SizedBox(height: 6),
            // Waveform: bars fill progressively as playback advances.
            SizedBox(
              height: 40,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: List.generate(_waveformHeights.length, (i) {
                  final h = _waveformHeights[i];
                  final barProgress = progress * _waveformHeights.length;
                  final isActive = i < barProgress.floor();
                  final isPartial =
                      i == barProgress.floor() && barProgress % 1 > 0;
                  return Expanded(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 1.5),
                      child: LayoutBuilder(
                        builder: (context, constraints) {
                          final maxH = constraints.maxHeight;
                          final fillH = maxH * h;
                          return Stack(
                            alignment: Alignment.bottomCenter,
                            children: [
                              // Background bar
                              Container(
                                width: double.infinity,
                                height: fillH,
                                decoration: BoxDecoration(
                                  color: barColor.withValues(alpha: 0.25),
                                  borderRadius: BorderRadius.circular(1.5),
                                ),
                              ),
                              // Active fill
                              if (isActive || isPartial)
                                AnimatedContainer(
                                  duration: const Duration(milliseconds: 80),
                                  curve: Curves.easeOut,
                                  width: double.infinity,
                                  height: isPartial
                                      ? fillH * (barProgress % 1)
                                      : fillH,
                                  decoration: BoxDecoration(
                                    color: barColor,
                                    borderRadius: BorderRadius.circular(1.5),
                                  ),
                                ),
                            ],
                          );
                        },
                      ),
                    ),
                  );
                }),
              ),
            ),
            const SizedBox(height: 6),
            // Seek bar + duration labels + playback speed.
            Row(
              children: [
                Expanded(
                  child: GestureDetector(
                    behavior: HitTestBehavior.translucent,
                    onTapDown: (details) {
                      final dx = details.localPosition.dx;
                      final w = context.size?.width ?? 1;
                      final pos = Duration(
                          milliseconds:
                              (dx / w * _duration.inMilliseconds).round());
                      _seekTo(pos);
                    },
                    onHorizontalDragUpdate: (details) {
                      final w = context.size?.width ?? 1;
                      final pos = Duration(
                          milliseconds: ((_position.inMilliseconds +
                                      details.delta.dx /
                                          w *
                                          _duration.inMilliseconds)
                                  .round())
                              .clamp(0, _duration.inMilliseconds));
                      _seekTo(pos);
                    },
                    child: Container(
                      height: 4,
                      decoration: BoxDecoration(
                        color: mutedColor.withValues(alpha: 0.3),
                        borderRadius: BorderRadius.circular(2),
                      ),
                      child: FractionallySizedBox(
                        alignment: Alignment.centerLeft,
                        widthFactor: progress,
                        child: Container(
                          decoration: BoxDecoration(
                            color: barColor,
                            borderRadius: BorderRadius.circular(2),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  _formatDuration(_position),
                  style: TextStyle(
                    color: mutedColor,
                    fontSize: 10,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
                const SizedBox(width: 4),
                Text(
                  '/',
                  style: TextStyle(color: mutedColor, fontSize: 10),
                ),
                const SizedBox(width: 4),
                Text(
                  _formatDuration(_duration),
                  style: TextStyle(
                    color: mutedColor,
                    fontSize: 10,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
                const SizedBox(width: 8),
                PressScale(
                  onTap: _cyclePlaybackRate,
                  child: Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                    decoration: BoxDecoration(
                      color: mutedColor.withValues(alpha: 0.15),
                      borderRadius: BorderRadius.circular(4),
                      border: Border.all(
                        color: mutedColor.withValues(alpha: 0.3),
                        width: 0.5,
                      ),
                    ),
                    child: Text(
                      '${_playbackRate.toStringAsFixed(_playbackRate == 1.0 ? 0 : 1)}x',
                      style: TextStyle(
                        color: mutedColor,
                        fontSize: 10,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

/// Poll message content widget.
class _PollContent extends StatefulWidget {
  const _PollContent({
    required this.messageId,
    required this.conversationId,
    required this.poll,
    required this.mine,
  });
  final String messageId;
  final String conversationId;
  final Poll? poll;
  final bool mine;

  @override
  State<_PollContent> createState() => _PollContentState();
}

class _PollContentState extends State<_PollContent> {
  late Poll _poll;
  bool _pollReady = false;
  bool _loading = true;
  String? _error;
  int _generation = 0;

  @override
  void initState() {
    super.initState();
    _poll = widget.poll ??
        _placeholderPoll(widget.messageId, widget.conversationId);
    _pollReady = widget.poll != null;
    _loading = widget.poll == null;
    unawaited(_refreshResults());
  }

  @override
  void didUpdateWidget(covariant _PollContent oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.messageId == widget.messageId &&
        oldWidget.conversationId == widget.conversationId &&
        oldWidget.poll?.id == widget.poll?.id &&
        (oldWidget.poll == null) == (widget.poll == null)) {
      if (widget.poll != null && !identical(oldWidget.poll, widget.poll)) {
        setState(() => _poll = widget.poll!);
      }
      return;
    }
    _generation++;
    _poll = widget.poll ??
        _placeholderPoll(widget.messageId, widget.conversationId);
    _pollReady = widget.poll != null;
    _loading = widget.poll == null;
    _error = null;
    unawaited(_refreshResults());
  }

  Poll _placeholderPoll(String messageId, String conversationId) => Poll(
        id: '',
        messageId: messageId,
        conversationId: conversationId,
        creatorId: '',
        question: '',
        allowsMultiple: false,
        createdAt: DateTime.now(),
      );

  bool _isCurrentPoll(Poll poll) =>
      poll.messageId == widget.messageId &&
      poll.conversationId == widget.conversationId;

  Future<void> _refreshResults() async {
    final generation = ++_generation;
    final snapshot = widget.poll;
    final messageId = widget.messageId;
    if (snapshot != null) {
      // A complete message snapshot is useful immediately; refresh its vote
      // counts without blocking or discarding it if the request fails.
      try {
        final updated = await Supa.getPollResults(snapshot.id);
        if (!_isCurrentPoll(updated)) {
          throw StateError('Poll identity changed.');
        }
        if (!mounted || generation != _generation) return;
        setState(() => _poll = updated);
      } catch (_) {}
      return;
    }
    try {
      final updated = await Supa.getPollResultsForMessage(messageId);
      if (!_isCurrentPoll(updated)) {
        throw StateError('Poll identity changed.');
      }
      if (!mounted || generation != _generation) return;
      setState(() {
        _poll = updated;
        _pollReady = true;
        _loading = false;
        _error = null;
      });
    } catch (_) {
      if (!mounted || generation != _generation) return;
      setState(() {
        _loading = false;
        _error = 'This poll is unavailable.';
      });
    }
  }

  void _handleVote(String optionId, {bool add = true}) async {
    final generation = _generation;
    final pollId = _poll.id;
    if (pollId.isEmpty || !_isCurrentPoll(_poll)) return;
    try {
      await Supa.votePoll(pollId: pollId, optionId: optionId, add: add);
      final updated = await Supa.getPollResults(pollId);
      if (!mounted ||
          generation != _generation ||
          _poll.id != pollId ||
          !_isCurrentPoll(updated)) {
        return;
      }
      setState(() => _poll = updated);
    } catch (e) {
      if (mounted && generation == _generation) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Vote failed: $e')),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!_pollReady) {
      return Container(
        constraints: const BoxConstraints(maxWidth: 420),
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: Theme.of(context).colorScheme.surface.withValues(alpha: 0.82),
          borderRadius: BorderRadius.circular(16),
        ),
        child: _loading
            ? Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  BroSpinner(size: 18),
                  const SizedBox(width: 10),
                  const Text('Loading poll…'),
                ],
              )
            : Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(_error ?? 'This poll is unavailable.'),
                  TextButton(
                    onPressed: () {
                      setState(() {
                        _loading = true;
                        _error = null;
                      });
                      unawaited(_refreshResults());
                    },
                    child: const Text('Retry'),
                  ),
                ],
              ),
      );
    }
    final barColor = widget.mine
        ? Theme.of(context).colorScheme.onPrimary
        : Theme.of(context).colorScheme.onSurface;
    final mutedColor = widget.mine
        ? Theme.of(context).colorScheme.onPrimary.withValues(alpha: 0.5)
        : Theme.of(context).colorScheme.onSurfaceVariant;
    final accentColor = widget.mine
        ? Theme.of(context).colorScheme.primary
        : Theme.of(context).colorScheme.primary;

    return Container(
      constraints: const BoxConstraints(maxWidth: 420),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        gradient: widget.mine
            ? LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [
                  Theme.of(context).colorScheme.primary,
                  Theme.of(context).colorScheme.primary.withValues(alpha: 0.85),
                ],
              )
            : LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [_kBubbleLight, _kBubbleDark],
              ),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: widget.mine
              ? Colors.white.withValues(alpha: 0.2)
              : Colors.white.withValues(alpha: 0.07),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          // Question
          Text(
            _poll.question,
            style: TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.w700,
              color: barColor,
            ),
          ),
          if (_poll.expiresAt != null) ...[
            const SizedBox(height: 8),
            Row(
              children: [
                Icon(
                  _poll.hasExpired ? PhosphorIconsRegular.clockCountdown : PhosphorIconsRegular.clock,
                  size: 14,
                  color: mutedColor,
                ),
                const SizedBox(width: 6),
                Text(
                  _poll.hasExpired
                      ? 'Poll ended'
                      : 'Ends ${_formatDateTime(_poll.expiresAt!)}',
                  style: TextStyle(
                    fontSize: 12,
                    color: mutedColor,
                  ),
                ),
              ],
            ),
          ],
          const SizedBox(height: 16),
          // Options
          ..._poll.options.map((option) {
            final voted = option.votedByMe;
            final percentage = _poll.totalVotes > 0
                ? option.voteCount / _poll.totalVotes
                : 0.0;
            return Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: InkWell(
                onTap: _poll.hasExpired
                    ? null
                    : () => _handleVote(option.id, add: !voted),
                borderRadius: BorderRadius.circular(10),
                child: Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                  decoration: BoxDecoration(
                    color: voted
                        ? accentColor.withValues(alpha: 0.2)
                        : Colors.white.withValues(alpha: 0.05),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(
                      color: voted
                          ? accentColor
                          : Colors.white.withValues(alpha: 0.1),
                    ),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              option.text,
                              style: TextStyle(
                                fontSize: 14,
                                fontWeight:
                                    voted ? FontWeight.w600 : FontWeight.w400,
                                color: voted ? accentColor : barColor,
                              ),
                            ),
                          ),
                          if (_poll.totalVotes > 0) ...[
                            const SizedBox(width: 8),
                            Text(
                              '${option.voteCount}',
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                                color: voted ? accentColor : mutedColor,
                              ),
                            ),
                          ],
                        ],
                      ),
                      if (_poll.totalVotes > 0) ...[
                        const SizedBox(height: 6),
                        Stack(
                          children: [
                            Container(
                              height: 6,
                              decoration: BoxDecoration(
                                color: Colors.white.withValues(alpha: 0.1),
                                borderRadius: BorderRadius.circular(3),
                              ),
                            ),
                            FractionallySizedBox(
                              widthFactor: percentage.clamp(0.0, 1.0),
                              child: AnimatedContainer(
                                duration: const Duration(milliseconds: 300),
                                curve: Curves.easeOut,
                                height: 6,
                                decoration: BoxDecoration(
                                  color: voted ? accentColor : barColor,
                                  borderRadius: BorderRadius.circular(3),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            );
          }),
          if (_poll.totalVotes > 0) ...[
            const SizedBox(height: 8),
            Text(
              'Total: $_poll.totalVotes vote${_poll.totalVotes == 1 ? '' : 's'}',
              style: TextStyle(
                fontSize: 11,
                color: mutedColor,
              ),
            ),
          ],
        ],
      ),
    );
  }

  String _formatDateTime(DateTime dt) {
    final now = DateTime.now();
    final diff = dt.difference(now);
    if (diff.inDays > 0) return '${diff.inDays}d';
    if (diff.inHours > 0) return '${diff.inHours}h';
    if (diff.inMinutes > 0) return '${diff.inMinutes}m';
    return 'now';
  }
}

/// Animated level meter for voice note recording.
/// Bars pulse to simulated microphone amplitude.
class _VoiceLevelMeter extends StatelessWidget {
  const _VoiceLevelMeter({
    required this.level,
    required this.controller,
    required this.reduceMotion,
  });
  final double level;
  final AnimationController controller;
  final bool reduceMotion;

  @override
  Widget build(BuildContext context) {
    if (reduceMotion) {
      return Center(
        child: Text('Recording',
            style: TextStyle(
                color: Theme.of(context).colorScheme.onPrimary, fontSize: 16)),
      );
    }
    return AnimatedBuilder(
      animation: controller,
      builder: (context, _) {
        final bars = 5;
        return Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Text('Recording',
                style: TextStyle(
                    color: Theme.of(context).colorScheme.onPrimary,
                    fontSize: 16)),
            const SizedBox(height: 12),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.end,
              children: List.generate(bars, (i) {
                final delay = i * 0.1;
                final barLevel = (level *
                        (0.7 +
                            0.3 * math.sin(controller.value * 20 + delay * 10)))
                    .clamp(0.0, 1.0);
                final height = 6.0 + 30.0 * barLevel;
                return Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 3),
                  child: Container(
                    width: 6,
                    height: height,
                    decoration: BoxDecoration(
                      color: Theme.of(context).colorScheme.onPrimary,
                      borderRadius: BorderRadius.circular(3),
                    ),
                  ),
                );
              }),
            ),
          ],
        );
      },
    );
  }
}

class _VoiceNoteDialog extends StatefulWidget {
  const _VoiceNoteDialog({required this.conversationId});
  final String conversationId;

  @override
  State<_VoiceNoteDialog> createState() => _VoiceNoteDialogState();
}

class _VoiceNoteDialogState extends State<_VoiceNoteDialog>
    with SingleTickerProviderStateMixin {
  bool _recording = false;
  bool _sending = false;
  String? _error;
  Timer? _timer;
  Timer? _levelTimer;
  int _elapsed = 0;
  late final AnimationController _levelCtrl;
  double _level = 0.0;

  void _stopTimer() {
    _timer?.cancel();
    _timer = null;
  }

  void _tickLevel() {
    if (!_recording) return;
    final target = 0.15 + (math.Random().nextDouble() * 0.85);
    _levelCtrl.animateTo(target, curve: Curves.easeOutCubic);
  }

  void _stopLevelTimer() {
    _levelTimer?.cancel();
    _levelTimer = null;
    _levelCtrl.reverse();
  }

  @override
  void initState() {
    super.initState();
    _levelCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 100),
    );
  }

  @override
  void dispose() {
    _levelCtrl.dispose();
    _stopTimer();
    _stopLevelTimer();
    if (_recording) unawaited(VoiceNoteService.cancel());
    super.dispose();
  }

  Future<void> _finishRecording() async {
    if (!_recording) return;
    _stopTimer();
    _stopLevelTimer();
    setState(() {
      _recording = false;
      _error = null;
      _sending = true;
    });
    final outcome = await VoiceNoteService.stopAndUpload(widget.conversationId);
    if (!mounted) return;
    setState(() => _sending = false);
    if (outcome.isSuccess) {
      Navigator.of(context).pop(outcome);
      return;
    }
    setState(() {
      _error = outcome.message ?? 'Could not send that voice note.';
    });
  }

  Future<void> _toggleRecord() async {
    if (_recording) {
      await _finishRecording();
      return;
    }
    VoiceNoteFailure? failure;
    try {
      failure = await VoiceNoteService.start();
    } catch (_) {
      failure = VoiceNoteFailure.recorderUnavailable;
    }
    if (!mounted) return;
    if (failure != null) {
      setState(() => _error = voiceNoteFailureMessage(failure!));
      return;
    }
    setState(() {
      _recording = true;
      _error = null;
      _elapsed = 0;
      _level = 0.5;
    });
    _levelCtrl.forward();
    _levelTimer = Timer.periodic(const Duration(milliseconds: 80), (_) {
      if (!mounted) return;
      _tickLevel();
    });
    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted) return;
      final next = _elapsed + 1;
      if (isVoiceNoteTooLong(Duration(seconds: next))) {
        unawaited(_finishRecording());
        return;
      }
      setState(() => _elapsed = next);
    });
  }

  @override
  Widget build(BuildContext context) {
    return Dialog.fullscreen(
      backgroundColor: Theme.of(context).colorScheme.surface,
      child: Column(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  _recording ? 'Recording $_elapsed / 60 s' : 'Voice note',
                  style: TextStyle(
                      fontSize: 20,
                      color: Theme.of(context).colorScheme.onSurface),
                ),
                const SizedBox(height: 6),
                Text(
                  _recording
                      ? 'Tap to stop recording.'
                      : 'Tap to start recording, tap again to stop.',
                  style: TextStyle(
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                      height: 1.4),
                ),
                if (_error != null) ...[
                  const SizedBox(height: 10),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    child: Text(
                      _error!,
                      style: const TextStyle(color: Colors.redAccent),
                    ),
                  ),
                ],
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 24),
            child: GestureDetector(
              onTap: _sending ? null : _toggleRecord,
              child: Container(
                height: 120,
                width: double.infinity,
                decoration: BoxDecoration(
                  color: _recording
                      ? Theme.of(context).colorScheme.errorContainer
                      : _sending
                          ? Theme.of(context).colorScheme.surfaceContainerHigh
                          : Theme.of(context).colorScheme.surfaceContainerHigh,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(
                    color: _recording
                        ? Theme.of(context).colorScheme.error
                        : Theme.of(context).colorScheme.outlineVariant,
                    width: 2,
                  ),
                ),
                child: _recording
                    ? _VoiceLevelMeter(
                        level: _level,
                        controller: _levelCtrl,
                        reduceMotion: reduceMotionOf(context),
                      )
                    : Center(
                        child: Icon(
                          PhosphorIconsRegular.microphone,
                          color: Theme.of(context).colorScheme.onSurface,
                          size: 44,
                        ),
                      ),
              ),
            ),
          ),
          const SizedBox(height: 12),
        ],
      ),
    );
  }
}

/// Simple visual affordance for long-press: scales down slightly and shows glow.
class _LongPressVisual extends StatefulWidget {
  const _LongPressVisual({
    required this.child,
    required this.onLongPress,
  });
  final Widget child;
  final VoidCallback onLongPress;

  @override
  State<_LongPressVisual> createState() => _LongPressVisualState();
}

class _LongPressVisualState extends State<_LongPressVisual>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl;
  late final Animation<double> _scaleAnim;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 120),
    );
    _scaleAnim = Tween<double>(begin: 1.0, end: 0.96).animate(
      CurvedAnimation(parent: _ctrl, curve: Curves.easeOutCubic),
    );
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  void _onLongPressStart(LongPressStartDetails _) {
    if (reduceMotionOf(context)) {
      _ctrl.value = 1.0;
    } else {
      _ctrl.forward();
    }
  }

  void _onLongPressEnd(LongPressEndDetails _) {
    if (reduceMotionOf(context)) {
      _ctrl.value = 0.0;
    } else {
      _ctrl.reverse();
    }
    widget.onLongPress();
  }

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onLongPressStart: _onLongPressStart,
      onLongPressEnd: _onLongPressEnd,
      onLongPressCancel: () {
        if (reduceMotionOf(context)) {
          _ctrl.value = 0.0;
        } else {
          _ctrl.reverse();
        }
      },
      child: AnimatedBuilder(
        animation: _ctrl,
        builder: (_, __) {
          return Transform.scale(
            scale: _scaleAnim.value,
            child: Container(
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(18),
                boxShadow: _ctrl.isAnimating || _ctrl.value > 0
                    ? [
                        BoxShadow(
                          color: Theme.of(context)
                              .colorScheme
                              .primary
                              .withValues(alpha: 0.3 * _scaleAnim.value),
                          blurRadius: 16 * _scaleAnim.value,
                          spreadRadius: 2 * _scaleAnim.value,
                        )
                      ]
                    : null,
              ),
              child: widget.child,
            ),
          );
        },
      ),
    );
  }
}

/// Highlight animation for search result navigation.
/// Pulses a glow around the message when navigated to from search.
class _SearchHighlight extends StatefulWidget {
  const _SearchHighlight({required this.child, this.isHighlighted = false});
  final Widget child;
  final bool isHighlighted;

  @override
  State<_SearchHighlight> createState() => _SearchHighlightState();
}

class _SearchHighlightState extends State<_SearchHighlight>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl;
  late final Animation<double> _pulseAnim;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1200),
    );
    _pulseAnim = Tween<double>(begin: 0.0, end: 1.0).animate(
      CurvedAnimation(parent: _ctrl, curve: Curves.easeInOutSine),
    );
    if (widget.isHighlighted) {
      _ctrl.repeat(reverse: true);
    }
  }

  @override
  void didUpdateWidget(_SearchHighlight oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.isHighlighted != oldWidget.isHighlighted) {
      if (widget.isHighlighted) {
        _ctrl.repeat(reverse: true);
      } else {
        _ctrl.stop();
        _ctrl.value = 0.0;
      }
    }
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _ctrl,
      builder: (_, __) {
        final glowOpacity = _pulseAnim.value * 0.3;
        return Container(
          decoration: widget.isHighlighted
              ? BoxDecoration(
                  borderRadius: BorderRadius.circular(18),
                  boxShadow: [
                    BoxShadow(
                      color: Theme.of(context)
                          .colorScheme
                          .primary
                          .withValues(alpha: glowOpacity),
                      blurRadius: 16 + 8 * _pulseAnim.value,
                      spreadRadius: 2 + 2 * _pulseAnim.value,
                    )
                  ],
                )
              : null,
          child: widget.child,
        );
      },
    );
  }
}

Map<String, dynamic>? _decodeAttachmentMap(String content, String prefix) {
  if (!content.startsWith(prefix)) return null;
  try {
    final decoded = jsonDecode(content.substring(prefix.length));
    if (decoded is Map) return Map<String, dynamic>.from(decoded);
  } catch (_) {}
  return null;
}

class _Bubble extends StatelessWidget {
  const _Bubble(
      {required this.msg,
      this.groupedTop = false,
      this.groupedBottom = false,
      required this.mine,
      required this.onLongPress,
      this.onReactionTap,
      this.replyTarget,
      this.pendingStatus,
      this.highlightId});
  final Message msg;
  final bool groupedTop;
  final bool groupedBottom;
  final bool mine;
  final VoidCallback onLongPress;
  final void Function(String messageId, String emoji)? onReactionTap;
  final Message? replyTarget;
  final String? pendingStatus;
  final String? highlightId;

  @override
  Widget build(BuildContext context) {
    final attachment = _decodeAttachmentMap(msg.content, 'attachment:');
    final offlineAttachment =
        _decodeAttachmentMap(msg.content, 'offline_attachment:');
    final adjusted = BorderRadius.only(
      topLeft: Radius.circular(!mine && groupedTop ? 8 : 16),
      topRight: Radius.circular(mine && groupedTop ? 8 : 16),
      bottomLeft: Radius.circular(!mine && groupedBottom ? 8 : 16),
      bottomRight: Radius.circular(mine && groupedBottom ? 8 : 16),
    );
    final isHighlighted = highlightId != null && highlightId == msg.id;
    return _SearchHighlight(
      isHighlighted: isHighlighted,
      child: Padding(
        padding: EdgeInsets.only(
          top: groupedTop ? 0 : BroSpacing.sm,
          bottom: groupedBottom ? 0 : BroSpacing.sm,
          left: mine ? 64 : BroSpacing.sm,
          right: mine ? BroSpacing.sm : 64,
        ),
        child: _LongPressVisual(
          onLongPress: () {
            HapticFeedback.mediumImpact();
            onLongPress();
          },
          child: Container(
            constraints: BoxConstraints(
              maxWidth:
                  (MediaQuery.sizeOf(context).width * 0.68).clamp(180.0, 520.0),
            ),
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            decoration: BoxDecoration(
              color: mine
                  ? Theme.of(context).colorScheme.primary
                  : Theme.of(context).colorScheme.surface.withValues(alpha: 0.82),
              borderRadius: adjusted,
              border: Border.all(
                color: mine
                    ? Colors.white.withValues(alpha: 0.16)
                    : Theme.of(context).colorScheme.outline.withValues(alpha: 0.24),
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              mainAxisSize: MainAxisSize.min,
              children: [
                if (msg.forwardFromId != null) ...[
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(PhosphorIconsRegular.arrowRight,
                          size: 14,
                          color: mine
                              ? Theme.of(context)
                                  .colorScheme
                                  .onPrimary
                                  .withValues(alpha: 0.7)
                              : Theme.of(context).colorScheme.onSurfaceVariant),
                      const SizedBox(width: 4),
                      Text(
                        'Forwarded',
                        style: TextStyle(
                          fontSize: 11,
                          fontStyle: FontStyle.italic,
                          fontWeight: FontWeight.w600,
                          color: mine
                              ? Theme.of(context)
                                  .colorScheme
                                  .onPrimary
                                  .withValues(alpha: 0.8)
                              : Theme.of(context).colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                ],
                if (replyTarget != null)
                  _ReplyPreviewInline(msg: replyTarget!, mine: mine),
                if (msg.contentFormat == LegacyMessageCodec.poll)
                  _PollContent(
                    messageId: msg.id,
                    conversationId: msg.conversationId,
                    poll: msg.forwardFromId == null
                        ? parsePollMessageSnapshot(
                            msg.content,
                            messageId: msg.id,
                            conversationId: msg.conversationId,
                          )
                        : null,
                    mine: mine,
                  )
                else if (msg.content.startsWith('voice:'))
                  _VoiceMessage(content: msg.content, mine: mine)
                else if (attachment != null)
                  _AttachmentContent(
                    attachment: attachment,
                    mine: mine,
                    messageId: msg.id,
                  )
                else if (offlineAttachment != null)
                  _PendingAttachmentContent(
                    attachment: offlineAttachment,
                    localId: msg.id,
                    mine: mine,
                    pendingStatus: pendingStatus,
                  )
                else if (msg.contentFormat ==
                        LegacyMessageCodec.gameChallenge ||
                    msg.contentFormat == LegacyMessageCodec.watchParty)
                  const Text('This shared app is no longer available.')
                else
                  PostLinkMessage(
                    text: msg.content,
                    fontSize: 16,
                    color: mine
                        ? Theme.of(context).colorScheme.onPrimary
                        : Theme.of(context).colorScheme.onSurface,
                  ),
                if (msg.reactions.isNotEmpty) ...[
                  const SizedBox(height: 4),
                  _ReactionsRow(
                    reactions: msg.reactions,
                    mine: mine,
                    onTap: onReactionTap != null
                        ? (emoji) => onReactionTap!(msg.id, emoji)
                        : null,
                  ),
                ],
                const SizedBox(height: 2),
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (msg.pinnedAt != null) ...[
                      Icon(PhosphorIconsFill.pushPin,
                          size: 11,
                          color: mine
                              ? Theme.of(context).colorScheme.onPrimary
                              : Theme.of(context).colorScheme.primary),
                      const SizedBox(width: 3),
                    ],
                    if (msg.editedAt != null) ...[
                      Text('edited',
                          style: TextStyle(
                              fontSize: 10,
                              color: mine
                                  ? Theme.of(context)
                                      .colorScheme
                                      .onPrimary
                                      .withValues(alpha: 0.7)
                                  : Theme.of(context)
                                      .colorScheme
                                      .onSurfaceVariant)),
                      const SizedBox(width: 4),
                    ],
                    Text(_fmtTime(msg.createdAt),
                        style: TextStyle(
                            fontSize: 11,
                            color: mine
                                ? Theme.of(context)
                                    .colorScheme
                                    .onPrimary
                                    .withValues(alpha: 0.7)
                                : Theme.of(context)
                                    .colorScheme
                                    .onSurfaceVariant)),
                    if (mine) ...[
                      const SizedBox(width: 3),
                      _MessageStatusIndicator(
                        pendingStatus: pendingStatus,
                        readByPeer: msg.readByPeer,
                      ),
                    ],
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  static String _fmtTime(DateTime t) {
    final local = t.toLocal();
    final h =
        local.hour == 0 ? 12 : (local.hour > 12 ? local.hour - 12 : local.hour);
    final m = local.minute.toString().padLeft(2, '0');
    final ap = local.hour >= 12 ? 'PM' : 'AM';
    return '$h:$m $ap';
  }
}

Future<void> _showAttachmentActions(
  BuildContext context,
  String objectPath,
  String name,
  String? kind,
) async {
  final isImage = kind == 'image';
  final isVideo = kind == 'video';
  await showModalBottomSheet<void>(
    context: context,
    backgroundColor: Theme.of(context).colorScheme.surface,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
    ),
    builder: (ctx) => SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const SizedBox(height: 8),
          Container(
            width: 40,
            height: 4,
            decoration: BoxDecoration(
              color:
                  Theme.of(context).colorScheme.outline.withValues(alpha: 0.5),
              borderRadius: BorderRadius.circular(2),
            ),
          ),
          const SizedBox(height: 16),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Text(
              name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: Theme.of(context).colorScheme.onSurface,
                fontSize: 16,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          const SizedBox(height: 20),
          ListTile(
            leading: Icon(PhosphorIconsRegular.downloadSimple,
                color: Theme.of(context).colorScheme.primary),
            title: const Text('Download'),
            subtitle:
                Text(isImage || isVideo ? 'Save to gallery' : 'Save to files'),
            onTap: () async {
              Navigator.pop(ctx);
              await _downloadAttachment(
                  context, objectPath, name, isImage, isVideo);
            },
          ),
          ListTile(
            leading: Icon(PhosphorIconsRegular.shareNetwork,
                color: Theme.of(context).colorScheme.primary),
            title: const Text('Share'),
            onTap: () async {
              Navigator.pop(ctx);
              await _shareAttachment(context, objectPath, name);
            },
          ),
          const SizedBox(height: 8),
        ],
      ),
    ),
  );
}

Future<void> _downloadAttachment(
  BuildContext context,
  String objectPath,
  String name,
  bool isImage,
  bool isVideo,
) async {
  try {
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
          content: Text('Downloading…'), duration: Duration(seconds: 30)),
    );
    if (isImage || isVideo) {
      final url = await Supa.attachmentUrl(objectPath);
      Uint8List? bytes;
      if (url.isNotEmpty) {
        final response = await http.get(Uri.parse(url));
        bytes = response.bodyBytes;
      }
      final error = await AttachmentMedia.saveToGallery(
        bytes ?? Uint8List(0),
        name,
      );
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).clearSnackBars();
      if (error != null) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(error)),
        );
      } else {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
              content: Text(isVideo
                  ? 'Video saved to gallery'
                  : 'Image saved to gallery')),
        );
      }
    } else {
      final file = await AttachmentMedia.download(objectPath, name);
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).clearSnackBars();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Saved to ${file.path}')),
      );
    }
  } catch (e) {
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).clearSnackBars();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
          content: Text(friendlyErrorMessage(e, fallback: 'Download failed'))),
    );
  }
}

Future<void> _shareAttachment(
  BuildContext context,
  String objectPath,
  String name,
) async {
  try {
    await AttachmentMedia.share(objectPath, name);
  } catch (e) {
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
          content: Text(friendlyErrorMessage(e, fallback: 'Share failed'))),
    );
  }
}

class _AttachmentContent extends StatelessWidget {
  const _AttachmentContent({
    required this.attachment,
    required this.mine,
    required this.messageId,
  });
  final Map<String, dynamic> attachment;
  final bool mine;
  final String messageId;
  @override
  Widget build(BuildContext context) {
    final previewWidth =
        (MediaQuery.sizeOf(context).width * 0.58).clamp(120.0, 220.0);
    final objectPath = attachment['path'] as String?;
    final name = attachment['name'] as String? ?? 'Shared file';
    if (objectPath == null) {
      return Text(name,
          style: TextStyle(color: Theme.of(context).colorScheme.onSurface));
    }
    return FutureBuilder<String>(
      future: Supa.attachmentUrl(objectPath),
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return SizedBox(
            width: 220,
            child: TextButton.icon(
              onPressed: () async {
                try {
                  final url = await Supa.attachmentUrl(objectPath);
                  await launchUrl(Uri.parse(url),
                      mode: LaunchMode.externalApplication);
                } catch (_) {
                  if (context.mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(
                          content: Text(
                              "This file isn't ready yet. Try again in a moment.")),
                    );
                  }
                }
              },
              icon: const Icon(PhosphorIconsRegular.arrowClockwise),
              label: const Text("Couldn't open this file"),
            ),
          );
        }
        if (!snapshot.hasData) {
          return const SizedBox(
              width: 180,
              height: 54,
              child: Center(child: BroSpinner(size: 18)));
        }
        final url = Uri.parse(snapshot.data!);
        if (attachment['kind'] == 'image') {
          final heroTag = 'chat-attachment-$messageId-$objectPath';
          return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                GestureDetector(
                  onTap: () {
                    Navigator.of(context).push<void>(
                      MaterialPageRoute<void>(
                        builder: (_) => _AttachmentImageViewer(
                          url: url.toString(),
                          heroTag: reduceMotionOf(context) ? null : heroTag,
                        ),
                      ),
                    );
                  },
                  onLongPress: () => _showAttachmentActions(
                      context, objectPath, name, attachment['kind'] as String?),
                  child: ClipRRect(
                      borderRadius: BorderRadius.circular(12),
                      child: Hero(
                        tag: heroTag,
                        child: CachedImage(
                            url: url.toString(),
                            width: previewWidth,
                            height: 190,
                            fit: BoxFit.cover,
                            errorWidget: SizedBox(
                                width: previewWidth,
                                height: 100,
                                child:
                                    const Icon(PhosphorIconsRegular.imageBroken))),
                      )),
                ),
                const SizedBox(height: 5),
                Text(name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                        fontSize: 12,
                        color: mine
                            ? Theme.of(context).colorScheme.onPrimary
                            : Theme.of(context).colorScheme.onSurface)),
              ]);
        }
        return InkWell(
          onTap: () => launchUrl(url, mode: LaunchMode.externalApplication),
          onLongPress: () => _showAttachmentActions(
              context, objectPath, name, attachment['kind'] as String?),
          child: BroGlassSurface(
            color: mine
                ? Colors.white
                : Theme.of(context).colorScheme.surface,
            opacity: mine ? 0.16 : 0.42,
            fallbackOpacity: 0.94,
            borderRadius: 12,
            enableShadow: false,
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              Icon(
                attachment['kind'] == 'video'
                    ? PhosphorIconsRegular.fileVideo
                    : PhosphorIconsRegular.file,
                color: mine
                    ? Theme.of(context).colorScheme.onPrimary
                    : Theme.of(context).colorScheme.primary,
              ),
              const SizedBox(width: 8),
              Flexible(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      name,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: mine
                            ? Theme.of(context).colorScheme.onPrimary
                            : Theme.of(context).colorScheme.onSurface,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    Text(
                      'Tap to open',
                      style: TextStyle(
                        fontSize: 11,
                        color: mine
                            ? Theme.of(context)
                                .colorScheme
                                .onPrimary
                                .withValues(alpha: 0.7)
                            : Theme.of(context)
                                .colorScheme
                                .onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 4),
              IconButton(
                tooltip: 'Download attachment',
                onPressed: () => _downloadAttachment(
                  context,
                  objectPath,
                  name,
                  false,
                  attachment['kind'] == 'video',
                ),
                style: IconButton.styleFrom(
                  minimumSize: const Size(48, 48),
                  padding: EdgeInsets.zero,
                ),
                icon: Icon(
                  PhosphorIconsRegular.downloadSimple,
                  size: 20,
                  color: mine
                      ? Theme.of(context).colorScheme.onPrimary
                      : Theme.of(context).colorScheme.primary,
                ),
              ),
            ]),
          ),
        );
      },
    );
  }
}

class _PendingAttachmentContent extends StatelessWidget {
  const _PendingAttachmentContent({
    required this.attachment,
    required this.localId,
    required this.mine,
    this.pendingStatus,
  });

  final Map<String, dynamic> attachment;
  final String localId;
  final bool mine;
  final String? pendingStatus;

  @override
  Widget build(BuildContext context) {
    final previewWidth =
        (MediaQuery.sizeOf(context).width * 0.58).clamp(120.0, 220.0);
    final name = attachment['name'] as String? ?? 'Shared file';
    final kind = attachment['kind'] as String?;
    final failed = pendingStatus == 'failed';
    final statusLabel = failed
        ? 'Upload failed · retry from the outbox'
        : pendingStatus == 'sending'
            ? 'Uploading attachment…'
            : 'Waiting to upload';
    final foreground = mine
        ? Theme.of(context).colorScheme.onPrimary
        : Theme.of(context).colorScheme.onSurface;
    final muted = foreground.withValues(alpha: 0.72);

    if (kind == 'image') {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(12),
            child: FutureBuilder<Uint8List?>(
              future: OfflineBlobStore.read(localId),
              builder: (context, snapshot) {
                if (snapshot.hasData && snapshot.data != null) {
                  return Image.memory(
                    snapshot.data!,
                    width: previewWidth,
                    height: 190,
                    fit: BoxFit.cover,
                    gaplessPlayback: true,
                  );
                }
                return SizedBox(
                  width: previewWidth,
                  height: 150,
                  child: Center(
                    child: failed
                        ? Icon(PhosphorIconsRegular.imageBroken, color: muted)
                        : BroSpinner(size: 18),
                  ),
                );
              },
            ),
          ),
          const SizedBox(height: 5),
          Text(name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 12, color: foreground)),
          const SizedBox(height: 2),
          Text(statusLabel, style: TextStyle(fontSize: 10, color: muted)),
        ],
      );
    }

    return Row(mainAxisSize: MainAxisSize.min, children: [
      Icon(
        kind == 'video'
            ? PhosphorIconsRegular.fileVideo
            : PhosphorIconsRegular.file,
        color: muted,
      ),
      const SizedBox(width: 8),
      Flexible(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(name,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style:
                    TextStyle(color: foreground, fontWeight: FontWeight.w600)),
            const SizedBox(height: 2),
            Text(statusLabel, style: TextStyle(fontSize: 11, color: muted)),
          ],
        ),
      ),
    ]);
  }
}

class _AttachmentImageViewer extends StatelessWidget {
  const _AttachmentImageViewer({required this.url, this.heroTag});

  final String url;
  final String? heroTag;

  @override
  Widget build(BuildContext context) {
    Widget image = CachedImage(url: url, fit: BoxFit.contain);
    if (heroTag != null) {
      image = Hero(tag: heroTag!, child: image);
    }

    return Scaffold(
      backgroundColor: Colors.black,
      body: Stack(
        fit: StackFit.expand,
        children: [
          InteractiveViewer(
            maxScale: 4.0,
            child: Center(child: image),
          ),
          Positioned(
            top: 0,
            right: 12,
            child: SafeArea(
              child: IconButton(
                tooltip: 'Close image',
                icon: const Icon(PhosphorIconsRegular.x, color: Colors.white, size: 28),
                onPressed: () => Navigator.of(context).pop(),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _Composer extends StatefulWidget {
  const _Composer({
    this.focusNode,
    required this.controller,
    required this.onSend,
    this.onTypingChanged,
    this.onAttach,
    this.onVoice,
    this.onEmoji,
  });
  final FocusNode? focusNode;
  final TextEditingController controller;
  final VoidCallback onSend;
  final ValueChanged<String>? onTypingChanged;
  final VoidCallback? onAttach;
  final VoidCallback? onVoice;
  final VoidCallback? onEmoji;

  @override
  State<_Composer> createState() => _ComposerState();
}

class _ComposerState extends State<_Composer> {
  FocusNode? _focusNode;

  @override
  void initState() {
    super.initState();
    _focusNode = widget.focusNode ?? FocusNode(onKeyEvent: _handleKeyEvent);
  }

  @override
  void dispose() {
    if (widget.focusNode == null) _focusNode?.dispose();
    super.dispose();
  }

  KeyEventResult _handleKeyEvent(FocusNode node, KeyEvent event) {
    if (!kIsWeb) return KeyEventResult.ignored;
    final isEnter = event.logicalKey == LogicalKeyboardKey.enter ||
        event.logicalKey == LogicalKeyboardKey.numpadEnter;
    if (event is KeyDownEvent &&
        isEnter &&
        !HardwareKeyboard.instance.isShiftPressed &&
        !HardwareKeyboard.instance.isControlPressed &&
        !HardwareKeyboard.instance.isAltPressed &&
        !HardwareKeyboard.instance.isMetaPressed) {
      if (widget.controller.text.trim().isNotEmpty) {
        widget.onSend();
      }
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 16),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          BroGlassSurface(
            borderRadius: 24,
            opacity: 0.82,
            fallbackOpacity: 0.94,
            enableShadow: false,
            padding: const EdgeInsets.symmetric(horizontal: BroSpacing.xs, vertical: BroSpacing.xs),
            child: Row(
              children: [
                IconButton(
                  tooltip: 'Attach a file',
                  onPressed: widget.onAttach,
                  icon: Icon(PhosphorIconsRegular.plus,
                      color: scheme.onSurfaceVariant, size: 22),
                ),
                const SizedBox(width: 4),
                Expanded(
                  child: TextField(
                    controller: widget.controller,
                    focusNode: _focusNode,
                    minLines: 1,
                    maxLines: 5,
                    textInputAction:
                        kIsWeb ? TextInputAction.send : TextInputAction.newline,
                    onChanged: widget.onTypingChanged,
                    style: BroType.body(Theme.of(context)).copyWith(
                      color: scheme.onSurface,
                    ),
                    decoration: InputDecoration(
                      hintText: 'Write a message…',
                      hintStyle: BroType.bodySmall(Theme.of(context)).copyWith(
                        color: scheme.onSurfaceVariant.withValues(alpha: 0.72),
                      ),
                      border: InputBorder.none,
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: BroSpacing.xs,
                        vertical: BroSpacing.xs,
                      ),
                    ),
                  ),
                ),
                IconButton(
                  tooltip: 'Emoji and GIFs',
                  onPressed: widget.onEmoji,
                  icon: Icon(PhosphorIconsRegular.smiley,
                      color: scheme.onSurfaceVariant, size: 22),
                ),
                const SizedBox(width: 4),
                ValueListenableBuilder<TextEditingValue>(
                  valueListenable: widget.controller,
                  builder: (_, value, __) {
                    final hasText = value.text.trim().isNotEmpty;
                    return AnimatedSwitcher(
                      duration: reduceMotionOf(context)
                          ? Duration.zero
                          : const Duration(milliseconds: 180),
                      child: hasText
                          ? IconButton(
                              key: const ValueKey('send-btn'),
                              tooltip: 'Send message',
                              onPressed: widget.onSend,
                              style: IconButton.styleFrom(
                                backgroundColor: scheme.primary,
                                foregroundColor: scheme.onPrimary,
                                minimumSize: const Size(48, 48),
                                padding: EdgeInsets.zero,
                              ),
                              icon: Icon(PhosphorIconsFill.paperPlaneRight,
                                  size: 20),
                            )
                          : IconButton(
                              key: const ValueKey('mic-btn'),
                              tooltip: 'Record voice note',
                              onPressed: widget.onVoice,
                              style: IconButton.styleFrom(
                                backgroundColor:
                                    scheme.primary.withValues(alpha: 0.14),
                                foregroundColor: scheme.primary,
                                minimumSize: const Size(48, 48),
                                padding: EdgeInsets.zero,
                                side: BorderSide(
                                  color: scheme.primary.withValues(alpha: 0.40),
                                ),
                              ),
                              icon: Icon(PhosphorIconsRegular.microphone,
                                  size: 20),
                            ),
                    );
                  },
                ),
              ],
            ),
          ),
          if (kIsWeb)
            Padding(
              padding: const EdgeInsets.only(top: 6, right: 6),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  Icon(PhosphorIconsRegular.paperPlaneRight,
                      size: 13,
                      color: scheme.onSurfaceVariant.withValues(alpha: 0.70)),
                  const SizedBox(width: 4),
                  Text(
                    'Enter to send · Shift+Enter for a new line',
                    style: TextStyle(
                      color: scheme.onSurfaceVariant.withValues(alpha: 0.75),
                      fontSize: 12,
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

class _ActionBtn extends StatelessWidget {
  const _ActionBtn(this.icon, {this.onTap, this.tooltip});
  final IconData icon;
  final VoidCallback? onTap;
  final String? tooltip;
  @override
  Widget build(BuildContext context) {
    return IconButton(
      tooltip: tooltip,
      hoverColor: Theme.of(context).colorScheme.surfaceContainerHighest,
      focusColor: Theme.of(context).colorScheme.surfaceContainerHighest,
      icon: Icon(icon,
          color: Theme.of(context).colorScheme.onSurfaceVariant, size: 22),
      onPressed: onTap ?? () {},
    );
  }
}

class _MenuTile extends StatelessWidget {
  const _MenuTile(
      {required this.icon, required this.label, required this.onTap});
  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return ListTile(
      leading: Icon(icon,
          color: Theme.of(context).colorScheme.onSurfaceVariant, size: 22),
      title: Text(label,
          style: TextStyle(
              color: Theme.of(context).colorScheme.onSurface, fontSize: 15)),
      onTap: onTap,
    );
  }
}

class _AttachActionItem extends StatelessWidget {
  const _AttachActionItem({
    required this.icon,
    required this.label,
    required this.color,
    this.iconColor = Colors.white,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final Color color;
  final Color iconColor;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return PressScale(
      scaleFactor: 0.9,
      onTap: onTap,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 52,
            height: 52,
            decoration: BoxDecoration(
              color: color.withValues(alpha: 0.16),
              shape: BoxShape.circle,
              border: Border.all(
                color: color.withValues(alpha: 0.35),
                width: 1.5,
              ),
            ),
            child: Center(
              child: Icon(
                icon,
                color: color == Theme.of(context).colorScheme.primary
                    ? iconColor
                    : color,
                size: 24,
              ),
            ),
          ),
          const SizedBox(height: 8),
          Text(
            label,
            style: TextStyle(
              color: Theme.of(context).colorScheme.onSurface,
              fontSize: 12,
              fontWeight: FontWeight.w500,
            ),
          ),
        ],
      ),
    );
  }
}

/// Poll creation bottom sheet.
class _PollComposerSheet extends StatefulWidget {
  const _PollComposerSheet({
    required this.conversationId,
    this.onCreated,
  });
  final String conversationId;
  final VoidCallback? onCreated;

  @override
  State<_PollComposerSheet> createState() => _PollComposerSheetState();
}

class _PollComposerSheetState extends State<_PollComposerSheet> {
  final _questionCtrl = TextEditingController();
  final List<TextEditingController> _optionCtrls = [
    TextEditingController(),
    TextEditingController(),
  ];
  bool _allowsMultiple = false;
  String _duration = '1d'; // 1d, 1w, 30d, or never
  bool _sending = false;

  static const _durations = {
    '1d': '1 day',
    '1w': '1 week',
    '30d': '30 days',
    'never': 'Never',
  };

  @override
  void dispose() {
    _questionCtrl.dispose();
    for (final c in _optionCtrls) {
      c.dispose();
    }
    super.dispose();
  }

  List<String> get _options => _optionCtrls
      .map((c) => c.text.trim())
      .where((t) => t.isNotEmpty)
      .toList();

  bool get _canCreate =>
      _questionCtrl.text.trim().isNotEmpty && _options.length >= 2;

  void _addOption() {
    if (_optionCtrls.length >= 10) return;
    setState(() => _optionCtrls.add(TextEditingController()));
  }

  void _removeOption(int index) {
    if (_optionCtrls.length <= 2) return;
    setState(() {
      _optionCtrls[index].dispose();
      _optionCtrls.removeAt(index);
    });
  }

  DateTime? get _expiresAt {
    switch (_duration) {
      case '1d':
        return DateTime.now().add(const Duration(days: 1));
      case '1w':
        return DateTime.now().add(const Duration(days: 7));
      case '30d':
        return DateTime.now().add(const Duration(days: 30));
      default:
        return null;
    }
  }

  Future<void> _create() async {
    final question = _questionCtrl.text.trim();
    final options = _options;
    if (question.isEmpty || options.length < 2) return;
    setState(() => _sending = true);
    try {
      await Supa.createPoll(
        conversationId: widget.conversationId,
        question: question,
        options: options,
        allowsMultiple: _allowsMultiple,
        expiresAt: _expiresAt,
      );
      if (mounted) {
        Navigator.of(context).pop();
        widget.onCreated?.call();
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Could not create poll: $e')),
        );
        setState(() => _sending = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.only(
        left: 16,
        right: 16,
        top: 12,
        bottom: MediaQuery.viewInsetsOf(context).bottom + 24,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Center(
            child: Container(
              width: 36,
              height: 4,
              decoration: BoxDecoration(
                color: Theme.of(context)
                    .colorScheme
                    .onSurfaceVariant
                    .withValues(alpha: 0.35),
                borderRadius: BorderRadius.circular(2),
              ),
            ),
          ),
          const SizedBox(height: 18),
          Row(
            children: [
              Icon(PhosphorIconsRegular.chartBar,
                  color: Theme.of(context).colorScheme.primary),
              const SizedBox(width: 8),
              Text(
                'Create a poll',
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w800,
                  color: Theme.of(context).colorScheme.onSurface,
                ),
              ),
              const Spacer(),
              IconButton(
                tooltip: 'Close',
                icon: const Icon(PhosphorIconsRegular.x),
                color: Theme.of(context).colorScheme.onSurfaceVariant,
                onPressed: () => Navigator.pop(context),
              ),
            ],
          ),
          const SizedBox(height: 16),
          TextField(
            controller: _questionCtrl,
            onChanged: (_) => setState(() {}),
            maxLength: 160,
            decoration: InputDecoration(
              labelText: 'Question',
              hintText: 'Where should we eat?',
              filled: true,
              fillColor: Theme.of(context).colorScheme.surfaceContainerHighest,
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(14),
                borderSide: BorderSide.none,
              ),
            ),
          ),
          const SizedBox(height: 12),
          ..._optionCtrls.asMap().entries.map((entry) {
            final index = entry.key;
            final ctrl = entry.value;
            return Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: ctrl,
                      onChanged: (_) => setState(() {}),
                      maxLength: 80,
                      decoration: InputDecoration(
                        labelText: 'Option ${index + 1}',
                        filled: true,
                        fillColor: Theme.of(context)
                            .colorScheme
                            .surfaceContainerHighest,
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(14),
                          borderSide: BorderSide.none,
                        ),
                        counterText: '',
                      ),
                    ),
                  ),
                  if (_optionCtrls.length > 2)
                    IconButton(
                      tooltip: 'Remove option',
                      icon: const Icon(PhosphorIconsRegular.x),
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                      onPressed: () => _removeOption(index),
                    ),
                ],
              ),
            );
          }),
          if (_optionCtrls.length < 10)
            TextButton.icon(
              onPressed: _addOption,
              icon: const Icon(PhosphorIconsRegular.plus),
              label: const Text('Add option'),
              style: TextButton.styleFrom(
                  foregroundColor: Theme.of(context).colorScheme.primary),
            ),
          const SizedBox(height: 8),
          Row(
            children: [
              Checkbox(
                value: _allowsMultiple,
                onChanged: (v) => setState(() => _allowsMultiple = v ?? false),
                checkColor: Theme.of(context).colorScheme.onPrimary,
                activeColor: Theme.of(context).colorScheme.primary,
              ),
              const SizedBox(width: 4),
              Expanded(
                child: Text(
                  'Allow multiple answers',
                  style: TextStyle(
                      color: Theme.of(context).colorScheme.onSurface,
                      fontSize: 14),
                ),
              ),
              PopupMenuButton<String>(
                initialValue: _duration,
                onSelected: (v) => setState(() => _duration = v),
                itemBuilder: (_) => _durations.entries
                    .map((e) => PopupMenuItem<String>(
                        value: e.key, child: Text(e.value)))
                    .toList(),
                child: Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  decoration: BoxDecoration(
                    color:
                        Theme.of(context).colorScheme.surfaceContainerHighest,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(
                        color: Theme.of(context).colorScheme.outline),
                  ),
                  child: Row(
                    children: [
                      Icon(PhosphorIconsRegular.clock,
                          size: 16,
                          color:
                              Theme.of(context).colorScheme.onSurfaceVariant),
                      const SizedBox(width: 6),
                      Text(
                        'Ends: ${_durations[_duration]}',
                        style: TextStyle(
                            color: Theme.of(context).colorScheme.onSurface,
                            fontSize: 13),
                      ),
                      Icon(PhosphorIconsRegular.caretDown,
                          size: 18,
                          color:
                              Theme.of(context).colorScheme.onSurfaceVariant),
                    ],
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          SizedBox(
            width: double.infinity,
            child: FilledButton.icon(
              onPressed: _canCreate && !_sending ? _create : null,
              style: FilledButton.styleFrom(
                backgroundColor: Theme.of(context).colorScheme.primary,
                foregroundColor: Theme.of(context).colorScheme.onPrimary,
                disabledBackgroundColor: Colors.white24,
                padding: const EdgeInsets.symmetric(vertical: 14),
              ),
              icon: _sending
                  ? BroSpinner(
                      size: 16, color: Theme.of(context).colorScheme.onPrimary)
                  : const Icon(PhosphorIconsFill.paperPlaneRight),
              label: const Text('Create poll',
                  style: TextStyle(fontWeight: FontWeight.w800)),
            ),
          ),
        ],
      ),
    );
  }
}

/// In-chat full-text search bottom sheet. Returns the selected message row
/// (so the caller can scroll to it) via `Navigator.pop`.
class _SearchSheet extends StatefulWidget {
  const _SearchSheet({required this.conversationId});
  final String conversationId;

  @override
  State<_SearchSheet> createState() => _SearchSheetState();
}

class _SearchSheetState extends State<_SearchSheet> {
  final _searchCtrl = TextEditingController();
  Timer? _debounce;
  bool _searching = false;
  List<Map<String, dynamic>> _results = const [];
  String? _error;

  @override
  void dispose() {
    _debounce?.cancel();
    _searchCtrl.dispose();
    super.dispose();
  }

  void _onChanged(String query) {
    _debounce?.cancel();
    final trimmed = query.trim();
    if (trimmed.isEmpty) {
      setState(() {
        _results = const [];
        _searching = false;
        _error = null;
      });
      return;
    }
    setState(() => _searching = true);
    _debounce = Timer(const Duration(milliseconds: 400), () async {
      try {
        final results = await Supa.searchMessages(
          conversationId: widget.conversationId,
          query: trimmed,
        );
        if (!mounted) return;
        setState(() {
          _results = results;
          _searching = false;
          _error = null;
        });
      } catch (e) {
        if (!mounted) return;
        setState(() {
          _searching = false;
          _error = 'Search failed. Try again.';
        });
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.only(
          left: 16,
          right: 16,
          top: 12,
          bottom: MediaQuery.viewInsetsOf(context).bottom + 16,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Center(
              child: Container(
                width: 36,
                height: 4,
                decoration: BoxDecoration(
                  color: Theme.of(context)
                      .colorScheme
                      .onSurfaceVariant
                      .withValues(alpha: 0.35),
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
            const SizedBox(height: 16),
            UnrollingSearchField(
              controller: _searchCtrl,
              onChanged: _onChanged,
              hintText: 'Search in this chat',
              autofocus: true,
              loading: _searching,
            ),
            const SizedBox(height: 12),
            if (_error != null)
              Padding(
                padding: const EdgeInsets.all(16),
                child: Text(_error!,
                    style: const TextStyle(color: Colors.redAccent)),
              )
            else if (_results.isEmpty &&
                !_searching &&
                _searchCtrl.text.trim().isNotEmpty)
              Padding(
                padding: EdgeInsets.all(16),
                child: Text('No messages found.',
                    style: TextStyle(
                        color: Theme.of(context).colorScheme.onSurfaceVariant)),
              )
            else
              Flexible(
                child: ListView.separated(
                  shrinkWrap: true,
                  controller: ScrollController(),
                  itemCount: _results.length,
                  separatorBuilder: (_, __) => Divider(
                    height: 1,
                    color: Theme.of(context).colorScheme.outline,
                  ),
                  itemBuilder: (context, index) {
                    final row = _results[index];
                    final snippet = row['snippet'] as String? ?? '';
                    final content =
                        (row['content'] as String? ?? '').replaceAll('\n', ' ');
                    final contentFormat = row['content_format'] as String?;
                    final createdAt =
                        DateTime.tryParse(row['created_at'] as String? ?? '');
                    return ListTile(
                      dense: true,
                      leading: Icon(PhosphorIconsRegular.chatCircle,
                          size: 20,
                          color:
                              Theme.of(context).colorScheme.onSurfaceVariant),
                      title: Text(
                        _cleanSnippet(
                          snippet,
                          content,
                          contentFormat,
                          forwarded: row['forward_from_id'] != null,
                        ),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                            fontSize: 14,
                            color: Theme.of(context).colorScheme.onSurface),
                      ),
                      subtitle: createdAt == null
                          ? null
                          : Text(
                              _formatSearchTime(createdAt),
                              style: TextStyle(
                                  fontSize: 11,
                                  color: Theme.of(context)
                                      .colorScheme
                                      .onSurfaceVariant),
                            ),
                      onTap: () => Navigator.pop(context, row),
                    );
                  },
                ),
              ),
          ],
        ),
      ),
    );
  }

  /// Use the DB snippet when available (has <mark> highlights); otherwise
  /// fall back to the raw content. Strip any markup if present.
  String _cleanSnippet(
    String snippet,
    String content,
    String? contentFormat, {
    bool forwarded = false,
  }) {
    final format = contentFormat ?? '';
    final structured = format == LegacyMessageCodec.poll ||
        format == LegacyMessageCodec.signal ||
        format == LegacyMessageCodec.gameChallenge ||
        format == LegacyMessageCodec.watchParty ||
        content.startsWith('voice:') ||
        content.startsWith('attachment:') ||
        content.startsWith('offline_attachment:');
    if (structured ||
        (format.isNotEmpty &&
            format != LegacyMessageCodec.plaintext &&
            format != LegacyMessageCodec.unversioned)) {
      return messagePreviewText(
        content,
        format: format,
        forwarded: forwarded,
      );
    }
    final finalSnippet = snippet.isNotEmpty ? snippet : content;
    return finalSnippet
        .replaceAll('<mark>', '')
        .replaceAll('</mark>', '')
        .trim();
  }

  String _formatSearchTime(DateTime dt) {
    final now = DateTime.now();
    final diff = now.difference(dt);
    if (diff.inMinutes < 1) return 'just now';
    if (diff.inHours < 1) return '${diff.inMinutes}m ago';
    if (diff.inDays < 1) {
      final h = dt.hour.toString().padLeft(2, '0');
      final m = dt.minute.toString().padLeft(2, '0');
      return 'today at $h:$m';
    }
    if (diff.inDays < 7) return '${diff.inDays}d ago';
    final d = dt.day.toString().padLeft(2, '0');
    final mo = (dt.month + 1).toString().padLeft(2, '0');
    return '$d/$mo/${dt.year}';
  }
}

/// Forward message conversation picker sheet.
class _ForwardSheet extends StatefulWidget {
  const _ForwardSheet({
    required this.sourceMessage,
    this.onForwarded,
  });
  final Message sourceMessage;
  final VoidCallback? onForwarded;

  @override
  State<_ForwardSheet> createState() => _ForwardSheetState();
}

class _ForwardSheetState extends State<_ForwardSheet> {
  final _searchCtrl = TextEditingController();
  Timer? _debounce;
  bool _loading = true;
  List<Conversation> _conversations = const [];
  String? _error;

  @override
  void initState() {
    super.initState();
    _loadConversations();
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadConversations({String query = ''}) async {
    setState(() => _loading = true);
    try {
      final raw = await Supa.fetchConversationPreviews();
      final all = Supa.conversationsFromRows(raw
          .whereType<Map<String, dynamic>>()
          .where((r) => !(r['is_circle'] as bool? ?? false))
          .toList());
      var conversations = all
          .where((c) =>
              (c.peerId != null || c.isGroup) &&
              !c.isIncomingMessageRequest &&
              !c.isHiddenMessageRequest &&
              c.requestStatus != 'declined' &&
              c.id != widget.sourceMessage.conversationId)
          .toList();
      if (query.isNotEmpty) {
        final term = query.toLowerCase();
        conversations = conversations
            .where((c) => c.isGroup
                ? (c.groupName ?? '').toLowerCase().contains(term)
                : (c.peerDisplayName ?? c.peerUsername ?? '')
                    .toLowerCase()
                    .contains(term))
            .toList();
      }
      if (!mounted) return;
      setState(() {
        _conversations = conversations;
        _loading = false;
        _error = null;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = 'Could not load conversations.';
      });
    }
  }

  void _onSearchChanged(String value) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 300), () {
      _loadConversations(query: value.trim());
    });
  }

  Future<void> _forwardTo(Conversation conversation) async {
    try {
      await Supa.forwardMessage(
        messageId: widget.sourceMessage.id,
        targetConversationId: conversation.id,
      );
      if (!mounted) return;
      Navigator.pop(context);
      widget.onForwarded?.call();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(friendlyErrorMessage(e,
              fallback: "Couldn't forward that message. Please try again.")),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.only(
          left: 16,
          right: 16,
          top: 12,
          bottom: MediaQuery.viewInsetsOf(context).bottom + 16,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Center(
              child: Container(
                width: 36,
                height: 4,
                decoration: BoxDecoration(
                  color: Theme.of(context)
                      .colorScheme
                      .onSurfaceVariant
                      .withValues(alpha: 0.35),
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
            const SizedBox(height: 16),
            Row(
              children: [
                Icon(PhosphorIconsRegular.arrowRight,
                    color: Theme.of(context).colorScheme.primary),
                const SizedBox(width: 8),
                Text(
                  'Forward message',
                  style: TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w800,
                    color: Theme.of(context).colorScheme.onSurface,
                  ),
                ),
                const Spacer(),
                IconButton(
                  tooltip: 'Close',
                  icon: const Icon(PhosphorIconsRegular.x),
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                  onPressed: () => Navigator.pop(context),
                ),
              ],
            ),
            const SizedBox(height: 16),
            TextField(
              controller: _searchCtrl,
              onChanged: _onSearchChanged,
              autofocus: true,
              decoration: InputDecoration(
                hintText: 'Search conversations',
                prefixIcon: Icon(PhosphorIconsRegular.magnifyingGlass,
                    color: Theme.of(context).colorScheme.onSurfaceVariant),
                filled: true,
                fillColor:
                    Theme.of(context).colorScheme.surfaceContainerHighest,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(14),
                  borderSide: BorderSide.none,
                ),
              ),
            ),
            const SizedBox(height: 12),
            if (_error != null)
              Padding(
                padding: const EdgeInsets.all(16),
                child: Text(_error!,
                    style: const TextStyle(color: Colors.redAccent)),
              )
            else if (_loading)
              const Center(
                child: Padding(
                  padding: EdgeInsets.all(24),
                  child: BroSpinner(size: 24),
                ),
              )
            else if (_conversations.isEmpty)
              Padding(
                padding: EdgeInsets.all(24),
                child: Center(
                  child: Text('No conversations available.',
                      style: TextStyle(
                          color:
                              Theme.of(context).colorScheme.onSurfaceVariant)),
                ),
              )
            else
              Flexible(
                child: ListView.separated(
                  shrinkWrap: true,
                  controller: ScrollController(),
                  itemCount: _conversations.length,
                  separatorBuilder: (_, __) => Divider(
                    height: 1,
                    color: Theme.of(context).colorScheme.outline,
                  ),
                  itemBuilder: (context, index) {
                    final conv = _conversations[index];
                    return ListTile(
                      dense: true,
                      leading: Avatar(
                        name: conv.peerInitial,
                        url: conv.isGroup
                            ? Groups.avatarUrl(conv.groupAvatarPath)
                            : conv.peerAvatarUrl,
                        digitalConfig:
                            conv.isGroup ? null : conv.peerAvatarConfig,
                        size: 40,
                      ),
                      title: Text(
                        conv.peerLabel,
                        style: TextStyle(
                            fontSize: 16,
                            color: Theme.of(context).colorScheme.onSurface,
                            fontWeight: FontWeight.w600),
                      ),
                      subtitle: conv.isGroup
                          ? const Text('Private group')
                          : conv.peerUsername != null
                              ? Text('@${conv.peerUsername}',
                                  style: TextStyle(
                                      fontSize: 12,
                                      color: Theme.of(context)
                                          .colorScheme
                                          .onSurfaceVariant))
                              : null,
                      onTap: () => _forwardTo(conv),
                    );
                  },
                ),
              ),
          ],
        ),
      ),
    );
  }
}

// === Chat widgets ===

class _ReactionPickerItem extends StatelessWidget {
  const _ReactionPickerItem({required this.emoji});
  final String emoji;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: () => Navigator.pop(context, emoji),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 100),
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: Theme.of(context).colorScheme.surface,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: Theme.of(context).colorScheme.outline),
        ),
        child: Text(emoji, style: const TextStyle(fontSize: 28)),
      ),
    );
  }
}

class _ReplyPreviewBar extends StatelessWidget {
  const _ReplyPreviewBar({required this.message, required this.onCancel});
  final Message message;
  final VoidCallback onCancel;

  String get _previewText => messagePreviewText(
        message.content,
        format: message.contentFormat,
        forwarded: message.forwardFromId != null,
      );

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        decoration: BoxDecoration(
          color: Theme.of(context).colorScheme.primary.withValues(alpha: 0.08),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
              color:
                  Theme.of(context).colorScheme.primary.withValues(alpha: 0.3)),
        ),
        child: Row(
          children: [
            Icon(PhosphorIconsRegular.arrowCounterClockwise,
                size: 16, color: Theme.of(context).colorScheme.primary),
            const SizedBox(width: 8),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Reply to',
                    style: TextStyle(
                        color: Theme.of(context).colorScheme.primary,
                        fontSize: 11),
                  ),
                  Text(
                    _previewText,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                        color: Theme.of(context)
                            .colorScheme
                            .onSurface
                            .withValues(alpha: 0.7),
                        fontSize: 13),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 4),
            IconButton(
              icon: Icon(PhosphorIconsRegular.x,
                  size: 18,
                  color: Theme.of(context).colorScheme.onSurfaceVariant),
              onPressed: onCancel,
              padding: EdgeInsets.zero,
              constraints: const BoxConstraints(),
            ),
          ],
        ),
      ),
    );
  }
}

/// Reply preview shown inside a message bubble when the message is a reply.

class _ReplyPreviewInline extends StatelessWidget {
  const _ReplyPreviewInline({required this.msg, required this.mine});
  final Message msg;
  final bool mine;

  String get _previewText => messagePreviewText(
        msg.content,
        format: msg.contentFormat,
        forwarded: msg.forwardFromId != null,
      );

  @override
  Widget build(BuildContext context) {
    final textColor = mine
        ? Theme.of(context).colorScheme.onPrimary.withValues(alpha: 0.6)
        : Theme.of(context).colorScheme.onSurfaceVariant;
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(PhosphorIconsRegular.arrowCounterClockwise, size: 12, color: textColor),
              const SizedBox(width: 4),
              Text(
                'Reply to${msg.senderId == (Supa.currentUser?.id ?? '') ? ' you' : ''}',
                style: TextStyle(fontSize: 11, color: textColor),
              ),
            ],
          ),
          const SizedBox(height: 2),
          Container(
            constraints: const BoxConstraints(maxWidth: 250),
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
            decoration: BoxDecoration(
              color: textColor.withValues(alpha: 0.08),
              borderRadius: BorderRadius.circular(6),
              border: Border.all(color: textColor.withValues(alpha: 0.15)),
            ),
            child: Text(
              _previewText,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 12, color: textColor),
            ),
          ),
        ],
      ),
    );
  }
}

/// Emoji picker grid with categorized emojis.

class _EmojiPicker extends StatelessWidget {
  const _EmojiPicker({required this.onEmojiSelected});
  final ValueChanged<String> onEmojiSelected;

  static const _emojis = {
    'Smileys': [
      '😀',
      '😃',
      '😄',
      '😁',
      '😆',
      '😅',
      '🤣',
      '😂',
      '🙂',
      '🙃',
      '😉',
      '😊',
      '😇',
      '🥰',
      '😍',
      '🤩',
      '😘',
      '😗',
      '😚',
      '😙',
      '😋',
      '😛',
      '😜',
      '🤪',
      '😝',
      '🤑',
      '🤗',
      '🤭',
      '🤫',
      '🤔',
      '🤐',
      '🤨',
      '😐',
      '😑',
      '😶',
      '😏',
      '😒',
      '🙄',
      '😬',
      '🤥',
      '😌',
      '😔',
      '😪',
      '🤤',
      '😴',
      '😷',
      '🤒',
      '🤕',
      '🤢',
      '🤮',
      '🤧',
      '🥵',
      '🥶',
      '🥴',
      '😵',
      '🤯',
      '🤠',
      '🥳',
      '🥸',
      '😎',
      '🤓',
      '🧐',
      '😕',
      '😟',
      '🙁',
      '😮',
      '😯',
      '😲',
      '😳',
      '🥺',
      '😦',
      '😧',
      '😨',
      '😰',
      '😥',
      '😢',
      '😭',
      '😱',
      '😖',
      '😣',
      '😞',
      '😓',
      '😩',
      '😫',
      '🥱',
      '😤',
      '😡',
      '😠',
      '🤬',
      '😈',
      '👿',
      '💀',
      '☠️',
      '💩',
      '🤡',
      '👹',
      '👺',
      '👻',
      '👽',
      '👾',
      '🤖',
    ],
    'Gestures': [
      '👋',
      '🤚',
      '🖐️',
      '✋',
      '🖖',
      '👌',
      '🤌',
      '🤏',
      '✌️',
      '🤞',
      '🤟',
      '🤘',
      '🤙',
      '👈',
      '👉',
      '👆',
      '🖕',
      '👇',
      '☝️',
      '👍',
      '👎',
      '✊',
      '👊',
      '🤛',
      '🤜',
      '👏',
      '🙌',
      '👐',
      '🤲',
      '🤝',
      '🙏',
      '✍️',
      '💅',
      '🤳',
      '💪',
    ],
    'Hearts': [
      '❤️',
      '🧡',
      '💛',
      '💚',
      '💙',
      '💜',
      '🖤',
      '🤍',
      '🤎',
      '💔',
      '❣️',
      '💕',
      '💞',
      '💓',
      '💗',
      '💖',
      '💘',
      '💝',
      '💟',
      '♥️',
      '🫶',
    ],
    'Objects': [
      '⚡',
      '🔥',
      '✨',
      '🎉',
      '🎊',
      '🎈',
      '🎁',
      '🏆',
      '🥇',
      '🎯',
      '🚀',
      '💡',
      '📌',
      '🔔',
      '🎵',
      '🎶',
      '🎸',
      '🥁',
      '🎤',
      '🎧',
      '📱',
      '💻',
      '🎮',
      '🕹️',
      '📷',
      '🎬',
      '🎨',
      '🧩',
      '🎲',
      '🃏',
      '♟️',
    ],
    'Nature': [
      '🌈',
      '☀️',
      '🌤️',
      '⛅',
      '🌦️',
      '🌧️',
      '⛈️',
      '🌩️',
      '🌨️',
      '❄️',
      '☃️',
      '⛄',
      '🌬️',
      '💨',
      '🌪️',
      '🌫️',
      '🌊',
      '💧',
      '💦',
      '🌸',
      '💐',
      '🌷',
      '🌹',
      '🌺',
      '🌻',
      '🌼',
      '🌵',
      '🌴',
      '🌳',
      '🌲',
      '🍀',
      '🍁',
      '🍂',
      '🍃',
      '🐶',
      '🐱',
      '🐭',
      '🐹',
      '🐰',
      '🦊',
      '🐻',
      '🐼',
      '🐨',
      '🐯',
      '🦁',
      '🐮',
      '🐷',
      '🐸',
      '🐵',
      '🐔',
      '🐧',
      '🐦',
      '🦆',
      '🦅',
      '🦉',
      '🦋',
      '🐛',
      '🐌',
      '🐞',
      '🐜',
      '🪲',
      '🐢',
      '🐍',
      '🐙',
      '🦑',
      '🐬',
      '🐳',
      '🐋',
      '🦈',
      '🐊',
    ],
    'Food': [
      '🍕',
      '🍔',
      '🍟',
      '🌭',
      '🥪',
      '🌮',
      '🌯',
      '🥙',
      '🍜',
      '🍝',
      '🍣',
      '🍱',
      '🍛',
      '🍤',
      '🍙',
      '🍚',
      '🍳',
      '🥘',
      '🍲',
      '🥗',
      '🍿',
      '🧂',
      '🥫',
      '🍞',
      '🥐',
      '🥖',
      '🥨',
      '🧀',
      '🥚',
      '🥓',
      '🥩',
      '🍗',
      '🍖',
      '🦴',
      '🌽',
      '🥕',
      '🥦',
      '🍆',
      '🥔',
      '🍠',
      '🌰',
      '🥜',
      '🍯',
      '🍎',
      '🍏',
      '🍐',
      '🍊',
      '🍋',
      '🍌',
      '🍉',
      '🍇',
      '🍓',
      '🫐',
      '🍈',
      '🍒',
      '🍑',
      '🥭',
      '🍍',
      '🥥',
      '🥝',
      '🍅',
      '🍄',
      '🥜',
      '🌶️',
      '🍺',
      '🍻',
      '🥂',
      '🍷',
      '🥃',
      '🍸',
      '🍹',
      '🧃',
      '🥤',
      '🧋',
      '☕',
      '🍵',
      '🫖',
      '🍶',
      '🧊',
      '🍰',
      '🎂',
      '🧁',
      '🥧',
      '🍩',
      '🍪',
      '🍫',
      '🍬',
      '🍭',
      '🍮',
      '🍯',
    ],
    'Travel': [
      '🚗',
      '🚕',
      '🚙',
      '🚌',
      '🚎',
      '🏎️',
      '🚓',
      '🚑',
      '🚒',
      '🚐',
      '🛻',
      '🚚',
      '🚛',
      '🚜',
      '🏍️',
      '🛵',
      '🚲',
      '🛴',
      '🛹',
      '🚁',
      '✈️',
      '🛩️',
      '🚀',
      '🛸',
      '🚢',
      '⛵',
      '🚤',
      '🗼',
      '🏰',
      '🏯',
      '🏟️',
      '🎡',
      '🎢',
      '🎠',
      '⛲',
      '🗽',
      '🌅',
      '🌄',
      '🌠',
      '🎇',
      '🎆',
      '🌉',
      '🌇',
      '🌆',
      '🏙️',
      '🌃',
      '🌌',
      '🌍',
    ],
  };

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.all(12),
      child: Column(
        children: [
          Text('Emoji',
              style: TextStyle(
                  color: Theme.of(context).colorScheme.onSurface,
                  fontSize: 16,
                  fontWeight: FontWeight.w600)),
          const SizedBox(height: 8),
          Expanded(
            child: SingleChildScrollView(
              child: Column(
                children: _emojis.entries.map((entry) {
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Padding(
                        padding: const EdgeInsets.symmetric(
                            vertical: 4, horizontal: 4),
                        child: Text(entry.key,
                            style: TextStyle(
                                color: Theme.of(context)
                                    .colorScheme
                                    .onSurfaceVariant,
                                fontSize: 12,
                                fontWeight: FontWeight.w500)),
                      ),
                      Wrap(
                        spacing: 4,
                        runSpacing: 4,
                        children: entry.value.map((emoji) {
                          return InkWell(
                            onTap: () => onEmojiSelected(emoji),
                            borderRadius: BorderRadius.circular(8),
                            child: Container(
                              width: 40,
                              height: 40,
                              alignment: Alignment.center,
                              child: Text(emoji,
                                  style: const TextStyle(fontSize: 24)),
                            ),
                          );
                        }).toList(),
                      ),
                    ],
                  );
                }).toList(),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// GIF picker using the Giphy API (trending + search).

class _GifPicker extends StatefulWidget {
  const _GifPicker({required this.apiKey, required this.onGifSelected});
  final String apiKey;
  final ValueChanged<String> onGifSelected;

  @override
  State<_GifPicker> createState() => _GifPickerState();
}

class _GifPickerState extends State<_GifPicker> {
  final _search = TextEditingController();
  List<Map<String, dynamic>> _gifs = [];
  bool _loading = false;

  @override
  void initState() {
    super.initState();
    _loadTrending();
  }

  Future<void> _loadTrending() async {
    setState(() => _loading = true);
    try {
      final gifs = await _fetchGifs('trending');
      if (mounted) setState(() => _gifs = gifs);
    } catch (_) {
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _searchGifs() async {
    final query = _search.text.trim();
    if (query.isEmpty) {
      _loadTrending();
      return;
    }
    setState(() => _loading = true);
    try {
      final gifs = await _fetchGifs('search', query: query);
      if (mounted) setState(() => _gifs = gifs);
    } catch (_) {
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<List<Map<String, dynamic>>> _fetchGifs(
    String type, {
    String? query,
  }) async {
    if (widget.apiKey.isEmpty) {
      throw Exception('GIF search is not configured.');
    }
    final uri = switch (type) {
      'trending' => Uri.https('api.giphy.com', '/v1/gifs/trending', {
          'api_key': widget.apiKey,
          'limit': '20',
          'rating': 'g',
        }),
      'search' => Uri.https('api.giphy.com', '/v1/gifs/search', {
          'api_key': widget.apiKey,
          'q': query!,
          'limit': '20',
          'rating': 'g',
        }),
      _ => throw Exception('Unknown type'),
    };
    final response = await http.get(uri);
    if (response.statusCode != 200) throw Exception('API error');
    final data = jsonDecode(response.body) as Map<String, dynamic>;
    final results = data['data'] as List<dynamic>? ?? [];
    return results
        .whereType<Map<String, dynamic>>()
        .where((g) {
          final images = g['images'] as Map<String, dynamic>?;
          return images?['fixed_height']?['url'] != null;
        })
        .map((g) => {
              'url': (g['images']['fixed_height'] as Map)['url'] as String,
              'preview': (g['images']['fixed_height_downsampled'] as Map)['url']
                  as String?,
              'title': g['title'] as String? ?? '',
            })
        .toList();
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.all(12),
      child: Column(
        children: [
          Text('GIF',
              style: TextStyle(
                  color: Theme.of(context).colorScheme.onSurface,
                  fontSize: 16,
                  fontWeight: FontWeight.w600)),
          const SizedBox(height: 8),
          TextField(
            controller: _search,
            decoration: InputDecoration(
              hintText: 'Search GIFs...',
              hintStyle: TextStyle(
                  color: Theme.of(context).colorScheme.onSurfaceVariant),
              prefixIcon: Icon(PhosphorIconsRegular.magnifyingGlass,
                  color: Theme.of(context).colorScheme.onSurfaceVariant),
              suffixIcon: _search.text.isNotEmpty
                  ? IconButton(
                      icon: Icon(PhosphorIconsRegular.x,
                          color:
                              Theme.of(context).colorScheme.onSurfaceVariant),
                      onPressed: () {
                        _search.clear();
                        _loadTrending();
                      },
                    )
                  : null,
              border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                  borderSide:
                      BorderSide(color: Theme.of(context).colorScheme.outline)),
              enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                  borderSide:
                      BorderSide(color: Theme.of(context).colorScheme.outline)),
              focusedBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                  borderSide:
                      BorderSide(color: Theme.of(context).colorScheme.primary)),
              contentPadding:
                  const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            ),
            style: TextStyle(color: Theme.of(context).colorScheme.onSurface),
            onSubmitted: (_) => _searchGifs(),
          ),
          const SizedBox(height: 8),
          Expanded(
            child: _loading
                ? const Center(child: CircularProgressIndicator())
                : _gifs.isEmpty
                    ? Center(
                        child: Text('No GIFs found',
                            style: TextStyle(
                                color: Theme.of(context)
                                    .colorScheme
                                    .onSurfaceVariant)))
                    : GridView.builder(
                        gridDelegate:
                            const SliverGridDelegateWithFixedCrossAxisCount(
                          crossAxisCount: 2,
                          crossAxisSpacing: 8,
                          mainAxisSpacing: 8,
                        ),
                        itemCount: _gifs.length,
                        itemBuilder: (context, index) {
                          final gif = _gifs[index];
                          final url = gif['preview'] ?? gif['url'];
                          return InkWell(
                            onTap: () =>
                                widget.onGifSelected(gif['url'] as String),
                            child: ClipRRect(
                              borderRadius: BorderRadius.circular(8),
                              child: CachedImage(
                                url: url.toString(),
                                fit: BoxFit.cover,
                                memCacheWidth: 240,
                                errorWidget: Container(
                                  color: Theme.of(context)
                                      .colorScheme
                                      .surfaceContainerHighest,
                                  child: Icon(PhosphorIconsRegular.imageBroken,
                                      color: Theme.of(context)
                                          .colorScheme
                                          .onSurfaceVariant),
                                ),
                              ),
                            ),
                          );
                        },
                      ),
          ),
        ],
      ),
    );
  }
}

/// Sticker picker with built-in sticker packs.

class _StickerPicker extends StatelessWidget {
  const _StickerPicker({required this.onStickerSelected});
  final ValueChanged<String> onStickerSelected;

  static const _stickerPacks = {
    'Faces': [
      '😂',
      '🤣',
      '😍',
      '🥰',
      '😎',
      '🤩',
      '😇',
      '🥳',
      '😴',
      '🤯',
      '😱',
      '🤮',
      '💀',
      '👻',
      '🤡',
      '👽',
      '🤖',
      '😈',
      '👿',
      '🙃',
      '😏',
      '🤔',
      '🤫',
      '🤭',
    ],
    'Hands': [
      '👍',
      '👎',
      '👏',
      '🙌',
      '👐',
      '🤝',
      '🙏',
      '✌️',
      '🤞',
      '🤟',
      '🤘',
      '👌',
      '🤏',
      '✋',
      '🖖',
      '👋',
      '💪',
      '🦾',
      '🖕',
      '👊',
      '🤛',
      '🤜',
    ],
    'Love': [
      '❤️',
      '🧡',
      '💛',
      '💚',
      '💙',
      '💜',
      '🖤',
      '🤍',
      '🤎',
      '💔',
      '💕',
      '💞',
      '💓',
      '💗',
      '💖',
      '💘',
      '💝',
      '💟',
      '🫶',
      '😘',
      '😍',
      '🥰',
      '😻',
      '💑',
      '💏',
      '👩‍❤️‍👨',
      '👨‍❤️‍👨',
      '👩‍❤️‍👩',
    ],
    'Animals': [
      '🐶',
      '🐱',
      '🐭',
      '🐹',
      '🐰',
      '🦊',
      '🐻',
      '🐼',
      '🐨',
      '🐯',
      '🦁',
      '🐮',
      '🐷',
      '🐸',
      '🐵',
      '🐔',
      '🐧',
      '🐦',
      '🦆',
      '🦅',
      '🦉',
      '🦇',
      '🐛',
      '🦋',
      '🐌',
      '🐞',
      '🐜',
      '🪲',
      '🐢',
      '🐍',
      '🦎',
      '🐙',
      '🦑',
      '🐬',
      '🐳',
      '🐋',
      '🦈',
      '🐊',
      '🐅',
      '🐆',
      '🦓',
      '🦍',
      '🦧',
      '🐘',
      '🦛',
      '🦏',
      '🐪',
      '🐫',
      '🦒',
      '🦘',
      '🦬',
      '🐃',
      '🐂',
      '🐄',
      '🐎',
      '🐖',
      '🐏',
      '🐑',
      '🦙',
      '🐐',
      '🦌',
      '🐕',
      '🐩',
      '🦮',
      '🐕‍🦺',
      '🐈',
      '🐈‍⬛',
      '🐓',
      '🦃',
      '🦤',
      '🦚',
      '🦜',
      '🦢',
      '🦩',
      '🕊️',
      '🐇',
      '🦝',
      '🦨',
      '🦡',
      '🦫',
      '🦦',
      '🦥',
      '🐁',
      '🐀',
      '🐿️',
      '🦔',
    ],
    'Activities': [
      '⚽',
      '🏀',
      '🏈',
      '⚾',
      '🥎',
      '🎾',
      '🏐',
      '🏉',
      '🥏',
      '🎱',
      '🪀',
      '🏓',
      '🏸',
      '🏒',
      '🏑',
      '🥍',
      '🏏',
      '🪃',
      '🥅',
      '⛳',
      '🪁',
      '🏹',
      '🎣',
      '🤿',
      '🥊',
      '🥋',
      '🎽',
      '🛹',
      '🛼',
      '🛷',
      '⛸️',
      '🥌',
      '🎿',
      '⛷️',
      '🏂',
      '🪂',
      '🏋️',
      '🤸',
      '⛹️',
      '🤺',
      '🏇',
      '🧘',
      '🏄',
      '🏊',
      '🤽',
      '🚣',
      '🧗',
      '🚴',
      '🏆',
      '🥇',
      '🥈',
      '🥉',
      '🏅',
      '🎖️',
      '🏵️',
      '🎗️',
      '🎫',
      '🎟️',
      '🎪',
    ],
    'Travel': [
      '🚗',
      '🚕',
      '🚙',
      '🚌',
      '🏎️',
      '🚓',
      '🚑',
      '🚒',
      '🚐',
      '🚚',
      '🚛',
      '🚜',
      '🏍️',
      '🛵',
      '🚲',
      '🛴',
      '🚁',
      '✈️',
      '🛩️',
      '🚀',
      '🛸',
      '🚢',
      '⛵',
      '🚤',
      '🗼',
      '🏰',
      '🏯',
      '🏟️',
      '🎡',
      '🎢',
      '🎠',
      '⛲',
      '🗽',
      '🌅',
      '🌄',
      '🌠',
      '🎇',
      '🎆',
      '🌉',
      '🌇',
      '🌆',
      '🏙️',
      '🌃',
      '🌌',
      '🌍',
      '🌎',
      '🌏',
      '🗾',
    ],
    'Objects': [
      '⌚',
      '📱',
      '💻',
      '⌨️',
      '🖥️',
      '🖨️',
      '🖱️',
      '🖲️',
      '💽',
      '💾',
      '💿',
      '📀',
      '📼',
      '📷',
      '📸',
      '📹',
      '🎥',
      '📽️',
      '🎞️',
      '📞',
      '☎️',
      '📟',
      '📠',
      '📺',
      '📻',
      '🎙️',
      '🎚️',
      '🎛️',
      '🧭',
      '⏱️',
      '⏲️',
      '⏰',
      '🕰️',
      '⌛',
      '⏳',
      '📡',
      '🔋',
      '🔌',
      '💡',
      '🔦',
      '🕯️',
      '🧯',
      '🗑️',
      '🛢️',
      '💸',
      '💵',
      '💴',
      '💶',
      '💷',
      '💰',
      '💳',
      '💎',
      '⚖️',
      '🧰',
      '🔧',
      '🔨',
      '⚒️',
      '🛠️',
      '⛏️',
      '🪚',
      '🔩',
      '⚙️',
      '🧱',
      '⛓️',
      '🧲',
      '🔗',
      '📧',
      '📨',
      '📩',
      '📤',
      '📥',
      '📦',
      '📫',
      '📪',
      '📬',
      '📭',
      '📮',
      '📯',
      '📜',
      '📃',
      '📄',
      '📑',
      '🧾',
      '📊',
      '📈',
      '📉',
      '📆',
      '📅',
      '🗓️',
      '📇',
      '🗃️',
      '🗳️',
      '🗄️',
      '📋',
      '📁',
      '📂',
      '🗂️',
      '🗞️',
      '📰',
      '📓',
      '📔',
      '📒',
      '📕',
      '📗',
      '📘',
      '📙',
      '📚',
      '📖',
      '🔖',
      '🧷',
      '🔗',
      '📎',
      '🖇️',
      '📐',
      '📏',
      '🧮',
      '📌',
      '📍',
      '✂️',
      '🖊️',
      '🖋️',
      '✒️',
      '🖌️',
      '🖍️',
      '📝',
      '✏️',
      '🔍',
      '🔎',
      '🔏',
      '🔐',
      '🔒',
      '🔓',
    ],
    'Symbols': [
      '❤️',
      '🧡',
      '💛',
      '💚',
      '💙',
      '💜',
      '🖤',
      '🤍',
      '🤎',
      '💔',
      '❣️',
      '💕',
      '💞',
      '💓',
      '💗',
      '💖',
      '💘',
      '💝',
      '☮️',
      '✝️',
      '☪️',
      '🕉️',
      '☸️',
      '✡️',
      '🔯',
      '🕎',
      '☯️',
      '☦️',
      '🛐',
      '⛎',
      '♈',
      '♉',
      '♊',
      '♋',
      '♌',
      '♍',
      '♎',
      '♏',
      '♐',
      '♑',
      '♒',
      '♓',
      '🆔',
      '⚛️',
      '🉑',
      '☢️',
      '☣️',
      '📴',
      '📳',
      '🈶',
      '🈚',
      '🈸',
      '🈺',
      '🈷️',
      '✴️',
      '🆚',
      '💮',
      '🉐',
      '㊙️',
      '㊗️',
      '🈴',
      '🈵',
      '🈹',
      '🈲',
      '🅰️',
      '🅱️',
      '🆎',
      '🆑',
      '🅾️',
      '🆘',
      '❌',
      '⭕',
      '🛑',
      '⛔',
      '📛',
      '🚫',
      '💯',
      '💢',
      '♨️',
      '🚷',
      '🚯',
      '🚳',
      '🚱',
      '🔞',
      '📵',
      '🚭',
      '❗',
      '❕',
      '❓',
      '❔',
      '‼️',
      '⁉️',
      '🔅',
      '🔆',
      '〽️',
      '⚠️',
      '🚸',
      '🔱',
      '⚜️',
      '🔰',
      '♻️',
      '✅',
      '🈯',
      '💹',
      '❇️',
      '✳️',
      '❎',
      '🌐',
      '💠',
      'Ⓜ️',
      '🌀',
      '💤',
      '🏧',
      '🚾',
      '♿',
      '🅿️',
      '🛗',
      '🈳',
      '🈂️',
      '🛂',
      '🛃',
      '🛄',
      '🛅',
      '🚹',
      '🚺',
      '🚼',
      '⚧️',
      '🚻',
      '🚮',
      '🎦',
      '📶',
      '🈁',
      '🔣',
      'ℹ️',
      '🔤',
      '🔡',
      '🔠',
      '🆖',
      '🆗',
      '🆙',
      '🆒',
      '🆕',
      '🆓',
      '0️⃣',
      '1️⃣',
      '2️⃣',
      '3️⃣',
      '4️⃣',
      '5️⃣',
      '6️⃣',
      '7️⃣',
      '8️⃣',
      '9️⃣',
      '🔟',
      '🔢',
      '#️⃣',
      '*️⃣',
      '⏏️',
      '▶️',
      '⏸️',
      '⏯️',
      '⏹️',
      '⏺️',
      '⏭️',
      '⏮️',
      '⏩',
      '⏪',
      '⏫',
      '⏬',
      '◀️',
      '🔼',
      '🔽',
      '➡️',
      '⬅️',
      '⬆️',
      '⬇️',
      '↗️',
      '↘️',
      '↙️',
      '↖️',
      '↕️',
      '↔️',
      '↪️',
      '↩️',
      '⤴️',
      '⤵️',
      '🔀',
      '🔁',
      '🔂',
      '🔄',
      '🔃',
      '➕',
      '➖',
      '➗',
      '✖️',
      '🟰',
      '♾️',
      '💲',
      '💱',
      '™️',
      '©️',
      '®️',
      '〰️',
      '➰',
      '➿',
      '🔚',
      '🔙',
      '🔛',
      '🔝',
      '🔜',
      '✔️',
      '☑️',
      '🔘',
      '🔴',
      '🟠',
      '🟡',
      '🟢',
      '🔵',
      '🟣',
      '🟤',
      '⚫',
      '⚪',
      '🟥',
      '🟧',
      '🟨',
      '🟩',
      '🟦',
      '🟪',
      '🟫',
      '⬛',
      '⬜',
      '◼️',
      '◻️',
      '◾',
      '◽',
      '▪️',
      '▫️',
      '🔶',
      '🔷',
      '🔸',
      '🔹',
      '🔺',
      '🔻',
      '💠',
      '🔲',
      '🔳',
      '⬬',
      '🔈',
      '🔇',
      '🔉',
      '🔊',
      '🔔',
      '🔕',
      '📣',
      '📢',
      '♠️',
      '♣️',
      '♥️',
      '♦️',
      '🃏',
      '🎴',
      '🀄',
      '🕐',
      '🕑',
      '🕒',
      '🕓',
      '🕔',
      '🕕',
      '🕖',
      '🕗',
      '🕘',
      '🕙',
      '🕚',
      '🕛',
      '🕜',
      '🕝',
      '🕞',
      '🕟',
      '🕠',
      '🕡',
      '🕢',
      '🕣',
      '🕤',
      '🕥',
      '🕦',
      '🕧',
    ],
  };

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.all(12),
      child: Column(
        children: [
          Text('Stickers',
              style: TextStyle(
                  color: Theme.of(context).colorScheme.onSurface,
                  fontSize: 16,
                  fontWeight: FontWeight.w600)),
          const SizedBox(height: 8),
          Expanded(
            child: SingleChildScrollView(
              child: Column(
                children: _stickerPacks.entries.map((entry) {
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Padding(
                        padding: const EdgeInsets.symmetric(
                            vertical: 4, horizontal: 4),
                        child: Text(entry.key,
                            style: TextStyle(
                                color: Theme.of(context)
                                    .colorScheme
                                    .onSurfaceVariant,
                                fontSize: 12,
                                fontWeight: FontWeight.w500)),
                      ),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: entry.value.map((sticker) {
                          return InkWell(
                            onTap: () => onStickerSelected(sticker),
                            borderRadius: BorderRadius.circular(12),
                            child: Container(
                              width: 56,
                              height: 56,
                              alignment: Alignment.center,
                              decoration: BoxDecoration(
                                color: Theme.of(context)
                                    .colorScheme
                                    .surfaceContainerHighest,
                                borderRadius: BorderRadius.circular(12),
                              ),
                              child: Text(sticker,
                                  style: const TextStyle(fontSize: 32)),
                            ),
                          );
                        }).toList(),
                      ),
                    ],
                  );
                }).toList(),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _PinnedMessagesBanner extends StatelessWidget {
  const _PinnedMessagesBanner({
    super.key,
    required this.pinnedMessages,
    required this.currentIndex,
    required this.onTap,
    required this.onLongPress,
    required this.onDismiss,
  });

  final List<Message> pinnedMessages;
  final int currentIndex;
  final VoidCallback onTap;
  final VoidCallback onLongPress;
  final VoidCallback onDismiss;

  @override
  Widget build(BuildContext context) {
    if (pinnedMessages.isEmpty) return const SizedBox.shrink();

    final count = pinnedMessages.length;
    // Show the message at currentIndex (clamped for safety).
    final msg = pinnedMessages[currentIndex.clamp(0, count - 1)];
    final preview = messagePreviewText(
      msg.content,
      format: msg.contentFormat,
      forwarded: msg.forwardFromId != null,
    );

    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        onLongPress: count > 1 ? onLongPress : null,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 200),
          decoration: BoxDecoration(
            color: Theme.of(context).colorScheme.surface,
            border: Border(
              bottom: BorderSide(
                  color: Theme.of(context)
                      .colorScheme
                      .outline
                      .withValues(alpha: 0.6)),
              left: BorderSide(
                  color: Theme.of(context).colorScheme.primary, width: 3),
            ),
          ),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
          child: Row(
            children: [
              // Pin icon
              Icon(PhosphorIconsFill.pushPin,
                  size: 15, color: Theme.of(context).colorScheme.primary),
              const SizedBox(width: 10),
              // Message preview
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    // "Pinned message" label + counter
                    Row(
                      children: [
                        Text(
                          'Pinned message',
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                            color: Theme.of(context).colorScheme.primary,
                            letterSpacing: 0.3,
                          ),
                        ),
                        if (count > 1) ...[
                          const SizedBox(width: 6),
                          Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 5, vertical: 1),
                            decoration: BoxDecoration(
                              color: Theme.of(context)
                                  .colorScheme
                                  .primary
                                  .withValues(alpha: 0.15),
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: Text(
                              '${currentIndex + 1} / $count',
                              style: TextStyle(
                                fontSize: 10,
                                fontWeight: FontWeight.w600,
                                color: Theme.of(context).colorScheme.primary,
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                    const SizedBox(height: 2),
                    Text(
                      preview,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 13,
                        color: Theme.of(context)
                            .colorScheme
                            .onSurface
                            .withValues(alpha: 0.85),
                        height: 1.3,
                      ),
                    ),
                  ],
                ),
              ),
              // Dismiss button
              GestureDetector(
                onTap: onDismiss,
                behavior: HitTestBehavior.opaque,
                child: Padding(
                  padding: const EdgeInsets.only(left: 8),
                  child: Icon(PhosphorIconsRegular.x,
                      size: 16,
                      color: Theme.of(context)
                          .colorScheme
                          .onSurfaceVariant
                          .withValues(alpha: 0.7)),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Bottom sheet listing all pinned messages with tap-to-scroll and unpin.
void _showPinnedMessagesSheet(
  BuildContext context,
  List<Message> pinnedMessages,
  void Function(int index, int total) onScrollTo,
  Future<void> Function(Message msg) onUnpin,
) {
  showModalBottomSheet(
    context: context,
    backgroundColor: Theme.of(context).colorScheme.surface,
    isScrollControlled: true,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
    ),
    builder: (sheetCtx) => _PinnedMessagesSheet(
      pinnedMessages: pinnedMessages,
      onScrollTo: onScrollTo,
      onUnpin: onUnpin,
    ),
  );
}

class _PinnedMessagesSheet extends StatefulWidget {
  const _PinnedMessagesSheet({
    required this.pinnedMessages,
    required this.onScrollTo,
    required this.onUnpin,
  });

  final List<Message> pinnedMessages;
  final void Function(int index, int total) onScrollTo;
  final Future<void> Function(Message msg) onUnpin;

  @override
  State<_PinnedMessagesSheet> createState() => _PinnedMessagesSheetState();
}

class _PinnedMessagesSheetState extends State<_PinnedMessagesSheet> {
  // Track local unpin in-progress to show loading feedback.
  final _unpinning = <String>{};

  @override
  Widget build(BuildContext context) {
    final msgs = widget.pinnedMessages;
    return SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          // Handle
          Center(
            child: Container(
              margin: const EdgeInsets.only(top: 12, bottom: 8),
              width: 36,
              height: 4,
              decoration: BoxDecoration(
                color: Theme.of(context).colorScheme.outline,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 4, 20, 12),
            child: Row(
              children: [
                Icon(PhosphorIconsFill.pushPin,
                    size: 18, color: Theme.of(context).colorScheme.primary),
                const SizedBox(width: 8),
                Text(
                  'Pinned messages',
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                    color: Theme.of(context).colorScheme.onSurface,
                  ),
                ),
                const Spacer(),
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(
                    color: Theme.of(context)
                        .colorScheme
                        .primary
                        .withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Text(
                    '${msgs.length} / 5',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: Theme.of(context).colorScheme.primary,
                    ),
                  ),
                ),
              ],
            ),
          ),
          Divider(height: 1, color: Theme.of(context).colorScheme.outline),
          // Message list – show most recent first
          ConstrainedBox(
            constraints: const BoxConstraints(maxHeight: 360),
            child: ListView.separated(
              shrinkWrap: true,
              padding: const EdgeInsets.symmetric(vertical: 4),
              itemCount: msgs.length,
              separatorBuilder: (_, __) => Divider(
                  height: 1, color: Theme.of(context).colorScheme.outline),
              itemBuilder: (_, i) {
                final msg = msgs[i];
                final isUnpinning = _unpinning.contains(msg.id);
                return ListTile(
                  contentPadding:
                      const EdgeInsets.symmetric(horizontal: 20, vertical: 4),
                  leading: Container(
                    width: 36,
                    height: 36,
                    decoration: BoxDecoration(
                      color: Theme.of(context)
                          .colorScheme
                          .primary
                          .withValues(alpha: 0.12),
                      shape: BoxShape.circle,
                    ),
                    child: Center(
                      child: Text(
                        '${i + 1}',
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                          color: Theme.of(context).colorScheme.primary,
                        ),
                      ),
                    ),
                  ),
                  title: Text(
                    messagePreviewText(
                      msg.content,
                      format: msg.contentFormat,
                      forwarded: msg.forwardFromId != null,
                    ),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                        fontSize: 14,
                        color: Theme.of(context).colorScheme.onSurface),
                  ),
                  subtitle: Text(
                    _fmtBannerTime(msg.pinnedAt ?? msg.createdAt),
                    style: TextStyle(
                        fontSize: 11,
                        color: Theme.of(context).colorScheme.onSurfaceVariant),
                  ),
                  trailing: isUnpinning
                      ? BroSpinner(
                          size: 18,
                          color: Theme.of(context).colorScheme.onSurfaceVariant)
                      : IconButton(
                          icon: Icon(PhosphorIconsRegular.pushPin,
                              size: 18,
                              color: Theme.of(context)
                                  .colorScheme
                                  .onSurfaceVariant),
                          tooltip: 'Unpin',
                          onPressed: () async {
                            setState(() => _unpinning.add(msg.id));
                            try {
                              await widget.onUnpin(msg);
                            } finally {
                              if (mounted) {
                                setState(() => _unpinning.remove(msg.id));
                              }
                            }
                          },
                        ),
                  onTap: () {
                    Navigator.pop(context);
                    widget.onScrollTo(i, msgs.length);
                  },
                );
              },
            ),
          ),
          const SizedBox(height: 8),
        ],
      ),
    );
  }

  static String _fmtBannerTime(DateTime t) {
    final now = DateTime.now();
    final diff = now.difference(t);
    if (diff.inDays == 0) {
      final h = t.hour == 0 ? 12 : (t.hour > 12 ? t.hour - 12 : t.hour);
      final m = t.minute.toString().padLeft(2, '0');
      final ap = t.hour >= 12 ? 'PM' : 'AM';
      return 'Pinned today at $h:$m $ap';
    }
    if (diff.inDays == 1) return 'Pinned yesterday';
    if (diff.inDays < 7) return 'Pinned ${diff.inDays} days ago';
    return 'Pinned ${t.day}/${t.month}/${t.year}';
  }
}
