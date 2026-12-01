import 'dart:async';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../models/ai_chat.dart';
import '../../services/ai_chat_service.dart';
import '../../theme/app_colors.dart' as app_colors;
import '../../theme/app_text.dart';
import '../../widgets/responsive_app_shell.dart';
import 'ai_chat_controller.dart';

class AiChatScreen extends StatefulWidget {
  const AiChatScreen({super.key, this.service});

  final AiChatService? service;

  @override
  State<AiChatScreen> createState() => _AiChatScreenState();
}

class _AiChatScreenState extends State<AiChatScreen> {
  late final AiChatController _controller;
  final _messageController = TextEditingController();
  final _messageFocus = FocusNode();
  final _scrollController = ScrollController();

  @override
  void initState() {
    super.initState();
    _controller = AiChatController(
      service: widget.service ?? AiChatService(),
    );
  }

  @override
  void dispose() {
    _controller.dispose();
    _messageController.dispose();
    _messageFocus.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    final sent = await _controller.sendTurn(_messageController.text);
    if (!mounted || !sent) return;
    _messageController.clear();
    _messageFocus.requestFocus();
    _scrollToEnd();
  }

  void _scrollToEnd() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scrollController.hasClients) {
        _scrollController.animateTo(
          _scrollController.position.maxScrollExtent,
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOut,
        );
      }
    });
  }

  void _startNewConversation() {
    _controller.startNewConversation();
    if (_scrollController.hasClients) _scrollController.jumpTo(0);
    _messageController.clear();
  }

  void _openHistory() {
    unawaited(_controller.loadSavedConversations());
    showModalBottomSheet<void>(
      context: context,
      useSafeArea: true,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (context) => _SavedConversationsSheet(
        controller: _controller,
        onOpen: (conversation) async {
          await _controller.openSavedConversation(conversation.id);
          if (context.mounted && _controller.historyError == null) {
            Navigator.of(context).pop();
            _messageController.clear();
            if (_scrollController.hasClients) _scrollController.jumpTo(0);
          }
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final actions = [
      IconButton(
        tooltip: 'Saved conversations',
        onPressed: _controller.isSending ? null : _openHistory,
        icon: const Icon(Icons.history),
      ),
      IconButton(
        tooltip: 'Start a new chat',
        onPressed: _controller.isSending ? null : _startNewConversation,
        icon: const Icon(Icons.add_comment_outlined),
      ),
    ];

    return ResponsiveAppShell(
      title: 'Bestie',
      subtitle: 'BRO’s AI companion',
      navIndex: 0,
      actions: actions,
      body: AnimatedBuilder(
        animation: _controller,
        builder: (context, _) => Column(
          children: [
            _SaveHistoryChoice(controller: _controller),
            if (_controller.limits case final limits?)
              _QuotaSummary(limits: limits),
            if (_controller.error case final error?)
              _ChatErrorBanner(
                message: error,
                isLimit: _controller.errorIsLimit,
              ),
            Expanded(child: _buildMessages()),
            _Composer(
              controller: _messageController,
              focusNode: _messageFocus,
              isSending: _controller.isSending,
              onSend: _send,
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildMessages() {
    if (_controller.isLoadingHistory) {
      return const Center(child: CircularProgressIndicator());
    }
    final messages = _controller.messages;
    if (messages.isEmpty && _controller.pendingText == null) {
      return const _WelcomePanel();
    }

    final itemCount =
        messages.length + (_controller.pendingText == null ? 0 : 1);
    return ListView.builder(
      key: const Key('bestie-message-list'),
      controller: _scrollController,
      padding: const EdgeInsets.symmetric(vertical: 20),
      itemCount: itemCount,
      itemBuilder: (context, index) {
        if (index >= messages.length) {
          return _PendingBubble(text: _controller.pendingText!);
        }
        return _MessageBubble(message: messages[index]);
      },
    );
  }
}

class _SaveHistoryChoice extends StatelessWidget {
  const _SaveHistoryChoice({required this.controller});

  final AiChatController controller;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.fromLTRB(12, 12, 12, 0),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
      decoration: BoxDecoration(
        color: app_colors.P.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: app_colors.P.border),
      ),
      child: Row(
        children: [
          Icon(
            controller.saveHistory ? Icons.bookmark : Icons.bookmark_border,
            color: app_colors.P.primary,
            size: 20,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  controller.isSavedConversation
                      ? 'Saved conversation'
                      : 'Save this conversation',
                  style: const TextStyle(
                    color: app_colors.P.text,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                Text(
                  controller.saveHistory
                      ? controller.isSavedConversation
                          ? 'Only you can view or delete this history.'
                          : 'This and earlier messages save after the next reply.'
                      : 'Off by default. Messages are not stored after this session.',
                  style: AppText.caption,
                ),
              ],
            ),
          ),
          Switch.adaptive(
            key: const Key('bestie-save-history-switch'),
            value: controller.saveHistory,
            onChanged: controller.canChangeSaveHistory
                ? controller.setSaveHistory
                : null,
          ),
        ],
      ),
    );
  }
}

class _QuotaSummary extends StatelessWidget {
  const _QuotaSummary({required this.limits});

  final AiQuotaSnapshot limits;

  @override
  Widget build(BuildContext context) {
    final text = '${limits.rateRemaining} this minute  ·  '
        '${limits.conversationRemaining} this chat  ·  '
        '${limits.dailyRemaining} today';
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
      child: Align(
        alignment: Alignment.centerLeft,
        child: Semantics(
          label: 'Remaining chat turns: $text',
          child: Text(text, style: AppText.caption),
        ),
      ),
    );
  }
}

class _ChatErrorBanner extends StatelessWidget {
  const _ChatErrorBanner({required this.message, required this.isLimit});

  final String message;
  final bool isLimit;

  @override
  Widget build(BuildContext context) {
    final color = isLimit ? const Color(0xFFFFC857) : const Color(0xFFFF8D8D);
    return Semantics(
      liveRegion: true,
      child: Container(
        width: double.infinity,
        margin: const EdgeInsets.fromLTRB(12, 12, 12, 0),
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.1),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: color.withValues(alpha: 0.35)),
        ),
        child: Text(message, style: TextStyle(color: color)),
      ),
    );
  }
}

