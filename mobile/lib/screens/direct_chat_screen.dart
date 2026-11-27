import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

import '../config/api_config.dart';
import '../services/api_service.dart';
import '../services/auth_service.dart';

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
          horizontal: 14,
          vertical: 10,
        ),
        decoration: BoxDecoration(
          color: isMine
              ? const Color(0xFFE9E0F5)
              : Colors.grey.shade100,
          borderRadius: BorderRadius.circular(14),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              _senderName(message),
              style: const TextStyle(
                fontWeight: FontWeight.bold,
                fontSize: 12,
                color: Color(0xFF7054A3),
              ),
            ),
            const SizedBox(height: 5),
            Text(
              message['content']?.toString() ?? '',
              style: const TextStyle(fontSize: 15),
            ),
            const SizedBox(height: 5),
            Align(
              alignment: Alignment.centerRight,
              child: Text(
                _formatTime(message['created_at']),
                style: TextStyle(
                  fontSize: 10,
                  color: Colors.grey.shade600,
                ),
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
      appBar: AppBar(
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(widget.otherDisplayName),
            Text(
              '@${widget.otherUsername}',
              style: const TextStyle(fontSize: 12),
            ),
          ],
        ),
        backgroundColor: const Color(0xFF7054A3),
        foregroundColor: Colors.white,
        actions: [
          IconButton(
            tooltip: 'Reconnect',
            onPressed: _connected || _connecting
                ? null
                : _connectWebSocket,
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: Column(
        children: [
          if (!_connected && !_loading)
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(8),
              color: Colors.orange.shade50,
              child: Text(
                _error ?? 'Connecting to conversation...',
                style: const TextStyle(fontSize: 12),
                textAlign: TextAlign.center,
              ),
            ),
          Expanded(
            child: _loading
                ? const Center(child: CircularProgressIndicator())
                : _error != null && _messages.isEmpty
                    ? Center(
                        child: Padding(
                          padding: const EdgeInsets.all(20),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                _error!,
                                textAlign: TextAlign.center,
                              ),
                              const SizedBox(height: 12),
                              FilledButton(
                                onPressed: _initializeChat,
                                child: const Text('Retry'),
                              ),
                            ],
                          ),
                        ),
                      )
                    : _messages.isEmpty
                        ? const Center(
                            child: Text('Start your conversation'),
                          )
                        : ListView.builder(
                            controller: _scrollController,
                            padding: const EdgeInsets.all(16),
                            itemCount: _messages.length,
                            itemBuilder: (context, index) =>
                                _buildMessage(_messages[index]),
                          ),
          ),
          SafeArea(
            child: Container(
              padding: const EdgeInsets.symmetric(
                horizontal: 12,
                vertical: 8,
              ),
              decoration: BoxDecoration(
                color: Theme.of(context).scaffoldBackgroundColor,
                border: Border(
                  top: BorderSide(color: Colors.grey.shade300),
                ),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _messageController,
                      minLines: 1,
                      maxLines: 5,
                      textCapitalization: TextCapitalization.sentences,
                      onSubmitted: (_) => _sendMessage(),
                      decoration: InputDecoration(
                        hintText: 'Write a message...',
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(24),
                        ),
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 10,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  IconButton.filled(
                    onPressed: _sending ? null : _sendMessage,
                    icon: _sending
                        ? const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: Colors.white,
                            ),
                          )
                        : const Icon(Icons.send),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
