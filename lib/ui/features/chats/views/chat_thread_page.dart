import 'dart:async';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../../core/utils/app_error_mapper.dart';
import '../../../../core/utils/app_haptics.dart';
import '../../../../data/repositories/auth_repository.dart';
import '../../../../data/repositories/chat_repository.dart';
import '../../../../data/repositories/profile_repository.dart';
import '../../../../domain/models/app_profile.dart';
import '../../../../domain/models/direct_message.dart';
import '../../../../domain/models/user_presence.dart';
import '../../../core/widgets/frosted_glass.dart';
import '../../../core/widgets/role_badge.dart';
import '../../../core/widgets/user_avatar.dart';

/// Individual 1-to-1 direct message thread with live incoming messages,
/// role badges, presence header, and live "Seen Xm ago" read receipts.
class ChatThreadPage extends StatefulWidget {
  /// Creates a [ChatThreadPage].
  const ChatThreadPage({
    super.key,
    required this.peer,
    required this.chatRepository,
    required this.authRepository,
    this.profileRepository,
    this.initialPresence,
  });

  /// Conversation partner profile.
  final AppProfile peer;

  /// Repository handling direct message CRUD and realtime events.
  final ChatRepository chatRepository;

  /// Repository supplying the active signed-in user ID.
  final AuthRepository authRepository;

  /// Optional repository used to fetch/refresh peer presence.
  final ProfileRepository? profileRepository;

  /// Optional initial presence snapshot passed from the inbox or profile page.
  final UserPresence? initialPresence;

  @override
  State<ChatThreadPage> createState() => _ChatThreadPageState();
}

class _ChatThreadPageState extends State<ChatThreadPage> {
  final TextEditingController _inputController = TextEditingController();
  final ScrollController _scrollController = ScrollController();

  List<DirectMessage> _messages = const <DirectMessage>[];
  UserPresence? _presence;
  RealtimeChannel? _insertChannel;
  RealtimeChannel? _updateChannel;
  RealtimeChannel? _typingChannel;
  Timer? _seenTickTimer;
  Timer? _peerTypingTimer;
  Timer? _sendTypingStopTimer;
  DateTime? _lastTypingSentAt;
  bool _peerIsTyping = false;
  bool _isLoading = true;
  bool _isSending = false;
  String? _errorMessage;

  String? get _myId => widget.authRepository.currentUser?.id;

  @override
  void initState() {
    super.initState();
    _presence = widget.initialPresence;
    _seenTickTimer = Timer.periodic(
      const Duration(seconds: 30),
      (_) {
        if (mounted && _messages.any((m) => m.isMine(_myId) && m.isRead)) {
          setState(() {});
        }
      },
    );
    _initialize();
  }

