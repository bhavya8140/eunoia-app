
import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

import '../config/api_config.dart';
import '../services/api_service.dart';
import '../services/auth_service.dart';

const Color _bg = Color(0xFF0D0D12);
const Color _surface = Color(0xFF171720);
const Color _card = Color(0xFF1D1D28);
const Color _border = Color(0xFF30303D);
const Color _accent = Color(0xFFB9A2E8);
const Color _text = Color(0xFFF3EFF9);
const Color _muted = Color(0xFFA5A0B2);
const Color _danger = Color(0xFFE58C9B);

class DirectChatScreen extends StatefulWidget {
  final String conversationId;
  final String otherUsername;
  final String otherDisplayName;
  final String currentUserId;
  final String currentUserDisplayName;

  const DirectChatScreen({
    super.key,
    required this.conversationId,
    required this.otherUsername,
    required this.otherDisplayName,
    required this.currentUserId,
    required this.currentUserDisplayName,
  });

  @override
  State<DirectChatScreen> createState() => _DirectChatScreenState();
}

class _DirectChatScreenState extends State<DirectChatScreen> {
  final TextEditingController _messageController = TextEditingController();
  final ScrollController _scrollController = ScrollController();

  final List<Map<String, dynamic>> _messages = [];

  WebSocketChannel? _socket;
  StreamSubscription? _subscription;

  bool _loading = true;
  bool _connecting = false;
  bool _connected = false;
  bool _sending = false;

  String? _error;

  @override
  void initState() {
    super.initState();
    _initializeChat();
  }

  Future<void> _initializeChat() async {
    if (mounted) {
      setState(() {
        _loading = true;
        _error = null;
      });
    }

    try {
      final history = await ApiService.getList(
        '/conversations/${widget.conversationId}/messages',
        token: await AuthService.getAccessToken(),
      );

      if (!mounted) return;

      setState(() {
        _messages
          ..clear()
          ..addAll(
            history.map((item) => Map<String, dynamic>.from(item)),
          );
        _loading = false;
      });

      _scrollToBottom();
      await _connectWebSocket();
    } catch (e) {
      if (!mounted) return;

      setState(() {
        _loading = false;
        _error = e.toString();
      });
    }
  }

  Future<void> _connectWebSocket() async {
    if (_connecting || _connected) return;

    setState(() {
      _connecting = true;
      _error = null;
    });

    try {
      final token = await AuthService.getAccessToken();

      if (token.isEmpty) {
        throw Exception('Login token is empty. Please log in again.');
      }

      final baseUri = Uri.parse(ApiConfig.baseUrl);

      final wsUri = baseUri.replace(
        scheme: baseUri.scheme == 'https' ? 'wss' : 'ws',
        path: '/ws/conversations/${widget.conversationId}',
        queryParameters: {'token': token},
      );

      final channel = WebSocketChannel.connect(wsUri);
      _socket = channel;

      _subscription = channel.stream.listen(
        (event) {
          try {
            final decoded = jsonDecode(event.toString());

            if (decoded is Map) {
              final payload = Map<String, dynamic>.from(decoded);

              if (payload['type'] == 'analysis_ready') return;

              _addMessage(payload);
            }
          } catch (e) {
            debugPrint('DM message parsing error: $e');
          }
        },
        onError: (error) {
          if (!mounted) return;

          setState(() {
            _connected = false;
            _connecting = false;
            _error = 'Connection error: $error';
          });
        },
        onDone: () {
          if (!mounted) return;

          setState(() {
            _connected = false;
            _connecting = false;
          });
        },
      );

      await channel.ready;

      if (!mounted) return;

      setState(() {
        _connecting = false;
        _connected = true;
        _error = null;
      });
    } catch (e) {
      if (!mounted) return;

      setState(() {
        _connecting = false;
        _connected = false;
        _error = 'Connection failed: $e';
      });
    }
  }

  void _addMessage(Map<String, dynamic> message) {
    final messageId = message['id']?.toString();

    if (messageId != null &&
        _messages.any((item) => item['id']?.toString() == messageId)) {
      return;
    }

    if (!mounted) return;

    setState(() {
      _messages.add(message);
    });

    _scrollToBottom();
  }

