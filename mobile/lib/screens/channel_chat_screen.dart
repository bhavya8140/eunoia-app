
import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

import '../config/api_config.dart';
import '../services/api_service.dart';
import '../services/auth_service.dart';
import '../services/intelligence_service.dart';
import '../services/privacy_service.dart';

class ChannelChatScreen extends StatefulWidget {
  final String channelId;
  final String workspaceId;
  final String channelName;
  final String currentUserId;
  final String currentUserDisplayName;

  const ChannelChatScreen({
    super.key,
    required this.channelId,
    required this.workspaceId,
    required this.channelName,
    required this.currentUserId,
    required this.currentUserDisplayName,
  });

  @override
  State<ChannelChatScreen> createState() => _ChannelChatScreenState();
}

class _ChannelChatScreenState extends State<ChannelChatScreen> {
  final TextEditingController _messageController =
      TextEditingController();

  final ScrollController _scrollController = ScrollController();

  final List<Map<String, dynamic>> _messages = [];
  final Map<String, String> _memberNames = {};

  WebSocketChannel? _socket;
  StreamSubscription? _subscription;

  String? _conversationId;
  String? _error;
  Timer? _insightsRefreshTimer;

  bool _loading = true;
  bool _connecting = false;
  bool _connected = false;
  bool _sending = false;
  bool _rewriting = false;
  String _rewriteTone = 'calm';

  List<Map<String, dynamic>> _insightRecords = [];
  Map<String, dynamic> _latestIntervention = {};
  bool _insightsLoading = false;
  String? _insightsError;


  @override
  void initState() {
    super.initState();
    _initializeChat();
  }