  @override
  void dispose() {
    _seenTickTimer?.cancel();
    _peerTypingTimer?.cancel();
    _sendTypingStopTimer?.cancel();
    final typingCh = _typingChannel;
    _typingChannel = null;
    if (typingCh != null) {
      unawaited(widget.chatRepository.removeRealtimeChannel(typingCh));
    }
    final insertCh = _insertChannel;
    _insertChannel = null;
    if (insertCh != null) {
      unawaited(widget.chatRepository.removeRealtimeChannel(insertCh));
    }
    final updateCh = _updateChannel;
    _updateChannel = null;
    if (updateCh != null) {
      unawaited(widget.chatRepository.removeRealtimeChannel(updateCh));
    }
    _inputController.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  Future<void> _initialize() async {
    final myId = _myId;
    if (myId == null) {
      if (mounted) {
        setState(() {
          _isLoading = false;
          _errorMessage = 'Please sign in to send messages.';
        });
      }
      return;
    }

    _subscribeRealtime(myId);
    await Future.wait<void>(<Future<void>>[
      _loadMessages(myId),
      _refreshPresence(),
      _markRead(),
    ]);
  }

  void _subscribeRealtime(String myId) {
    _insertChannel = widget.chatRepository.watchIncomingMessages(
      myId,
      (message) {
        if (!mounted) return;
        if (message.senderId != widget.peer.id) return;
        if (_messages.any((m) => m.id == message.id)) return;
        setState(() {
          _messages = <DirectMessage>[..._messages, message];
        });
        _scrollToBottom();
        unawaited(_markRead());
      },
      channelSuffix: 'thread-in-${widget.peer.id}',
    );

    _updateChannel = widget.chatRepository.watchMessageUpdates(
      myId,
      (updated) {
        if (!mounted) return;
        if (updated.recipientId != widget.peer.id) return;
        final idx = _messages.indexWhere((m) => m.id == updated.id);
        if (idx == -1) return;
        final current = _messages[idx];
        if (current.readAt == updated.readAt) return;
        final nextList = List<DirectMessage>.from(_messages);
        nextList[idx] = current.copyWith(readAt: updated.readAt);
        setState(() => _messages = nextList);
      },
      channelSuffix: 'thread-upd-${widget.peer.id}',
    );

    try {
      _typingChannel = widget.chatRepository.watchTyping(
        userA: myId,
        userB: widget.peer.id,
        onTyping: (senderId, isTyping) {
          if (!mounted || senderId != widget.peer.id) return;
          _peerTypingTimer?.cancel();
          if (isTyping) {
            setState(() => _peerIsTyping = true);
            _peerTypingTimer = Timer(const Duration(seconds: 3), () {
              if (mounted) setState(() => _peerIsTyping = false);
            });
          } else {
            setState(() => _peerIsTyping = false);
          }
        },
      );
    } catch (_) {}
  }

  void _onInputChanged(String raw) {
    final myId = _myId;
    final channel = _typingChannel;
    if (myId == null || channel == null) return;
    final hasText = raw.trim().isNotEmpty;
    _sendTypingStopTimer?.cancel();

    if (!hasText) {
      _lastTypingSentAt = null;
      unawaited(
        widget.chatRepository.sendTyping(
          channel: channel,
          userId: myId,
          isTyping: false,
        ),
      );
      return;
    }

    final now = DateTime.now();
    if (_lastTypingSentAt == null ||
        now.difference(_lastTypingSentAt!).inMilliseconds >= 1000) {
      _lastTypingSentAt = now;
      unawaited(
        widget.chatRepository.sendTyping(
          channel: channel,
          userId: myId,
          isTyping: true,
        ),
      );
    }

    _sendTypingStopTimer = Timer(const Duration(milliseconds: 2400), () {
      _lastTypingSentAt = null;
      unawaited(
        widget.chatRepository.sendTyping(
          channel: channel,
          userId: myId,
          isTyping: false,
        ),
      );
    });
  }

  Future<void> _markRead() async {
    try {
      await widget.chatRepository.markConversationRead(widget.peer.id);
    } catch (_) {
      // Ignore transient errors or test fakes without mark_dm_read RPC.
    }
  }

  Future<void> _loadMessages(String myId) async {
    try {
      final rows = await widget.chatRepository.getMessages(
        userId: myId,
        peerId: widget.peer.id,
      );
      if (!mounted) return;
      setState(() {
        _messages = rows;
        _isLoading = false;
        _errorMessage = null;
      });
      _scrollToBottom(jump: true);
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _isLoading = false;
        _errorMessage = AppErrorMapper.friendly(
          error,
          fallback: 'Could not load messages.',
        );
      });
    }
  }

  Future<void> _refreshPresence() async {
    final repo = widget.profileRepository;
    if (repo == null) return;
    try {
      final latest = await repo.getUserPresence(widget.peer.id);
      if (!mounted) return;
      setState(() => _presence = latest);
    } catch (_) {}
  }

  void _scrollToBottom({bool jump = false}) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scrollController.hasClients) return;
      final target = _scrollController.position.maxScrollExtent;
      if (jump) {
        _scrollController.jumpTo(target);
      } else {
        _scrollController.animateTo(
          target,
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOutCubic,
        );
      }
    });
  }

  Future<void> _sendMessage() async {
    final myId = _myId;
    if (myId == null || _isSending) return;
    final text = _inputController.text.trim();
    if (text.isEmpty) return;
    AppHaptics.impact();

    final tempId = 'temp-${DateTime.now().microsecondsSinceEpoch}';
    final optimistic = DirectMessage(
      id: tempId,
      senderId: myId,
      recipientId: widget.peer.id,
      body: text,
      createdAt: DateTime.now(),
    );

    _inputController.clear();
    setState(() {
      _isSending = true;
      _messages = <DirectMessage>[..._messages, optimistic];
    });
    _scrollToBottom();

    _sendTypingStopTimer?.cancel();
    _lastTypingSentAt = null;
    if (_typingChannel != null) {
      unawaited(
        widget.chatRepository.sendTyping(
          channel: _typingChannel!,
          userId: myId,
          isTyping: false,
        ),
      );
    }
    try {
      final sent = await widget.chatRepository.sendMessage(
        senderId: myId,
        recipientId: widget.peer.id,
        body: text,
      );
      if (!mounted) return;
      setState(() {
        final alreadyHasReal = _messages.any((m) => m.id == sent.id);
        _messages = _messages
            .where((m) => !(alreadyHasReal && m.id == tempId))
            .map((m) => m.id == tempId ? sent : m)
            .toList(growable: false);
      });
    } catch (error) {
      if (!mounted) return;
      // Roll back the optimistic message and restore the draft text.
      setState(() {
        _messages =
            _messages.where((m) => m.id != tempId).toList(growable: false);
      });
      if (_inputController.text.isEmpty) {
        _inputController.text = text;
        _inputController.selection = TextSelection.fromPosition(
          TextPosition(offset: text.length),
        );
      }
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            AppErrorMapper.friendly(
              error,
              fallback: 'Could not send message. Please try again.',
            ),
          ),
        ),
      );
    } finally {
      if (mounted) {
        setState(() => _isSending = false);
      }
    }
  }

  Future<void> _confirmDeleteMessage(DirectMessage message) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Delete message?'),
        content: const Text('This message will be permanently removed.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    try {
      await widget.chatRepository.deleteMessage(message.id);
      if (!mounted) return;
      setState(() {
        _messages = _messages
            .where((m) => m.id != message.id)
            .toList(growable: false);
      });
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            AppErrorMapper.friendly(
              error,
              fallback: 'Could not delete message.',
            ),
          ),
        ),
      );
    }
  }

  int _lastSentMessageIndex() {
    final myId = _myId;
    if (myId == null) return -1;
    for (var i = _messages.length - 1; i >= 0; i--) {
      if (_messages[i].isMine(myId)) return i;
    }
    return -1;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;
    final isOnline = _presence?.isOnlineAt() ?? false;
    final statusText = _presence != null && _presence!.showPresence
        ? _presence!.formatStatus()
        : '';
    final lastMineIndex = _lastSentMessageIndex();

    return Scaffold(
      body: FrostedBackdrop(
        child: SafeArea(
          bottom: false,
          child: Column(
            children: [
              FrostedGlassHeader(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(6, 6, 12, 8),
                  child: Row(
                    children: [
                      IconButton(
                        tooltip: 'Back',
                        onPressed: () => Navigator.of(context).maybePop(),
                        icon: const Icon(
                          Icons.arrow_back_ios_new_rounded,
                          size: 20,
                        ),
                      ),
                      const SizedBox(width: 2),
                      Stack(
                        clipBehavior: Clip.none,
                        children: [
                          UserAvatar(
                            name: widget.peer.primaryLabel,
                            avatarUrl: widget.peer.avatarUrl,
                            radius: 19,
                          ),
                          if (isOnline)
                            Positioned(
                              right: -1,
                              bottom: -1,
                              child: Container(
                                width: 11,
                                height: 11,
                                decoration: BoxDecoration(
                                  color: const Color(0xFF22C55E),
                                  shape: BoxShape.circle,
                                  border: Border.all(
                                    color: theme.scaffoldBackgroundColor,
                                    width: 2,
                                  ),
                                ),
                              ),
                            ),
                        ],
                      ),
                      const SizedBox(width: 11),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Flexible(
                                  child: Text(
                                    widget.peer.primaryLabel,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: theme.textTheme.titleSmall?.copyWith(
                                      fontWeight: FontWeight.w700,
                                      color: scheme.onSurface,
                                    ),
                                  ),
                                ),
                                if (widget.peer.hasBadge) ...[
                                  const SizedBox(width: 5),
                                  RoleBadge(
                                    profile: widget.peer,
                                    compact: true,
                                  ),
                                ],
                              ],
                            ),
                            if (_peerIsTyping)
                              Text(
                                'typing...',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: theme.textTheme.labelSmall?.copyWith(
                                  color: const Color(0xFF22C55E),
                                  fontWeight: FontWeight.w700,
                                ),
                              )
                            else if (statusText.isNotEmpty)
                              Text(
                                statusText,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: theme.textTheme.labelSmall?.copyWith(
                                  color: isOnline
                                      ? const Color(0xFF22C55E)
                                      : scheme.onSurfaceVariant,
                                  fontWeight: isOnline
                                      ? FontWeight.w600
                                      : FontWeight.w500,
                                ),
                              )
                            else if ((widget.peer.username ?? '')
                                .trim()
                                .isNotEmpty)
                              Text(
                                widget.peer.handleLabel,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: theme.textTheme.labelSmall?.copyWith(
                                  color: scheme.onSurfaceVariant,
                                ),
                              ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              Expanded(
                child: _isLoading
                    ? const Center(child: CircularProgressIndicator())
                    : _errorMessage != null
                        ? Center(
                            child: Padding(
                              padding: const EdgeInsets.all(24),
                              child: Text(
                                _errorMessage!,
                                textAlign: TextAlign.center,
                                style: theme.textTheme.bodyMedium?.copyWith(
                                  color: scheme.onSurfaceVariant,
                                ),
                              ),
                            ),
                          )
                        : _messages.isEmpty
                            ? Center(
                                child: Padding(
                                  padding: const EdgeInsets.all(28),
                                  child: Column(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Icon(
                                        Icons.chat_bubble_outline_rounded,
                                        size: 36,
                                        color: scheme.onSurfaceVariant,
                                      ),
                                      const SizedBox(height: 12),
                                      Text(
                                        'Say hi to ${widget.peer.primaryLabel}',
                                        style: theme.textTheme.titleSmall
                                            ?.copyWith(
                                          fontWeight: FontWeight.w700,
                                        ),
                                      ),
                                      const SizedBox(height: 4),
                                      Text(
                                        'Your conversation starts here.',
                                        style: theme.textTheme.bodySmall
                                            ?.copyWith(
                                          color: scheme.onSurfaceVariant,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              )
                            : ListView.builder(
                                controller: _scrollController,
                                padding:
                                    const EdgeInsets.fromLTRB(14, 14, 14, 16),
                                itemCount: _messages.length,
                                itemBuilder: (context, index) {
                                  final msg = _messages[index];
                                  final mine = msg.isMine(_myId);
                                  final prev =
                                      index > 0 ? _messages[index - 1] : null;
                                  final next = index + 1 < _messages.length
                                      ? _messages[index + 1]
                                      : null;
                                  final groupedWithPrev = prev != null &&
                                      prev.senderId == msg.senderId &&
                                      msg.createdAt
                                              .difference(prev.createdAt)
                                              .inMinutes
                                              .abs() <=
                                          5;
                                  final groupedWithNext = next != null &&
                                      next.senderId == msg.senderId &&
                                      next.createdAt
                                              .difference(msg.createdAt)
                                              .inMinutes
                                              .abs() <=
                                          5;
                                  final seenLabel = (index == lastMineIndex &&
                                          msg.readAt != null)
                                      ? DirectMessage.formatSeenLabel(
                                          msg.readAt!,
                                        )
                                      : null;
                                  return _MessageBubble(
                                    message: msg,
                                    isMine: mine,
                                    isDark: isDark,
                                    showTimeAbove: !groupedWithPrev,
                                    groupedWithPrev: groupedWithPrev,
                                    groupedWithNext: groupedWithNext,
                                    seenLabel: seenLabel,
                                    onLongPress: mine
                                        ? () => _confirmDeleteMessage(msg)
                                        : null,
                                  );
                                },
                              ),
              ),
              SafeArea(
                top: false,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(12, 6, 12, 10),
                  child: FrostedGlassSurface(
                    borderRadius: 26,
                    blurSigma: 18,
                    tintColor: isDark ? const Color(0xFF141519) : Colors.white,
                    backgroundOpacity: isDark ? 0.82 : 0.90,
                    padding: const EdgeInsets.fromLTRB(16, 4, 6, 4),
                    child: Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: _inputController,
                            onChanged: _onInputChanged,
                            maxLines: 4,
                            minLines: 1,
                            maxLength: 2000,
                            textInputAction: TextInputAction.send,
                            onSubmitted: (_) => _sendMessage(),
                            decoration: InputDecoration(
                              hintText: 'Message...',
                              border: InputBorder.none,
                              enabledBorder: InputBorder.none,
                              focusedBorder: InputBorder.none,
                              filled: false,
                              counterText: '',
                              hintStyle: theme.textTheme.bodyMedium?.copyWith(
                                color: scheme.onSurfaceVariant,
                              ),
                              isDense: true,
                              contentPadding:
                                  const EdgeInsets.symmetric(vertical: 10),
                            ),
                          ),
                        ),
                        const SizedBox(width: 6),
                        IconButton.filled(
                          tooltip: 'Send message',
                          onPressed: _isSending ? null : _sendMessage,
                          style: IconButton.styleFrom(
                            minimumSize: const Size(38, 38),
                            padding: EdgeInsets.zero,
                          ),
                          icon: _isSending
                              ? const SizedBox(
                                  width: 16,
                                  height: 16,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                  ),
                                )
                              : const Icon(
                                  Icons.arrow_upward_rounded,
                                  size: 20,
                                ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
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
    required this.isMine,
    required this.isDark,
    this.showTimeAbove = true,
    this.groupedWithPrev = false,
    this.groupedWithNext = false,
    this.seenLabel,
    this.onLongPress,
  });

  final DirectMessage message;
  final bool isMine;
  final bool isDark;
  final bool showTimeAbove;
  final bool groupedWithPrev;
  final bool groupedWithNext;
  final String? seenLabel;
  final VoidCallback? onLongPress;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final bubbleColor = isMine
        ? (isDark ? const Color(0xFFEDEDED) : const Color(0xFF141519))
        : (isDark ? const Color(0xFF1A1B20) : const Color(0xFFEBECEF));
    final textColor = isMine
        ? (isDark ? const Color(0xFF0A0A0C) : Colors.white)
        : scheme.onSurface;
    final timeStr = DateFormat('h:mm a').format(message.createdAt).toLowerCase();

    final radius = BorderRadius.only(
      topLeft: Radius.circular(!isMine && groupedWithPrev ? 6 : 18),
      topRight: Radius.circular(isMine && groupedWithPrev ? 6 : 18),
      bottomLeft: Radius.circular(!isMine && groupedWithNext ? 6 : (isMine ? 18 : 4)),
      bottomRight: Radius.circular(isMine && groupedWithNext ? 6 : (isMine ? 4 : 18)),
    );

    return Align(
      alignment: isMine ? Alignment.centerRight : Alignment.centerLeft,
      child: Padding(
        padding: EdgeInsets.only(
          top: groupedWithPrev ? 2 : 8,
          bottom: groupedWithNext ? 0 : 4,
        ),
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxWidth: (MediaQuery.sizeOf(context).width * 0.76)
                .clamp(180.0, 460.0),
          ),
          child: Column(
            crossAxisAlignment:
                isMine ? CrossAxisAlignment.end : CrossAxisAlignment.start,
            children: [
              if (showTimeAbove)
                Padding(
                  padding: const EdgeInsets.fromLTRB(4, 0, 4, 4),
                  child: Text(
                    timeStr,
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: scheme.onSurfaceVariant,
                      fontSize: 10.5,
                    ),
                  ),
                ),
              GestureDetector(
                onLongPress: onLongPress,
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 10,
                  ),
                  decoration: BoxDecoration(
                    color: bubbleColor,
                    borderRadius: radius,
                  ),
                  child: Text(
                    message.body,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: textColor,
                      height: 1.35,
                    ),
                  ),
                ),
              ),
              if (seenLabel != null) ...[
                const SizedBox(height: 3),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 4),
                  child: Text(
                    seenLabel!,
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: scheme.secondary,
                      fontWeight: FontWeight.w600,
                      fontSize: 10.5,
                    ),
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