class _WelcomePanel extends StatelessWidget {
  const _WelcomePanel();

  @override
  Widget build(BuildContext context) {
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 480),
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 62,
                height: 62,
                decoration: BoxDecoration(
                  color: app_colors.P.primary.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(22),
                ),
                child: const Icon(
                  Icons.auto_awesome,
                  color: app_colors.P.primary,
                  size: 30,
                ),
              ),
              const SizedBox(height: 20),
              Text('Meet Bestie', style: AppText.heroTitle),
              const SizedBox(height: 10),
              const Text(
                'Ask a question, explore an idea, or get help thinking something through. Bestie cannot access your BRO account or take actions.',
                textAlign: TextAlign.center,
                style: AppText.body,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _MessageBubble extends StatelessWidget {
  const _MessageBubble({required this.message});

  final AiChatMessage message;

  @override
  Widget build(BuildContext context) {
    final isUser = message.role == AiChatRole.user;
    return Align(
      alignment: isUser ? Alignment.centerRight : Alignment.centerLeft,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: MediaQuery.sizeOf(context).width * 0.78,
        ),
        child: Container(
          margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          decoration: BoxDecoration(
            color: isUser ? app_colors.P.primary : app_colors.P.surface,
            borderRadius: BorderRadius.only(
              topLeft: const Radius.circular(18),
              topRight: const Radius.circular(18),
              bottomLeft: Radius.circular(isUser ? 18 : 5),
              bottomRight: Radius.circular(isUser ? 5 : 18),
            ),
            border: isUser ? null : Border.all(color: app_colors.P.border),
          ),
          child: SelectableText(
            message.content,
            style: TextStyle(
              color: isUser ? app_colors.P.darkOnAccent : app_colors.P.text,
              height: 1.45,
              fontSize: 14,
            ),
          ),
        ),
      ),
    );
  }
}

class _PendingBubble extends StatelessWidget {
  const _PendingBubble({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _MessageBubble(
          message: AiChatMessage(role: AiChatRole.user, content: text),
        ),
        const Padding(
          padding: EdgeInsets.fromLTRB(20, 10, 20, 16),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              SizedBox.square(
                dimension: 14,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
              SizedBox(width: 10),
              Text('Bestie is thinking…', style: AppText.caption),
            ],
          ),
        ),
      ],
    );
  }
}

class _Composer extends StatelessWidget {
  const _Composer({
    required this.controller,
    required this.focusNode,
    required this.isSending,
    required this.onSend,
  });

