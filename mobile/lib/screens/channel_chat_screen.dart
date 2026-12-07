
import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

import '../config/api_config.dart';
import '../services/api_service.dart';
import '../services/auth_service.dart';
import '../services/intelligence_service.dart';
import '../services/privacy_service.dart';

const Color _bg = Color(0xFF0D0D12);
const Color _surface = Color(0xFF171720);
const Color _card = Color(0xFF1D1D28);
const Color _border = Color(0xFF30303D);
const Color _accent = Color(0xFFB9A2E8);
const Color _text = Color(0xFFF3EFF9);
const Color _muted = Color(0xFFA5A0B2);
const Color _danger = Color(0xFFE58C9B);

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
  final TextEditingController _messageController = TextEditingController();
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
  bool _analysisEnabled = false;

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
      final conversations = await ApiService.getList(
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

      try {
        final members = await ApiService.getList(
          '/workspaces/${widget.workspaceId}/members',
          token: await AuthService.getAccessToken(),
        );

        for (final member in members) {
          final id = (member['id'] ?? member['user_id'])
              ?.toString()
              .trim();

          final name = (member['display_name'] ?? member['username'])
              ?.toString()
              .trim();

          if (id != null &&
              id.isNotEmpty &&
              name != null &&
              name.isNotEmpty) {
            _memberNames[id] = name;
          }
        }
      } catch (_) {
        // Chat remains usable if member names cannot be loaded.
      }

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
      await _connectWebSocket();
    } catch (e) {
      if (!mounted) return;

      setState(() {
        _loading = false;
        _error = e.toString();
      });
    }
  }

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

    if (mounted) {
      setState(() {
        _insightsLoading = true;
        _insightsError = null;
      });
    }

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
      return _panel(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(Icons.psychology_outlined, color: _accent),
                const SizedBox(width: 9),
                const Expanded(
                  child: Text(
                    'AI Insights',
                    style: TextStyle(
                      color: _text,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                _statusChip('DISABLED', color: _muted),
              ],
            ),
            const SizedBox(height: 12),
            const Text(
              'Your private AI insights are currently disabled.',
              style: TextStyle(color: _text, fontSize: 13),
            ),
            const SizedBox(height: 6),
            const Text(
              'Enable AI Analysis in Settings > Privacy to view conversation '
              'tension, trends and private suggestions.',
              style: TextStyle(color: _muted, fontSize: 12, height: 1.5),
            ),
            const SizedBox(height: 8),
            const Text(
              'Your messages remain available. Analysis only runs when enabled.',
              style: TextStyle(color: _accent, fontSize: 11),
            ),
          ],
        ),
      );
    }

    final latest = _insightRecords.isNotEmpty
        ? _insightRecords.first
        : null;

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
    final explanation = contextMap['explanation']?.toString() ?? '';

    final intervention = _latestIntervention;

    final suggestionAvailable =
        intervention['suggestion_available'] == true &&
        intervention['requires_approval_to_share'] == true &&
        intervention['visibility'] == 'private';

    final mediationSuggestion =
        intervention['suggestion']?.toString() ?? '';

    final mediationReason = intervention['reason']?.toString() ?? '';

    return _panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.psychology_outlined, color: _accent),
              const SizedBox(width: 9),
              const Expanded(
                child: Text(
                  'Your private AI insights',
                  style: TextStyle(
                    color: _text,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              IconButton(
                tooltip: 'Refresh insights',
                visualDensity: VisualDensity.compact,
                onPressed: _insightsLoading ? null : _loadInsights,
                icon: const Icon(Icons.refresh, color: _muted, size: 20),
              ),
            ],
          ),
          if (_insightsLoading)
            const Padding(
              padding: EdgeInsets.only(bottom: 10),
              child: LinearProgressIndicator(
                minHeight: 2,
                color: _accent,
                backgroundColor: _border,
              ),
            ),
          if (_insightsError != null)
            Text(
              _insightsError!,
              style: const TextStyle(color: _danger, fontSize: 12),
            )
          else if (latest == null && !_insightsLoading)
            const Text(
              'No analysis available yet. Send a message to generate insights.',
              style: TextStyle(color: _muted, fontSize: 12),
            )
          else if (latest != null) ...[
            const SizedBox(height: 8),
            Wrap(
              spacing: 10,
              runSpacing: 10,
              children: [
                _metricChip('Tension', '${score ?? "N/A"}/100'),
                _metricChip('Level', level),
                _metricChip('Trend', trend),
              ],
            ),
            if (explanation.isNotEmpty) ...[
              const SizedBox(height: 12),
              Text(
                explanation,
                style: const TextStyle(
                  color: _muted,
                  fontSize: 12,
                  height: 1.5,
                ),
              ),
            ],
            const SizedBox(height: 10),
            const Text(
              'Only you can see these insights.',
              style: TextStyle(color: _accent, fontSize: 11),
            ),
            if (suggestionAvailable &&
                mediationSuggestion.trim().isNotEmpty) ...[
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 12),
                child: Divider(color: _border, height: 1),
              ),
              Row(
                children: [
                  const Icon(
                    Icons.handshake_outlined,
                    color: _accent,
                    size: 20,
                  ),
                  const SizedBox(width: 8),
                  const Expanded(
                    child: Text(
                      'Private mediation suggestion',
                      style: TextStyle(
                        color: _text,
                        fontWeight: FontWeight.w600,
                        fontSize: 13,
                      ),
                    ),
                  ),
                  _statusChip('PRIVATE', color: _accent),
                ],
              ),
              const SizedBox(height: 10),
              Text(
                mediationSuggestion,
                style: const TextStyle(
                  color: _text,
                  fontSize: 13,
                  height: 1.5,
                ),
              ),
              if (mediationReason.isNotEmpty) ...[
                const SizedBox(height: 7),
                Text(
                  'Reason: $mediationReason',
                  style: const TextStyle(
                    color: _muted,
                    fontSize: 11,
                    height: 1.4,
                  ),
                ),
              ],
              const SizedBox(height: 12),
              SizedBox(
                width: double.infinity,
                child: OutlinedButton.icon(
                  onPressed: _connected && !_sending
                      ? () => _confirmMediationShare(mediationSuggestion)
                      : null,
                  icon: const Icon(Icons.group_outlined, size: 18),
                  label: const Text('Share with group'),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: _accent,
                    side: const BorderSide(color: _accent),
                    padding: const EdgeInsets.symmetric(vertical: 12),
                  ),
                ),
              ),
              const SizedBox(height: 5),
              const Text(
                'Nothing is shared unless you explicitly confirm.',
                style: TextStyle(color: _muted, fontSize: 11),
              ),
            ],
          ],
        ],
      ),
    );
  }

  Future<void> _confirmMediationShare(String suggestion) async {
    if (!_connected || _socket == null || _sending) return;

    final approved = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: _card,
        title: const Text(
          'Share mediation suggestion?',
          style: TextStyle(color: _text),
        ),
        content: const Text(
          'This suggestion is currently private. If you continue, it will '
          'be sent as a message to everyone in this channel. '
          'Do you approve sharing it?',
          style: TextStyle(color: _muted, height: 1.5),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Keep private'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: _accent,
              foregroundColor: _bg,
            ),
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
              content: Text(
                'Enable AI analysis in Privacy Settings to use private rewriting.',
              ),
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
          backgroundColor: _card,
          title: const Text(
            'Private AI rewrite',
            style: TextStyle(color: _text),
          ),
          content: SingleChildScrollView(
            child: SelectableText(
              rewritten,
              style: const TextStyle(color: _text, height: 1.5),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: const Text('Keep original'),
            ),
            FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: _accent,
                foregroundColor: _bg,
              ),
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

  Widget _panel({required Widget child}) {
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.fromLTRB(12, 10, 12, 5),
      padding: const EdgeInsets.all(15),
      decoration: BoxDecoration(
        color: _surface,
        borderRadius: BorderRadius.circular(17),
        border: Border.all(color: _border),
      ),
      child: child,
    );
  }

  Widget _statusChip(String label, {required Color color}) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: color.withValues(alpha: 0.25)),
      ),
      child: Text(
        label,
        style: TextStyle(
          color: color,
          fontSize: 9,
          fontWeight: FontWeight.w700,
          letterSpacing: 0.7,
        ),
      ),
    );
  }

  Widget _metricChip(String label, String value) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 8),
      decoration: BoxDecoration(
        color: _card,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: _border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: const TextStyle(color: _muted, fontSize: 10),
          ),
          const SizedBox(height: 3),
          Text(
            value,
            style: const TextStyle(
              color: _text,
              fontWeight: FontWeight.w600,
              fontSize: 12,
            ),
          ),
        ],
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
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (_analysisEnabled) ...[
              Row(
                children: [
                  const Icon(
                    Icons.auto_awesome_outlined,
                    color: _accent,
                    size: 17,
                  ),
                  const SizedBox(width: 7),
                  const Text(
                    'Rewrite tone',
                    style: TextStyle(color: _muted, fontSize: 12),
                  ),
                  const SizedBox(width: 9),
                  Expanded(
                    child: DropdownButtonHideUnderline(
                      child: DropdownButton<String>(
                        value: _rewriteTone,
                        isDense: true,
                        dropdownColor: _card,
                        style: const TextStyle(
                          color: _text,
                          fontSize: 12,
                        ),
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
                    ),
                  ),
                  TextButton.icon(
                    onPressed: _rewriting ? null : _rewriteDraft,
                    icon: _rewriting
                        ? const SizedBox(
                            width: 14,
                            height: 14,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: _accent,
                            ),
                          )
                        : const Icon(
                            Icons.auto_awesome,
                            size: 16,
                          ),
                    label: Text(
                      _rewriting ? 'Rewriting...' : 'Rewrite privately',
                      style: const TextStyle(fontSize: 11),
                    ),
                    style: TextButton.styleFrom(
                      foregroundColor: _accent,
                      padding: const EdgeInsets.symmetric(horizontal: 7),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 7),
            ],
            Row(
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
                      hintText: 'Message #${widget.channelName}',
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
      backgroundColor: _bg,
      appBar: AppBar(
        backgroundColor: _surface,
        foregroundColor: _text,
        elevation: 0,
        scrolledUnderElevation: 0,
        titleSpacing: 4,
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '# ${widget.channelName}',
              style: const TextStyle(
                fontSize: 16,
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
                Text(
                  _connected
                      ? 'Live connection'
                      : _connecting
                          ? 'Connecting...'
                          : 'Disconnected',
                  style: const TextStyle(
                    fontSize: 11,
                    color: _muted,
                  ),
                ),
              ],
            ),
          ],
        ),
        actions: [
          if (!_connected && !_loading)
            IconButton(
              tooltip: 'Reconnect',
              onPressed: _connecting ? null : _connectWebSocket,
              icon: const Icon(Icons.refresh, color: _accent),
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
          if (_error != null)
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(11),
              color: const Color(0xFF38232A),
              child: Row(
                children: [
                  const Icon(
                    Icons.warning_amber_rounded,
                    color: _danger,
                    size: 18,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      _error!,
                      style: const TextStyle(
                        color: _danger,
                        fontSize: 12,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          _buildInsightsPanel(),
          Expanded(
            child: _loading
                ? const Center(
                    child: CircularProgressIndicator(color: _accent),
                  )
                : _messages.isEmpty
                    ? Center(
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
                                'No messages yet',
                                style: TextStyle(
                                  color: _text,
                                  fontSize: 16,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              const SizedBox(height: 7),
                              const Text(
                                'Start the conversation in this channel.',
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                  color: _muted,
                                  fontSize: 12,
                                ),
                              ),
                            ],
                          ),
                        ),
                      )
                    : ListView.builder(
                        controller: _scrollController,
                        padding: const EdgeInsets.fromLTRB(15, 12, 15, 18),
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