  Future<void> _sendMessage() async {
    final content = _messageController.text.trim();

    if (content.isEmpty || _sending) return;

    if (!_connected || _socket == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Not connected. Reconnect before sending.'),
        ),
      );
      return;
    }

    setState(() => _sending = true);

    try {
      _socket!.sink.add(content);
      _messageController.clear();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Could not send message: $e')),
        );
      }
    } finally {
      if (mounted) {
        setState(() => _sending = false);
      }
    }
  }

  String _senderName(Map<String, dynamic> message) {
    final senderId = message['sender_id']?.toString().trim();

    if (senderId != null &&
        senderId.toLowerCase() == widget.currentUserId.toLowerCase()) {
      return widget.currentUserDisplayName;
    }

    final name = (
      message['sender_display_name'] ??
      message['display_name'] ??
      message['username']
    )?.toString().trim();

    if (name != null && name.isNotEmpty) return name;

    return widget.otherDisplayName;
  }

  String _formatTime(dynamic value) {
    if (value == null) return '';

    final date = DateTime.tryParse(value.toString())?.toLocal();

    if (date == null) return '';

    final hour = date.hour % 12 == 0 ? 12 : date.hour % 12;
    final minute = date.minute.toString().padLeft(2, '0');
    final period = date.hour >= 12 ? 'PM' : 'AM';

    return '$hour:$minute $period';
  }

  void _scrollToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_scrollController.hasClients) return;

      _scrollController.animateTo(
        _scrollController.position.maxScrollExtent,
        duration: const Duration(milliseconds: 250),
        curve: Curves.easeOut,
      );
    });
  }

  Widget _buildMessage(Map<String, dynamic> message) {
    final isMine =
        message['sender_id']?.toString() == widget.currentUserId;

    return Align(
      alignment: isMine ? Alignment.centerRight : Alignment.centerLeft,
      child: Container(
        constraints: const BoxConstraints(maxWidth: 520),
        margin: const EdgeInsets.symmetric(vertical: 5),
        padding: const EdgeInsets.symmetric(
          horizontal: 15,
          vertical: 11,
        ),
        decoration: BoxDecoration(
          color: isMine ? const Color(0xFF30283E) : _card,
          border: Border.all(
            color: isMine
                ? _accent.withValues(alpha: 0.25)
                : _border,
          ),
          borderRadius: BorderRadius.only(
            topLeft: const Radius.circular(16),
            topRight: const Radius.circular(16),
            bottomLeft: Radius.circular(isMine ? 16 : 4),
            bottomRight: Radius.circular(isMine ? 4 : 16),
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              _senderName(message),
              style: TextStyle(
                fontWeight: FontWeight.w700,
                fontSize: 12,
                color: isMine ? _accent : const Color(0xFFC5B4E8),
              ),
            ),
            const SizedBox(height: 6),
            Text(
              message['content']?.toString() ?? '',
              style: const TextStyle(
                fontSize: 14,
                height: 1.45,
                color: _text,
              ),
            ),
            const SizedBox(height: 7),
            Align(
              alignment: Alignment.centerRight,
              child: Text(
                _formatTime(message['created_at']),
                style: const TextStyle(
                  fontSize: 10,
                  color: _muted,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildEmptyState() {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 66,
              height: 66,
              decoration: BoxDecoration(
                color: _surface,
                borderRadius: BorderRadius.circular(22),
                border: Border.all(color: _border),
              ),
              child: const Icon(
                Icons.forum_outlined,
                size: 30,
                color: _accent,
              ),
            ),
            const SizedBox(height: 17),
            const Text(
              'Start your conversation',
              style: TextStyle(
                color: _text,
                fontSize: 16,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 7),
            Text(
              'Send a message to ${widget.otherDisplayName}.',
              textAlign: TextAlign.center,
              style: const TextStyle(
                color: _muted,
                fontSize: 12,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildErrorState() {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(
              Icons.cloud_off_outlined,
              size: 42,
              color: _danger,
            ),
            const SizedBox(height: 14),
            const Text(
              'Unable to load conversation',
              style: TextStyle(
                color: _text,
                fontSize: 15,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              _error ?? 'Something went wrong.',
              textAlign: TextAlign.center,
              style: const TextStyle(
                color: _muted,
                fontSize: 12,
                height: 1.5,
              ),
            ),
            const SizedBox(height: 16),
            FilledButton(
              onPressed: _initializeChat,
              style: FilledButton.styleFrom(
                backgroundColor: _accent,
                foregroundColor: _bg,
              ),
              child: const Text('Retry'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildComposer() {
    return Container(
      padding: const EdgeInsets.fromLTRB(13, 10, 13, 12),
      decoration: const BoxDecoration(
        color: _surface,
        border: Border(top: BorderSide(color: _border)),
      ),
      child: SafeArea(
        top: false,
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Expanded(
              child: TextField(
                controller: _messageController,
                minLines: 1,
                maxLines: 5,
                textCapitalization: TextCapitalization.sentences,
                onSubmitted: (_) => _sendMessage(),
                style: const TextStyle(
                  color: _text,
                  fontSize: 14,
                ),
                decoration: InputDecoration(
                  hintText: 'Write a message...',
                  hintStyle: const TextStyle(
                    color: _muted,
                    fontSize: 13,
                  ),
                  filled: true,
                  fillColor: _card,
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 17,
                    vertical: 13,
                  ),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(22),
                    borderSide: const BorderSide(color: _border),
                  ),
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(22),
                    borderSide: const BorderSide(color: _border),
                  ),
                  focusedBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(22),
                    borderSide: const BorderSide(color: _accent),
                  ),
                ),
              ),
            ),
            const SizedBox(width: 9),
            SizedBox(
              height: 46,
              width: 46,
              child: IconButton.filled(
                onPressed: _sending ? null : _sendMessage,
                style: IconButton.styleFrom(
                  backgroundColor: _accent,
                  foregroundColor: _bg,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(15),
                  ),
                ),
                icon: _sending
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: _bg,
                        ),
                      )
                    : const Icon(Icons.arrow_upward_rounded, size: 21),
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  void dispose() {
    _subscription?.cancel();
    _socket?.sink.close();
    _messageController.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: _bg,
      appBar: AppBar(
        backgroundColor: _surface,
        foregroundColor: _text,
        elevation: 0,
        scrolledUnderElevation: 0,
        titleSpacing: 4,
        title: Row(
          children: [
            Container(
              width: 38,
              height: 38,
              decoration: BoxDecoration(
                color: const Color(0xFF30283E),
                borderRadius: BorderRadius.circular(13),
                border: Border.all(
                  color: _accent.withValues(alpha: 0.25),
                ),
              ),
              alignment: Alignment.center,
              child: Text(
                widget.otherDisplayName.isNotEmpty
                    ? widget.otherDisplayName[0].toUpperCase()
                    : '?',
                style: const TextStyle(
                  color: _accent,
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            const SizedBox(width: 11),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    widget.otherDisplayName,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                      color: _text,
                    ),
                  ),
                  const SizedBox(height: 3),
                  Row(
                    children: [
                      Container(
                        width: 7,
                        height: 7,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: _connected
                              ? const Color(0xFF76C7A0)
                              : _connecting
                                  ? _accent
                                  : _danger,
                        ),
                      ),
                      const SizedBox(width: 6),
                      Flexible(
                        child: Text(
                          _connected
                              ? '@${widget.otherUsername} · Live'
                              : _connecting
                                  ? 'Connecting...'
                                  : '@${widget.otherUsername} · Offline',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 11,
                            color: _muted,
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
        actions: [
          IconButton(
            tooltip: 'Reconnect',
            onPressed: _connected || _connecting
                ? null
                : _connectWebSocket,
            icon: const Icon(
              Icons.refresh,
              color: _accent,
            ),
          ),
          const SizedBox(width: 5),
        ],
        bottom: const PreferredSize(
          preferredSize: Size.fromHeight(1),
          child: Divider(height: 1, color: _border),
        ),
      ),
      body: Column(
        children: [
          if (!_connected && !_loading)
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(
                horizontal: 12,
                vertical: 9,
              ),
              color: const Color(0xFF38232A),
              child: Row(
                children: [
                  const Icon(
                    Icons.info_outline,
                    size: 16,
                    color: _danger,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      _error ?? 'Connecting to conversation...',
                      style: const TextStyle(
                        color: _danger,
                        fontSize: 11,
                      ),
                    ),
                  ),
                  if (!_connecting)
                    TextButton(
                      onPressed: _connectWebSocket,
                      style: TextButton.styleFrom(
                        foregroundColor: _accent,
                        padding: const EdgeInsets.symmetric(horizontal: 8),
                      ),
                      child: const Text('Reconnect'),
                    ),
                ],
              ),
            ),
          Expanded(
            child: _loading
                ? const Center(
                    child: CircularProgressIndicator(color: _accent),
                  )
                : _error != null && _messages.isEmpty
                    ? _buildErrorState()
                    : _messages.isEmpty
                        ? _buildEmptyState()
                        : ListView.builder(
                            controller: _scrollController,
                            padding: const EdgeInsets.fromLTRB(
                              15,
                              12,
                              15,
                              18,
                            ),
                            itemCount: _messages.length,
                            itemBuilder: (context, index) {
                              return _buildMessage(_messages[index]);
                            },
                          ),
          ),
          _buildComposer(),
        ],
      ),
    );
  }
}
