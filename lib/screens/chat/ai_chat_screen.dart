import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_markdown/flutter_markdown.dart';
import 'package:intl/intl.dart';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../models/ai_chat.dart';
import '../../navigation/app_destinations.dart';
import '../../services/ai_chat_service.dart';
import '../../theme/app_colors.dart' as app_colors;
import '../../theme/app_text.dart';
import '../../widgets/responsive_app_shell.dart';
import 'ai_chat_controller.dart';

/// Minimum tap target size for accessibility (48dp per Material guidelines).
const double _kMinTouchTarget = 48.0;

class AiChatScreen extends StatefulWidget {
  const AiChatScreen({
    super.key,
    this.service,
    this.copyMessage,
    this.shareMessage,
  });

  final AiChatService? service;

  /// Optional action seams used by widget tests and alternate platform hosts.
  final Future<void> Function(String text)? copyMessage;
  final Future<void> Function(String text)? shareMessage;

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
    _loadInitialData();
  }

  Future<void> _loadInitialData() async {
    await Future.wait([
      _controller.loadStarterPrompts(),
      _controller.loadProviderDisclosure(),
      _controller.loadQuota(),
    ]);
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

  void _insertStarterPrompt(String prompt) {
    _messageController.text = prompt;
    _messageController.selection = TextSelection.collapsed(offset: prompt.length);
    _messageFocus.requestFocus();
  }

  void _showProviderDisclosure() {
    showModalBottomSheet<void>(
      context: context,
      useSafeArea: true,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (context) => _ProviderDisclosureSheet(
        disclosure: _controller.providerDisclosure,
      ),
    );
  }

  Future<void> _copyMessage(String text) async {
    if (text.trim().isEmpty) {
      _showMessageActionError('There is no message content to copy.');
      return;
    }
    try {
      await (widget.copyMessage ?? _copyToClipboard)(text);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Copied to clipboard')),
        );
      }
    } catch (_) {
      _showMessageActionError('Could not copy this message. Please try again.');
    }
  }

  Future<void> _copyToClipboard(String text) async {
    await Clipboard.setData(ClipboardData(text: text));
  }

  Future<void> _shareMessage(String text) async {
    if (text.trim().isEmpty) {
      _showMessageActionError('There is no message content to share.');
      return;
    }
    try {
      await (widget.shareMessage ?? _shareWithPlatform)(text);
    } catch (_) {
      _showMessageActionError('Could not open sharing. Please try again.');
    }
  }

  Future<void> _shareWithPlatform(String text) async {
    await SharePlus.instance.share(
      ShareParams(text: text, subject: 'Bestie message'),
    );
  }

  void _showMessageActionError(String message) {
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
    }
  }

  void _showMessageActions(BuildContext context, String text) {
    showModalBottomSheet<void>(
      context: context,
      useSafeArea: true,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (context) => SingleChildScrollView(
        child: Material(
          color: app_colors.P.surface,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
          clipBehavior: Clip.antiAlias,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
            child: Column(
            mainAxisSize: MainAxisSize.min,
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
              const SizedBox(height: 16),
              const Text('Message actions', style: AppText.heroTitleCompact),
              const SizedBox(height: 8),
              Text(
                text.trim().isEmpty
                    ? 'There is no message content to copy or share.'
                    : 'Only this Bestie response will be shared. Review the selected content:',
                style: const TextStyle(color: app_colors.P.muted),
              ),
              if (text.trim().isNotEmpty) ...[
                const SizedBox(height: 8),
                Container(
                  key: const Key('bestie-share-preview'),
                  constraints: const BoxConstraints(maxHeight: 140),
                  width: double.infinity,
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: app_colors.P.surfaceHigh,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: SingleChildScrollView(
                    child: SelectableText(text),
                  ),
                ),
              ],
              const SizedBox(height: 8),
              Material(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    ListTile(
                      key: const Key('bestie-copy-message-action'),
                      contentPadding: EdgeInsets.zero,
                      leading: const Icon(Icons.copy_outlined, color: app_colors.P.primary),
                      title: const Text('Copy message'),
                      enabled: text.trim().isNotEmpty,
                      onTap: text.trim().isEmpty
                          ? null
                          : () {
                              Navigator.of(context).pop();
                              _copyMessage(text);
                            },
                    ),
                    ListTile(
                      key: const Key('bestie-share-message-action'),
                      contentPadding: EdgeInsets.zero,
                      leading: const Icon(Icons.share_outlined, color: app_colors.P.primary),
                      title: const Text('Share message'),
                      enabled: text.trim().isNotEmpty,
                      onTap: text.trim().isEmpty
                          ? null
                          : () {
                              Navigator.of(context).pop();
                              _shareMessage(text);
                            },
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final actions = [
      IconButton(
        key: const Key('bestie-disclosure-button'),
        tooltip: 'AI provider disclosure',
        onPressed: _controller.isSending ? null : _showProviderDisclosure,
        icon: const Icon(Icons.info_outline),
      ),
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
      subtitle: 'BRO\u2019s AI companion',
      navIndex: AppNav.explore,
      actions: actions,
      body: AnimatedBuilder(
        animation: _controller,
        builder: (context, _) => Column(
          children: [
            _SaveHistoryChoice(controller: _controller),
            if (_controller.limits case final limits?)
              _QuotaSummary(
                limits: limits,
                quotaFetchedAt: _controller.quotaFetchedAt,
                nextResetAt: _controller.nextResetAt,
                isAtLimit: _controller.isAtLimit,
                onRefresh: _controller.loadQuota,
                isLoading: _controller.isLoadingQuota,
              ),
            if (_controller.error case final error?)
              _ChatErrorBanner(
                message: error,
                isLimit: _controller.errorIsLimit,
                resetAt: _controller.nextResetAt,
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
      return _WelcomePanel(
        prompts: _controller.starterPrompts,
        isLoadingPrompts: _controller.isLoadingPrompts,
        onPromptTap: _insertStarterPrompt,
      );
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
        return _MessageBubble(
          message: messages[index],
          onShowActions: messages[index].role == AiChatRole.assistant
              ? () => _showMessageActions(context, messages[index].content)
              : null,
        );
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
  const _QuotaSummary({
    required this.limits,
    required this.quotaFetchedAt,
    required this.nextResetAt,
    required this.isAtLimit,
    required this.onRefresh,
    required this.isLoading,
  });

  final AiQuotaSnapshot limits;
  final DateTime? quotaFetchedAt;
  final DateTime? nextResetAt;
  final bool isAtLimit;
  final VoidCallback onRefresh;
  final bool isLoading;

  @override
  Widget build(BuildContext context) {
    final parts = <String>[
      '${limits.rateRemaining} this minute',
      '${limits.conversationRemaining} this chat',
      '${limits.dailyRemaining} today',
    ];
    final text = parts.join('  ·  ');

    final bool isStale = quotaFetchedAt == null ||
        DateTime.now().difference(quotaFetchedAt!).inMinutes > 5;

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
      child: Align(
        alignment: Alignment.centerLeft,
        child: Semantics(
          label: 'Remaining chat turns: $text',
          child: Wrap(
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 8,
            children: [
              Text(text, style: AppText.caption),
              if (isStale)
                Tooltip(
                  message: 'Quota data may be stale. Tap to refresh.',
                  child: TextButton.icon(
                    onPressed: isLoading ? null : onRefresh,
                    icon: isLoading
                        ? const SizedBox(
                            width: 12,
                            height: 12,
                            child: CircularProgressIndicator(strokeWidth: 1.5),
                          )
                        : const Icon(Icons.refresh, size: 14),
                    label: const Text('Refresh', style: TextStyle(fontSize: 11)),
                    style: TextButton.styleFrom(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 2,
                      ),
                      minimumSize: Size.zero,
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    ),
                  ),
                ),
              if (isAtLimit && nextResetAt != null)
                Tooltip(
                  message: 'Access resets at ${DateFormat('HH:mm').format(nextResetAt!.toLocal())}',
                  child: Chip(
                    label: Text(
                      'Resets ${DateFormat('HH:mm').format(nextResetAt!.toLocal())}',
                      style: const TextStyle(fontSize: 11),
                    ),
                    visualDensity: VisualDensity.compact,
                    materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    padding: const EdgeInsets.symmetric(horizontal: 6),
                    backgroundColor: const Color(0xFFFFC857).withValues(alpha: 0.15),
                    side: BorderSide(color: const Color(0xFFFFC857).withValues(alpha: 0.5)),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ChatErrorBanner extends StatelessWidget {
  const _ChatErrorBanner({
    required this.message,
    required this.isLimit,
    this.resetAt,
  });

  final String message;
  final bool isLimit;
  final DateTime? resetAt;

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
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(message, style: TextStyle(color: color)),
            if (isLimit && resetAt != null) ...[
              const SizedBox(height: 6),
              Text(
                'Access resets at ${DateFormat('HH:mm').format(resetAt!.toLocal())}.',
                style: TextStyle(color: color, fontSize: 12),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _WelcomePanel extends StatelessWidget {
  const _WelcomePanel({
    required this.prompts,
    required this.isLoadingPrompts,
    required this.onPromptTap,
  });

  final List<StarterPrompt> prompts;
  final bool isLoadingPrompts;
  final void Function(String) onPromptTap;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 480),
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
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
              if (prompts.isNotEmpty) ...[
                const SizedBox(height: 24),
                Text(
                  'Starter ideas',
                  style: AppText.caption.copyWith(fontWeight: FontWeight.w600),
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  alignment: WrapAlignment.center,
                  children: prompts.map((prompt) {
                    return ActionChip(
                      key: Key('starter-prompt-${prompt.id}'),
                      label: Text(prompt.label),
                      onPressed: () => onPromptTap(prompt.prompt),
                      tooltip: 'Use this prompt',
                      visualDensity: VisualDensity.compact,
                      materialTapTargetSize: MaterialTapTargetSize.padded,
                    );
                  }).toList(),
                ),
              ] else if (isLoadingPrompts) ...[
                const SizedBox(height: 24),
                const Center(
                  child: SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _MessageBubble extends StatelessWidget {
  const _MessageBubble({
    required this.message,
    this.onShowActions,
  });

  final AiChatMessage message;
  final VoidCallback? onShowActions;

  @override
  Widget build(BuildContext context) {
    final isUser = message.role == AiChatRole.user;
    final textScaler = MediaQuery.textScalerOf(context);
    final fontSize = (14.0 * textScaler.scale(1.0)).clamp(12.0, 24.0);

    return Semantics(
      label: isUser
          ? 'Your message: ${message.content}'
          : 'Bestie response: ${message.content}',
      explicitChildNodes: true,
      child: Align(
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
            child: Stack(
              children: [
                if (isUser)
                  SelectableText(
                    message.content,
                    style: TextStyle(
                      color: isUser ? app_colors.P.darkOnAccent : app_colors.P.text,
                      height: 1.45,
                      fontSize: fontSize,
                    ),
                  )
                else
                  Padding(
                    padding: EdgeInsets.only(
                      top: onShowActions == null ? 0 : _kMinTouchTarget,
                    ),
                    child: MarkdownBody(
                      data: message.content,
                      selectable: true,
                      styleSheet: MarkdownStyleSheet(
                        p: TextStyle(
                          color: app_colors.P.text,
                          height: 1.45,
                          fontSize: fontSize,
                        ),
                        code: TextStyle(
                          color: app_colors.P.primary,
                          fontFamily: 'monospace',
                          fontSize: fontSize * 0.9,
                          backgroundColor: app_colors.P.surfaceHigh,
                        ),
                        codeblockDecoration: BoxDecoration(
                          color: app_colors.P.surfaceHigh,
                          borderRadius: BorderRadius.circular(8),
                        ),
                        codeblockPadding: const EdgeInsets.all(12),
                        blockquote: TextStyle(
                          color: app_colors.P.muted,
                          fontStyle: FontStyle.italic,
                        ),
                        a: TextStyle(
                          color: app_colors.P.primary,
                          decoration: TextDecoration.underline,
                        ),
                        h1: TextStyle(
                          color: app_colors.P.text,
                          fontSize: fontSize * 1.5,
                          fontWeight: FontWeight.w700,
                        ),
                        h2: TextStyle(
                          color: app_colors.P.text,
                          fontSize: fontSize * 1.3,
                          fontWeight: FontWeight.w600,
                        ),
                        h3: TextStyle(
                          color: app_colors.P.text,
                          fontSize: fontSize * 1.1,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      onTapLink: (text, href, title) {
                        if (href != null) {
                          launchUrl(Uri.parse(href), mode: LaunchMode.externalApplication);
                        }
                      },
                    ),
                  ),
                if (!isUser && onShowActions != null)
                  Positioned(
                    top: 0,
                    right: 0,
                    child: Semantics(
                      label: 'Message actions for Bestie response',
                      button: true,
                      child: IconButton(
                        icon: const Icon(
                          Icons.more_vert,
                          size: 16,
                          color: Colors.grey,
                        ),
                        onPressed: onShowActions,
                        tooltip: 'Message actions',
                        padding: EdgeInsets.zero,
                        constraints: const BoxConstraints(
                          minWidth: _kMinTouchTarget,
                          minHeight: _kMinTouchTarget,
                        ),
                        visualDensity: VisualDensity.compact,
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

class _SavedConversationsSheet extends StatefulWidget {
  const _SavedConversationsSheet({
    required this.controller,
    required this.onOpen,
  });

  final AiChatController controller;
  final ValueChanged<AiSavedConversation> onOpen;

  @override
  State<_SavedConversationsSheet> createState() =>
      _SavedConversationsSheetState();
}

class _SavedConversationsSheetState extends State<_SavedConversationsSheet> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && widget.controller.historyError != null) {
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final controller = widget.controller;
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
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: const Color(0xFFFF8D8D).withValues(alpha: 0.1),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: const Color(0xFFFF8D8D).withValues(alpha: 0.3),
                    ),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Semantics(
                        liveRegion: true,
                        child: Text(
                          error,
                          style: const TextStyle(color: Color(0xFFFF8D8D)),
                        ),
                      ),
                      const SizedBox(height: 8),
                      FilledButton.tonal(
                        onPressed: controller.isRetryingHistory ||
                                controller.isLoadingSaved
                            ? null
                            : controller.retryLoadSavedConversations,
                        child: controller.isRetryingHistory
                            ? const SizedBox(
                                width: 16,
                                height: 16,
                                child: CircularProgressIndicator(strokeWidth: 2),
                              )
                            : const Text('Retry'),
                      ),
                    ],
                  ),
                ),
              ],
              const SizedBox(height: 12),
              Expanded(
                child: AnimatedBuilder(
                  animation: controller,
                  builder: (context, _) {
                    if (controller.isLoadingSaved &&
                        !controller.isRetryingHistory) {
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
                            onTap: () => widget.onOpen(conversation),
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
      await widget.controller.deleteSavedConversation(conversation.id);
    }
  }
}

class _ProviderDisclosureSheet extends StatelessWidget {
  const _ProviderDisclosureSheet({required this.disclosure});

  final AiProviderDisclosure? disclosure;

  @override
  Widget build(BuildContext context) {
    final disclosureData = disclosure;
    return Container(
      decoration: const BoxDecoration(
        color: app_colors.P.surface,
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
      child: SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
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
            const Text('How your data is handled', style: AppText.heroTitleCompact),
            const SizedBox(height: 12),
            const Text(
              'Bestie has two separate data paths:',
              style: AppText.body,
            ),
            const SizedBox(height: 16),
            _DisclosureCard(
              title: 'BRO conversation history',
              icon: Icons.bookmark_outline,
              children: [
                const Text(
                  'When "Save this conversation" is enabled, your messages are stored in your BRO account. Only you can view or delete this history. It is never shared with other BRO users.',
                  style: AppText.body,
                ),
                const SizedBox(height: 8),
                const Text(
                  'This setting is off by default. You can change it before sending a message.',
                  style: AppText.caption,
                ),
              ],
            ),
            const SizedBox(height: 12),
            _DisclosureCard(
              title: 'External AI provider processing',
              icon: Icons.cloud_outlined,
              children: [
                Text(
                  disclosureData != null
                      ? 'Your messages are sent to ${disclosureData.providerName} to generate responses.'
                      : 'Your messages are sent to the configured external AI provider to generate responses.',
                  style: AppText.body,
                ),
                const SizedBox(height: 8),
                if (disclosureData?.dataProcessingDescription != null)
                  Text(
                    disclosureData!.dataProcessingDescription!,
                    style: AppText.caption,
                  ),
                if (disclosureData?.retentionDescription != null) ...[
                  const SizedBox(height: 8),
                  Text(
                    'Retention: ${disclosureData!.retentionDescription}',
                    style: AppText.caption.copyWith(fontWeight: FontWeight.w500),
                  ),
                ],
                if (disclosureData?.providerPrivacyUrl != null) ...[
                  const SizedBox(height: 12),
                  TextButton(
                    onPressed: () => launchUrl(
                      Uri.parse(disclosureData!.providerPrivacyUrl),
                    ),
                    child: const Text('View provider privacy policy'),
                  ),
                ],
                if (disclosureData?.retentionUrl != null) ...[
                  const SizedBox(height: 8),
                  TextButton(
                    onPressed: () => launchUrl(
                      Uri.parse(disclosureData!.retentionUrl!),
                    ),
                    child: const Text('View provider data retention details'),
                  ),
                ],
                if (disclosureData == null) ...[
                  const SizedBox(height: 8),
                  Text(
                    'Provider details are unavailable. The configured AI provider may retain or process your messages according to its own policies.',
                    style: AppText.caption,
                  ),
                ],
              ],
            ),
            const SizedBox(height: 16),
            const Text(
              'Enabling BRO history does not change how the external provider processes your messages.',
              style: AppText.caption,
            ),
            const SizedBox(height: 24),
            FilledButton(
              onPressed: () => Navigator.of(context).pop(),
              child: const Text('Got it'),
            ),
          ],
        ),
      ),
    );
  }
}

class _DisclosureCard extends StatelessWidget {
  const _DisclosureCard({
    required this.title,
    required this.icon,
    required this.children,
  });

  final String title;
  final IconData icon;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: app_colors.P.surfaceHigh,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: app_colors.P.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, color: app_colors.P.primary, size: 20),
              const SizedBox(width: 10),
              Text(
                title,
                style: const TextStyle(
                  color: app_colors.P.text,
                  fontWeight: FontWeight.w600,
                  fontSize: 16,
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          ...children,
        ],
      ),
    );
  }
}