  final TextEditingController controller;
  final FocusNode focusNode;
  final bool isSending;
  final VoidCallback onSend;

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      top: false,
      child: Container(
        margin: const EdgeInsets.fromLTRB(12, 10, 12, 12),
        padding: const EdgeInsets.fromLTRB(16, 8, 8, 8),
        decoration: BoxDecoration(
          color: app_colors.P.surface,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: app_colors.P.border),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Expanded(
              child: TextField(
                key: const Key('bestie-composer'),
                controller: controller,
                focusNode: focusNode,
                enabled: !isSending,
                minLines: 1,
                maxLines: 5,
                textInputAction: TextInputAction.send,
                onSubmitted: (_) => onSend(),
                decoration: const InputDecoration(
                  border: InputBorder.none,
                  hintText: 'Message Bestie…',
                  filled: false,
                  contentPadding: EdgeInsets.symmetric(vertical: 10),
                ),
              ),
            ),
            const SizedBox(width: 8),
            IconButton.filled(
              key: const Key('bestie-send-button'),
              tooltip: 'Send message',
              onPressed: isSending ? null : onSend,
              icon: isSending
                  ? const SizedBox.square(
                      dimension: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.arrow_upward_rounded),
            ),
          ],
        ),
      ),
    );
  }
}

class _SavedConversationsSheet extends StatelessWidget {
  const _SavedConversationsSheet({
    required this.controller,
    required this.onOpen,
  });

  final AiChatController controller;
  final ValueChanged<AiSavedConversation> onOpen;

  @override
  Widget build(BuildContext context) {
    return Container(
      height: MediaQuery.sizeOf(context).height * 0.76,
      decoration: const BoxDecoration(
        color: app_colors.P.surface,
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Center(
                child: Container(
                  width: 36,
                  height: 4,
                  decoration: BoxDecoration(
                    color: app_colors.P.border,
                    borderRadius: BorderRadius.circular(4),
                  ),
                ),
              ),
              const SizedBox(height: 20),
              Row(
                children: [
                  const Expanded(
                    child: Text('Saved conversations',
                        style: AppText.heroTitleCompact),
                  ),
                  IconButton(
                    tooltip: 'Close saved conversations',
                    onPressed: () => Navigator.of(context).pop(),
                    icon: const Icon(Icons.close),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              const Text(
                'Only you can read or delete these conversations.',
                style: AppText.caption,
              ),
              if (controller.historyError case final error?) ...[
                const SizedBox(height: 12),
                Semantics(
                  liveRegion: true,
                  child: Text(error,
                      style: const TextStyle(color: Color(0xFFFF8D8D))),
                ),
              ],
              const SizedBox(height: 12),
              Expanded(
                child: AnimatedBuilder(
                  animation: controller,
                  builder: (context, _) {
                    if (controller.isLoadingSaved) {
                      return const Center(child: CircularProgressIndicator());
                    }
                    if (controller.savedConversations.isEmpty) {
                      return const Center(
                        child: Text('No saved conversations yet.',
                            style: AppText.body),
                      );
                    }
                    return ListView.builder(
                      itemCount: controller.savedConversations.length,
                      itemBuilder: (context, index) {
                        final conversation =
                            controller.savedConversations[index];
                        return Material(
                          color: Colors.transparent,
                          child: ListTile(
                            contentPadding: EdgeInsets.zero,
                            leading: const CircleAvatar(
                              backgroundColor: app_colors.P.surfaceHigh,
                              child: Icon(
                                Icons.auto_awesome_outlined,
                                color: app_colors.P.primary,
                              ),
                            ),
                            title: Text(
                              conversation.title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                            subtitle: Text(
                              DateFormat('MMM d, yyyy · HH:mm')
                                  .format(conversation.updatedAt.toLocal()),
                            ),
                            onTap: () => onOpen(conversation),
                            trailing: IconButton(
                              tooltip: 'Delete saved conversation',
                              onPressed: () =>
                                  _confirmDelete(context, conversation),
                              icon: const Icon(Icons.delete_outline),
                            ),
                          ),
                        );
                      },
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _confirmDelete(
    BuildContext context,
    AiSavedConversation conversation,
  ) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Delete saved conversation?'),
        content: const Text('Its saved messages will be permanently deleted.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (confirmed == true) {
      await controller.deleteSavedConversation(conversation.id);
    }
  }
}