  Future<void> _initializeChat() async {
    try {
      // Find the conversation linked to this channel.
      final conversations =
          await ApiService.getList(
            '/conversations',
            token: await AuthService.getAccessToken(),
          );

      final matching = conversations.cast<Map<String, dynamic>?>().firstWhere(
        (item) => item?['channel_id']?.toString() == widget.channelId,
        orElse: () => null,
      );

      if (matching == null || matching['id'] == null) {
        throw Exception(
          'Could not find the conversation linked to this channel.',
        );
      }

      _conversationId = matching['id'].toString();

      await _loadInsights();


      // Fetch workspace members to display sender names.
      try {
        final members = await ApiService.getList(
          '/workspaces/${widget.workspaceId}/members',
          token: await AuthService.getAccessToken(),
        );

        for (final member in members) {
          final id = (member['id'] ?? member['user_id'])?.toString().trim();
          final name = (member['display_name'] ?? member['username'])
              ?.toString()
              .trim();

          if (id != null && id.isNotEmpty && name != null && name.isNotEmpty) {
            _memberNames[id] = name;
          }
        }
      } catch (_) {
        // Chat can still work if member names cannot be loaded.
      }

      // Load previous messages.
      final history = await ApiService.getList(
        '/conversations/$_conversationId/messages',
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

      // Establish the live connection.
      await _connectWebSocket();
    } catch (e) {
      if (!mounted) return;

      setState(() {
        _loading = false;
        _error = e.toString();
      });
    }
  }




  bool _analysisEnabled = false;

  void _startInsightsAutoRefresh() {
    if (_insightsRefreshTimer != null || !_analysisEnabled) return;

    _insightsRefreshTimer = Timer.periodic(
      const Duration(seconds: 5),
      (_) {
        if (mounted && _analysisEnabled && !_insightsLoading) {
          _loadInsights();
        }
      },
    );
  }

  Future<void> _loadInsights() async {
    if (_conversationId == null || _insightsLoading) return;

    setState(() {
      _insightsLoading = true;
      _insightsError = null;
    });

    try {
      final preferences = await PrivacyService.getPreferences();
      final enabled = preferences['analysis_enabled'] == true;

      if (!mounted) return;
      setState(() => _analysisEnabled = enabled);

      if (!enabled) {
        _insightsRefreshTimer?.cancel();
        _insightsRefreshTimer = null;

        setState(() {
          _insightRecords = [];
          _latestIntervention = {};
          _insightsError = null;
          _insightsLoading = false;
        });
        return;
      }

      _startInsightsAutoRefresh();

      final records = await IntelligenceService.getConversationHistory(
        _conversationId!,
        limit: 20,
      );

      Map<String, dynamic> intervention = {};

      if (records.isNotEmpty) {
        final messageId = records.first['message_id']?.toString();

        if (messageId != null && messageId.isNotEmpty) {
          try {
            final response =
                await IntelligenceService.getMessageSuggestion(messageId);
            final rawIntervention = response['intervention'];

            if (rawIntervention is Map) {
              intervention = Map<String, dynamic>.from(rawIntervention);
            }
          } catch (e) {
            debugPrint('Private suggestion retrieval failed: $e');
          }
        }
      }

      if (!mounted) return;

      setState(() {
        _insightRecords = records;
        _latestIntervention = intervention;
        _insightsLoading = false;
        _insightsError = null;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _insightsLoading = false;
        _insightsError = e.toString();
      });
    }
  }

  Widget _buildInsightsPanel() {
    if (!_analysisEnabled) {
      return Card(
        margin: const EdgeInsets.fromLTRB(12, 8, 12, 8),
        elevation: 1,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Row(
                children: [
                  Icon(
                    Icons.psychology_outlined,
                    color: Color(0xFF7054A3),
                  ),
                  SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'AI Insights Dashboard',
                      style: TextStyle(fontWeight: FontWeight.bold),
                    ),
                  ),
                  Chip(
                    label: Text('DISABLED'),
                    visualDensity: VisualDensity.compact,
                  ),
                ],
              ),
              const SizedBox(height: 8),
              const Text(
                'Your private AI insights are currently disabled.',
              ),
              const SizedBox(height: 5),
              const Text(
                'To view your conversation tension score, trends, '
                'and private suggestions, enable AI Analysis in '
                'Settings > Privacy.',
                style: TextStyle(fontSize: 13),
              ),
              const SizedBox(height: 5),
              const Text(
                'Your messages remain available. AI analysis will '
                'only run when you enable it.',
                style: TextStyle(
                  fontSize: 11,
                  color: Color(0xFF7054A3),
                ),
              ),
            ],
          ),
        ),
      );
    }

    final latest =
        _insightRecords.isNotEmpty ? _insightRecords.first : null;

    final analysis = latest?['analysis'];
    final analysisMap = analysis is Map
        ? Map<String, dynamic>.from(analysis)
        : <String, dynamic>{};

    final contextData = analysisMap['conversation_context'];
    final contextMap = contextData is Map
        ? Map<String, dynamic>.from(contextData)
        : <String, dynamic>{};

    final score = latest?['tension_score'];
    final level = latest?['tension_level']?.toString() ?? 'Unknown';
    final trend = contextMap['trend']?.toString() ?? 'Not available';
    final explanation =
        contextMap['explanation']?.toString() ?? '';

    final intervention = _latestIntervention;
    final suggestionAvailable =
        intervention['suggestion_available'] == true &&
        intervention['requires_approval_to_share'] == true &&
        intervention['visibility'] == 'private';
    final mediationSuggestion =
        intervention['suggestion']?.toString() ?? '';
    final mediationReason =
        intervention['reason']?.toString() ?? '';


    return Card(
      margin: const EdgeInsets.fromLTRB(12, 8, 12, 8),
      elevation: 1,
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(
                  Icons.psychology_outlined,
                  color: Color(0xFF7054A3),
                ),
                const SizedBox(width: 8),
                const Expanded(
                  child: Text(
                    'Your private AI insights',
                    style: TextStyle(fontWeight: FontWeight.bold),
                  ),
                ),
                IconButton(
                  tooltip: 'Refresh insights',
                  visualDensity: VisualDensity.compact,
                  onPressed:
                      _insightsLoading ? null : _loadInsights,
                  icon: const Icon(Icons.refresh),
                ),
              ],
            ),
            if (_insightsLoading)
              const LinearProgressIndicator(),
            if (_insightsError != null)
              Text(
                _insightsError!,
                style: const TextStyle(color: Colors.red),
              )
            else if (latest == null && !_insightsLoading)
              const Text(
                'No analysis available yet. Send a message to generate insights.',
                style: TextStyle(fontSize: 13),
              )
            else if (latest != null) ...[
              const SizedBox(height: 8),
              Wrap(
                spacing: 20,
                runSpacing: 10,
                children: [
                  Text(
                    'Tension: ${score ?? "N/A"}/100',
                    style: const TextStyle(
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  Text(
                    'Level: $level',
                    style: const TextStyle(
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Text('Conversation trend: $trend'),
              if (explanation.isNotEmpty) ...[
                const SizedBox(height: 5),
                Text(
                  explanation,
                  style: TextStyle(
                    fontSize: 12,
                    color: Colors.grey.shade700,
                  ),
                ),
              ],
              const SizedBox(height: 5),
              const Text(
                'Only you can see these insights.',
                style: TextStyle(
                  fontSize: 11,
                  color: Color(0xFF7054A3),
                ),
              ),

              if (suggestionAvailable &&
                  mediationSuggestion.trim().isNotEmpty) ...[
                const Divider(height: 22),
                const Row(
                  children: [
                    Icon(Icons.handshake_outlined,
                        color: Color(0xFF7054A3)),
                    SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'Private mediation suggestion',
                        style: TextStyle(fontWeight: FontWeight.bold),
                      ),
                    ),
                    Chip(
                      label: Text('PRIVATE'),
                      visualDensity: VisualDensity.compact,
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Text(mediationSuggestion),
                if (mediationReason.isNotEmpty) ...[
                  const SizedBox(height: 5),
                  Text(
                    'Reason: $mediationReason',
                    style: TextStyle(
                      fontSize: 12,
                      color: Colors.grey.shade700,
                    ),
                  ),
                ],
                const SizedBox(height: 10),
                SizedBox(
                  width: double.infinity,
                  child: OutlinedButton.icon(
                    onPressed: _connected && !_sending
                        ? () => _confirmMediationShare(mediationSuggestion)
                        : null,
                    icon: const Icon(Icons.group_outlined),
                    label: const Text('Share with group'),
                  ),
                ),
                const Text(
                  'Nothing is shared unless you explicitly confirm.',
                  style: TextStyle(
                    fontSize: 11,
                    color: Color(0xFF7054A3),
                  ),
                ),
              ],
            ],
          ],
        ),
      ),
    );
  }

  Future<void> _confirmMediationShare(String suggestion) async {
    if (!_connected || _socket == null || _sending) return;

    final approved = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Share mediation suggestion?'),
        content: const Text(
          'This suggestion is currently private. '
          'If you continue, it will be sent as a message to everyone '
          'in this channel. Do you approve sharing it?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Keep private'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Confirm and share'),
          ),
        ],
      ),
    );

    if (approved != true || !mounted) return;

    if (!_connected || _socket == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Not connected. Nothing was shared.')),
      );
      return;
    }

    try {
      setState(() => _sending = true);
      _socket!.sink.add(suggestion);

      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Mediation suggestion sent to the channel.'),
        ),
      );
    } catch (e) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Could not share suggestion: $e')),
      );
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  Future<void> _connectWebSocket() async {
    if (_conversationId == null || _connecting) return;

    setState(() {
      _connecting = true;
      _connected = false;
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
        path: '/ws/conversations/$_conversationId',
        queryParameters: {'token': token},
      );

      debugPrint('Connecting to Eunoia WebSocket...');

      final channel = WebSocketChannel.connect(wsUri);
      _socket = channel;

      _subscription = channel.stream.listen(
        (event) {
          try {
            final decoded = jsonDecode(event.toString());
            if (decoded is Map) {
              final payload = Map<String, dynamic>.from(decoded);

              if (payload['type'] == 'analysis_ready') {
                if (payload['user_id']?.toString() == widget.currentUserId &&
                    _analysisEnabled) {
                  _loadInsights();
                }
                return;
              }

              _addMessage(payload);
            }
          } catch (e) {
            debugPrint('Message parsing error: $e');
          }
        },
        onError: (error) {
          debugPrint('WEBSOCKET ERROR: $error');
          if (!mounted) return;
          setState(() {
            _connected = false;
            _connecting = false;
            _error = 'WebSocket error: $error';
          });
        },
        onDone: () {
          debugPrint('WEBSOCKET CLOSED');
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

      debugPrint('WEBSOCKET CONNECTED SUCCESSFULLY');
    } catch (e) {
      debugPrint('WEBSOCKET CONNECTION FAILED: $e');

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

    // Prevent duplicate messages.
    if (messageId != null &&
        _messages.any((item) => item['id']?.toString() == messageId)) {
      return;
    }

    if (!mounted) return;

    setState(() {
      _messages.add(message);
    });

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scrollController.hasClients) {
        _scrollController.animateTo(
          _scrollController.position.maxScrollExtent,
          duration: const Duration(milliseconds: 250),
          curve: Curves.easeOut,
        );
      }
    });
  }


  Future<void> _rewriteDraft() async {
    final draft = _messageController.text.trim();

    if (draft.isEmpty || _rewriting) return;

    try {
      final preferences = await PrivacyService.getPreferences();

      if (preferences['analysis_enabled'] != true) {
        if (mounted) {
          setState(() => _analysisEnabled = false);
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('Enable AI analysis in Privacy Settings to use private rewriting.'),
            ),
          );
        }
        return;
      }

      if (!mounted) return;
      setState(() => _rewriting = true);

      final rewritten = await IntelligenceService.rewriteDraft(
        draft,
        _rewriteTone,
      );

      if (!mounted) return;

      final useRewrite = await showDialog<bool>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: const Text('Private AI rewrite'),
          content: SingleChildScrollView(
            child: SelectableText(rewritten),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: const Text('Keep original'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(dialogContext, true),
              child: const Text('Use rewrite'),
            ),
          ],
        ),
      );

      if (useRewrite == true && mounted) {
        _messageController.text = rewritten;
        _messageController.selection = TextSelection.collapsed(
          offset: rewritten.length,
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Could not rewrite draft: $e')),
        );
      }
    } finally {
      if (mounted) {
        setState(() => _rewriting = false);
      }
    }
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
      // Backend expects plain text over the WebSocket.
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
    final currentUserId = widget.currentUserId.trim();

    if (senderId != null &&
        senderId.toLowerCase() == currentUserId.toLowerCase()) {
      final ownName = widget.currentUserDisplayName.trim();
      if (ownName.isNotEmpty) return ownName;
    }

    final mappedName = senderId == null ? null : _memberNames[senderId];
    if (mappedName != null && mappedName.trim().isNotEmpty) {
      return mappedName.trim();
    }

    final messageName =
        (message['sender_display_name'] ??
                message['display_name'] ??
                message['username'])
            ?.toString()
            .trim();

    if (messageName != null && messageName.isNotEmpty) {
      return messageName;
    }

    return 'Unknown sender';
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
    _insightsRefreshTimer?.cancel();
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
            Text(
              '# ${widget.channelName}',
              style: const TextStyle(fontWeight: FontWeight.bold),
            ),
            Text(
              _connected
                  ? 'Live'
                  : _connecting
                      ? 'Connecting...'
                      : 'Disconnected',
              style: const TextStyle(fontSize: 12),
            ),
          ],
        ),
        backgroundColor: const Color(0xFF7054A3),
        foregroundColor: Colors.white,
        actions: [
          if (!_connected && !_loading)
            IconButton(
              tooltip: 'Reconnect',
              onPressed: _connectWebSocket,
              icon: const Icon(Icons.refresh),
            ),
        ],
      ),
      body: Column(
        children: [
          if (_error != null)
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(10),
              color: Colors.orange.shade50,
              child: Text(
                _error!,
                style: const TextStyle(color: Colors.deepOrange),
              ),
            ),

          _buildInsightsPanel(),

          Expanded(
            child: _loading
                ? const Center(child: CircularProgressIndicator())
                : _messages.isEmpty
                    ? const Center(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              Icons.forum_outlined,
                              size: 48,
                              color: Color(0xFF7054A3),
                            ),
                            SizedBox(height: 12),
                            Text(
                              'No messages yet',
                              style: TextStyle(
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                            SizedBox(height: 5),
                            Text('Send the first message in this channel.'),
                          ],
                        ),
                      )
                    : ListView.builder(
                        controller: _scrollController,
                        padding: const EdgeInsets.all(16),
                        itemCount: _messages.length,
                        itemBuilder: (context, index) {
                          return _buildMessage(_messages[index]);
                        },
                      ),
          ),

          SafeArea(
            top: false,
            child: Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: Theme.of(context).scaffoldBackgroundColor,
                border: Border(
                  top: BorderSide(color: Colors.grey.shade300),
                ),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (_analysisEnabled)
                    Row(
                    children: [
                      const Text(
                        'Rewrite tone:',
                        style: TextStyle(fontSize: 13),
                      ),
                      const SizedBox(width: 10),
                      DropdownButton<String>(
                        value: _rewriteTone,
                        underline: const SizedBox.shrink(),
                        items: const [
                          DropdownMenuItem(
                            value: 'calm',
                            child: Text('Calm'),
                          ),
                          DropdownMenuItem(
                            value: 'professional',
                            child: Text('Professional'),
                          ),
                          DropdownMenuItem(
                            value: 'empathetic',
                            child: Text('Empathetic'),
                          ),
                        ],
                        onChanged: _rewriting
                            ? null
                            : (value) {
                                if (value != null) {
                                  setState(() => _rewriteTone = value);
                                }
                              },
                      ),
                      const Spacer(),
                      TextButton.icon(
                        onPressed: _rewriting ? null : _rewriteDraft,
                        icon: _rewriting
                            ? const SizedBox(
                                width: 16,
                                height: 16,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                ),
                              )
                            : const Icon(Icons.auto_awesome, size: 18),
                        label: Text(
                          _rewriting ? 'Rewriting...' : 'Rewrite privately',
                        ),
                      ),
                    ],
                  ),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: _messageController,
                          minLines: 1,
                          maxLines: 5,
                          textCapitalization: TextCapitalization.sentences,
                          onSubmitted: (_) => _sendMessage(),
                          decoration: InputDecoration(
                            hintText: 'Message #${widget.channelName}',
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(24),
                            ),
                            contentPadding: const EdgeInsets.symmetric(
                              horizontal: 18,
                              vertical: 12,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      IconButton.filled(
                        onPressed: _sending ? null : _sendMessage,
                        style: IconButton.styleFrom(
                          backgroundColor: const Color(0xFF7054A3),
                        ),
                        icon: const Icon(Icons.send),
                      ),
                    ],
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
