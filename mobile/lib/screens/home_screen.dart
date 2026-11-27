
import 'package:flutter/material.dart';

import '../models/user_model.dart';
import '../models/workspace_model.dart';
import '../models/channel_model.dart';
import '../services/workspace_service.dart';
import '../services/channel_service.dart';
import '../services/dm_service.dart';
import 'channel_chat_screen.dart';
import 'direct_chat_screen.dart';

const Color _bg = Color(0xFF0D0D12);
const Color _surface = Color(0xFF191722);
const Color _surfaceLight = Color(0xFF211E2B);
const Color _border = Color(0xFF302B3B);
const Color _accent = Color(0xFFB9A2E8);
const Color _text = Color(0xFFF3EFF9);
const Color _muted = Color(0xFFA5A0B2);
const Color _danger = Color(0xFFE58B98);

class HomeScreen extends StatefulWidget {
  final UserModel user;
  final VoidCallback onLogout;

  const HomeScreen({
    super.key,
    required this.user,
    required this.onLogout,
  });

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  List<WorkspaceModel> _workspaces = [];
  List<ChannelModel> _channels = [];
  List<Map<String, dynamic>> _directMessages = [];

  bool _loadingDirectMessages = false;
  String? _directMessageError;

  bool _loading = true;
  bool _creating = false;
  bool _loadingChannels = false;
  bool _creatingChannel = false;
  bool _addingMember = false;

  String? _error;
  String? _channelError;
  String? _selectedWorkspaceId;

  @override
  void initState() {
    super.initState();
    _loadWorkspaces();
    _loadDirectMessages();
  }

  Future<void> _loadDirectMessages() async {
    if (!mounted) return;

    setState(() {
      _loadingDirectMessages = true;
      _directMessageError = null;
    });

    try {
      final result = await DmService.getDirectMessages();

      if (!mounted) return;

      setState(() {
        _directMessages = result;
        _loadingDirectMessages = false;
      });
    } catch (e) {
      if (!mounted) return;

      setState(() {
        _loadingDirectMessages = false;
        _directMessageError = e.toString();
      });
    }
  }

  // -------------------------------------------------------
  // WORKSPACES
  // -------------------------------------------------------

  Future<void> _loadWorkspaces() async {
    setState(() {
      _loading = true;
      _error = null;
    });

    try {
      final result = await WorkspaceService.getWorkspaces();

      if (!mounted) return;

      final selectedStillExists = _selectedWorkspaceId != null &&
          result.any((w) => w.id == _selectedWorkspaceId);

      setState(() {
        _workspaces = result;
        _loading = false;

        if (!selectedStillExists) {
          _selectedWorkspaceId = null;
          _channels = [];
        }
      });

      if (selectedStillExists) {
        await _loadChannels(_selectedWorkspaceId!);
      }
    } catch (e) {
      if (!mounted) return;

      setState(() {
        _loading = false;
        _error = e.toString();
      });
    }
  }

  Future<void> _showCreateWorkspaceDialog() async {
    final nameController = TextEditingController();
    final descriptionController = TextEditingController();
    final formKey = GlobalKey<FormState>();

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) {
        return AlertDialog(
          title: const Text('Create workspace'),
          content: Form(
            key: formKey,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextFormField(
                    controller: nameController,
                    maxLength: 100,
                    decoration: const InputDecoration(
                      labelText: 'Workspace name',
                      hintText: 'Example: My Team',
                      border: OutlineInputBorder(),
                    ),
                    validator: (value) {
                      if (value == null || value.trim().length < 2) {
                        return 'Enter at least 2 characters.';
                      }
                      return null;
                    },
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: descriptionController,
                    maxLength: 1000,
                    maxLines: 3,
                    decoration: const InputDecoration(
                      labelText: 'Description (optional)',
                      border: OutlineInputBorder(),
                    ),
                  ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () {
                if (formKey.currentState!.validate()) {
                  Navigator.pop(dialogContext, true);
                }
              },
              child: const Text('Create'),
            ),
          ],
        );
      },
    );

    if (confirmed == true && mounted) {
      await _createWorkspace(
        nameController.text,
        descriptionController.text,
      );
    }

    nameController.dispose();
    descriptionController.dispose();
  }

  Future<void> _createWorkspace(String name, String description) async {
    setState(() => _creating = true);

    try {
      final workspace = await WorkspaceService.createWorkspace(
        name: name,
        description: description,
      );

      if (!mounted) return;

      setState(() {
        _workspaces = [workspace, ..._workspaces];
        _selectedWorkspaceId = workspace.id;
        _channels = [];
        _creating = false;
      });

      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Workspace created successfully.')),
      );

      await _loadChannels(workspace.id);
    } catch (e) {
      if (!mounted) return;

      setState(() => _creating = false);

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(e.toString())),
      );
    }
  }

  void _selectWorkspace(WorkspaceModel workspace) {
    setState(() {
      _selectedWorkspaceId = workspace.id;
      _channels = [];
      _channelError = null;
    });

    _loadChannels(workspace.id);
  }

  Widget _buildWorkspaceCard(WorkspaceModel workspace) {
    final selected = _selectedWorkspaceId == workspace.id;

    return Card(
      margin: const EdgeInsets.only(bottom: 14),
      color: _surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(17),
        side: BorderSide(
          color: selected ? _accent : _border,
          width: selected ? 1.5 : 1,
        ),
      ),
      child: Column(
        children: [
          ListTile(
            contentPadding: const EdgeInsets.symmetric(
              horizontal: 18,
              vertical: 12,
            ),
            leading: CircleAvatar(
              radius: 23,
              backgroundColor: const Color(0xFF30263F),
              child: Text(
                workspace.name.isNotEmpty
                    ? workspace.name[0].toUpperCase()
                    : '?',
                style: const TextStyle(
                  color: _accent,
                  fontWeight: FontWeight.bold,
                  fontSize: 17,
                ),
              ),
            ),
            title: Text(
              workspace.name,
              style: const TextStyle(
                color: _text,
                fontWeight: FontWeight.w700,
                fontSize: 16,
              ),
            ),
            subtitle: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (workspace.description != null &&
                    workspace.description!.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: Text(
                      workspace.description!,
                      style: const TextStyle(color: _muted),
                    ),
                  ),
                const SizedBox(height: 8),
                Text(
                  'Role: ${workspace.role}',
                  style: const TextStyle(
                    color: _accent,
                    fontWeight: FontWeight.w600,
                    fontSize: 12,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  '${workspace.memberCount} team members',
                  style: const TextStyle(
                    color: _muted,
                    fontSize: 12,
                  ),
                ),
              ],
            ),
            trailing: Icon(
              selected
                  ? Icons.check_circle_rounded
                  : Icons.arrow_forward_ios_rounded,
              color: _accent,
              size: selected ? 23 : 17,
            ),
            onTap: () => _selectWorkspace(workspace),
          ),
          const Divider(height: 1, color: _border),
          Padding(
            padding: const EdgeInsets.only(
              left: 12,
              right: 12,
              bottom: 5,
              top: 4,
            ),
            child: Row(
              children: [
                const Spacer(),
                TextButton.icon(
                  onPressed: () => _confirmLeaveWorkspace(workspace),
                  style: TextButton.styleFrom(
                    foregroundColor: _danger,
                  ),
                  icon: const Icon(Icons.exit_to_app_rounded, size: 18),
                  label: const Text('Exit group'),
                ),
                if (workspace.role.toLowerCase() == 'owner')
                  IconButton(
                    tooltip: 'Delete group',
                    onPressed: () => _confirmDeleteWorkspace(workspace),
                    icon: const Icon(Icons.delete_outline_rounded),
                    color: _danger,
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildWorkspaceSection() {
    if (_loading) {
      return const Padding(
        padding: EdgeInsets.all(30),
        child: Center(
          child: CircularProgressIndicator(color: _accent),
        ),
      );
    }

    if (_error != null) {
      return _messageCard(
        icon: Icons.error_outline,
        message: _error!,
        action: OutlinedButton.icon(
          onPressed: _loadWorkspaces,
          icon: const Icon(Icons.refresh),
          label: const Text('Retry'),
        ),
      );
    }

    if (_workspaces.isEmpty) {
      return _messageCard(
        icon: Icons.workspaces_outline,
        message: 'No workspaces yet',
        subtitle: 'Create your first workspace to start collaborating.',
      );
    }

    return Column(
      children: _workspaces.map(_buildWorkspaceCard).toList(),
    );
  }

  // -------------------------------------------------------
  // SHARED UI
  // -------------------------------------------------------

  Widget _messageCard({
    required IconData icon,
    required String message,
    String? subtitle,
    Widget? action,
  }) {
    return Card(
      color: _surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: const BorderSide(color: _border),
      ),
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          children: [
            Icon(icon, size: 40, color: _accent),
            const SizedBox(height: 12),
            Text(
              message,
              textAlign: TextAlign.center,
              style: const TextStyle(
                color: _text,
                fontWeight: FontWeight.w600,
              ),
            ),
            if (subtitle != null) ...[
              const SizedBox(height: 7),
              Text(
                subtitle,
                textAlign: TextAlign.center,
                style: const TextStyle(color: _muted),
              ),
            ],
            if (action != null) ...[
              const SizedBox(height: 12),
              action,
            ],
          ],
        ),
      ),
    );
  }

  // -------------------------------------------------------
  // EXIT AND DELETE WORKSPACE
  // -------------------------------------------------------

  Future<void> _confirmLeaveWorkspace(WorkspaceModel workspace) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) {
        return AlertDialog(
          title: const Text('Exit group?'),
          content: Text(
            'Are you sure you want to leave ${workspace.name}? '
            'You will lose access to its channels.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: Colors.red.shade700,
              ),
              onPressed: () => Navigator.pop(dialogContext, true),
              child: const Text('Exit group'),
            ),
          ],
        );
      },
    );

    if (confirmed != true || !mounted) return;

    try {
      await WorkspaceService.leaveWorkspace(
        workspaceId: workspace.id,
      );

      if (!mounted) return;

      setState(() {
        _workspaces.removeWhere((item) => item.id == workspace.id);

        if (_selectedWorkspaceId == workspace.id) {
          _selectedWorkspaceId = null;
          _channels = [];
          _channelError = null;
        }
      });

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('You left ${workspace.name}.')),
      );

      await _loadWorkspaces();
    } catch (e) {
      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(e.toString())),
      );
    }
  }

  Future<void> _confirmDeleteWorkspace(WorkspaceModel workspace) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Delete group?'),
        content: Text(
          'Permanently delete ${workspace.name} and its channels and messages? '
          'This cannot be undone.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: Colors.red),
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Delete group'),
          ),
        ],
      ),
    );

    if (confirmed != true || !mounted) return;

    try {
      await WorkspaceService.deleteWorkspace(workspaceId: workspace.id);

      if (!mounted) return;

      setState(() {
        _workspaces.removeWhere((w) => w.id == workspace.id);

        if (_selectedWorkspaceId == workspace.id) {
          _selectedWorkspaceId = null;
          _channels = [];
          _channelError = null;
        }
      });

      await _loadWorkspaces();

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Group deleted.')),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(e.toString())),
        );
      }
    }
  }

  // -------------------------------------------------------
  // CHANNEL MEMBERS
  // -------------------------------------------------------

  Future<void> _showAddChannelMemberDialog(ChannelModel channel) async {
    final formKey = GlobalKey<FormState>();
    String email = '';

    final enteredEmail = await showDialog<String>(
      context: context,
      builder: (dialogContext) {
        return AlertDialog(
          title: Text('Add member to #${channel.name}'),
          content: Form(
            key: formKey,
            child: TextFormField(
              autofocus: true,
              maxLength: 254,
              decoration: const InputDecoration(
                labelText: 'Member Gmail / Email',
                hintText: 'Example: madhu@gmail.com',
                border: OutlineInputBorder(),
                prefixIcon: Icon(Icons.email_outlined),
              ),
              onChanged: (value) {
                email = value.trim();
              },
              validator: (value) {
                if (value == null || value.trim().isEmpty) {
                  return 'Enter an email address.';
                }

                final emailPattern = RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$');

                if (!emailPattern.hasMatch(value.trim())) {
                  return 'Enter a valid email address.';
                }

                return null;
              },
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () {
                if (formKey.currentState!.validate()) {
                  Navigator.pop(dialogContext, email);
                }
              },
              child: const Text('Add to channel'),
            ),
          ],
        );
      },
    );

    if (enteredEmail != null && enteredEmail.isNotEmpty && mounted) {
      await _addChannelMember(channel, enteredEmail);
    }
  }

  Future<void> _addChannelMember(
    ChannelModel channel,
    String email,
  ) async {
    setState(() => _addingMember = true);

    try {
      final result = await ChannelService.addMember(
        workspaceId: channel.workspaceId,
        channelId: channel.id,
        email: email,
      );

      if (!mounted) return;

      setState(() => _addingMember = false);

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            '${result['username'] ?? email} added to #${channel.name}.',
          ),
          backgroundColor: Colors.green,
        ),
      );

      await _loadChannels(channel.workspaceId);
    } catch (e) {
      if (!mounted) return;

      setState(() => _addingMember = false);

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(e.toString())),
      );
    }
  }

  Future<void> _showChannelMembers(ChannelModel channel) async {
    try {
      final members = await ChannelService.getMembers(
        workspaceId: channel.workspaceId,
        channelId: channel.id,
      );

      if (!mounted) return;

      final isOwner = _workspaces.any(
        (w) =>
            w.id == channel.workspaceId &&
            w.role.toLowerCase() == 'owner',
      );

      await showDialog<void>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: Text('#${channel.name} members'),
          content: SizedBox(
            width: 420,
            child: members.isEmpty
                ? const Text('No members in this channel.')
                : ListView.separated(
                    shrinkWrap: true,
                    itemCount: members.length,
                    separatorBuilder: (_, __) => const Divider(height: 1),
                    itemBuilder: (context, index) {
                      final member = members[index];
                      final display =
                          (member['display_name'] ??
                                  member['username'] ??
                                  'Member')
                              .toString();

                      return ListTile(
                        contentPadding: EdgeInsets.zero,
                        title: Text(display),
                        subtitle: Text('@${member['username'] ?? ''}'),
                        trailing: isOwner
                            ? IconButton(
                                tooltip: 'Remove from channel',
                                icon: const Icon(
                                  Icons.person_remove_alt_1,
                                  color: _danger,
                                ),
                                onPressed: () async {
                                  final ok = await showDialog<bool>(
                                    context: dialogContext,
                                    builder: (c) => AlertDialog(
                                      title: const Text('Remove member?'),
                                      content: Text(
                                        'Remove $display from #${channel.name}?',
                                      ),
                                      actions: [
                                        TextButton(
                                          onPressed: () =>
                                              Navigator.pop(c, false),
                                          child: const Text('Cancel'),
                                        ),
                                        FilledButton(
                                          onPressed: () =>
                                              Navigator.pop(c, true),
                                          child: const Text('Remove'),
                                        ),
                                      ],
                                    ),
                                  );

                                  if (ok != true) return;

                                  try {
                                    await ChannelService.removeMember(
                                      workspaceId: channel.workspaceId,
                                      channelId: channel.id,
                                      userId: member['id'].toString(),
                                    );

                                    if (dialogContext.mounted) {
                                      Navigator.pop(dialogContext);
                                    }

                                    if (mounted) {
                                      await _showChannelMembers(channel);
                                    }
                                  } catch (e) {
                                    if (mounted) {
                                      ScaffoldMessenger.of(context)
                                          .showSnackBar(
                                        SnackBar(content: Text(e.toString())),
                                      );
                                    }
                                  }
                                },
                              )
                            : null,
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
      );
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(e.toString())),
        );
      }
    }
  }

  Future<void> _leaveChannel(ChannelModel channel) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Leave channel?'),
        content: Text('Are you sure you want to leave #${channel.name}?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Leave'),
          ),
        ],
      ),
    );

    if (confirmed != true) return;

    try {
      await ChannelService.leaveChannel(
        workspaceId: channel.workspaceId,
        channelId: channel.id,
      );

      if (!mounted) return;

      await _loadChannels(channel.workspaceId);

      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('You left #${channel.name}.')),
      );
    } catch (e) {
      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(e.toString())),
      );
    }
  }

  // -------------------------------------------------------
  // CHANNELS
  // -------------------------------------------------------

  Future<void> _loadChannels(String workspaceId) async {
    setState(() {
      _loadingChannels = true;
      _channelError = null;
    });

    try {
      final result = await ChannelService.getChannels(workspaceId);

      if (!mounted || _selectedWorkspaceId != workspaceId) return;

      setState(() {
        _channels = result;
        _loadingChannels = false;
      });
    } catch (e) {
      if (!mounted || _selectedWorkspaceId != workspaceId) return;

      setState(() {
        _loadingChannels = false;
        _channelError = e.toString();
      });
    }
  }

  Future<void> _showCreateChannelDialog() async {
    final workspaceId = _selectedWorkspaceId;
    if (workspaceId == null) return;

    final nameController = TextEditingController();
    final descriptionController = TextEditingController();
    final formKey = GlobalKey<FormState>();

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) {
        return AlertDialog(
          title: const Text('Create channel'),
          content: Form(
            key: formKey,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextFormField(
                    controller: nameController,
                    maxLength: 80,
                    decoration: const InputDecoration(
                      labelText: 'Channel name',
                      hintText: 'Example: general',
                      helperText: 'Use letters, numbers, _ or -',
                      border: OutlineInputBorder(),
                    ),
                    validator: (value) {
                      final name = value?.trim() ?? '';

                      if (name.length < 2) {
                        return 'Enter at least 2 characters.';
                      }

                      if (!RegExp(r'^[a-zA-Z0-9_-]+$').hasMatch(name)) {
                        return 'Only letters, numbers, _ and - allowed.';
                      }

                      return null;
                    },
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: descriptionController,
                    maxLength: 1000,
                    maxLines: 3,
                    decoration: const InputDecoration(
                      labelText: 'Description (optional)',
                      border: OutlineInputBorder(),
                    ),
                  ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () {
                if (formKey.currentState!.validate()) {
                  Navigator.pop(dialogContext, true);
                }
              },
              child: const Text('Create'),
            ),
          ],
        );
      },
    );

    if (confirmed == true && mounted) {
      await _createChannel(
        workspaceId: workspaceId,
        name: nameController.text,
        description: descriptionController.text,
      );
    }

    nameController.dispose();
    descriptionController.dispose();
  }

  Future<void> _createChannel({
    required String workspaceId,
    required String name,
    required String description,
  }) async {
    setState(() => _creatingChannel = true);

    try {
      final channel = await ChannelService.createChannel(
        workspaceId: workspaceId,
        name: name,
        description: description,
      );

      if (!mounted) return;

      if (_selectedWorkspaceId == workspaceId) {
        setState(() {
          _channels = [channel, ..._channels];
          _creatingChannel = false;
        });
      } else {
        setState(() => _creatingChannel = false);
      }

      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Channel created successfully.')),
      );
    } catch (e) {
      if (!mounted) return;

      setState(() => _creatingChannel = false);

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(e.toString())),
      );
    }
  }

  Widget _buildChannelSection() {
    if (_selectedWorkspaceId == null) {
      return const SizedBox.shrink();
    }

    if (_loadingChannels) {
      return const Padding(
        padding: EdgeInsets.all(24),
        child: Center(
          child: CircularProgressIndicator(color: _accent),
        ),
      );
    }

    if (_channelError != null) {
      return _messageCard(
        icon: Icons.error_outline,
        message: _channelError!,
        action: OutlinedButton.icon(
          onPressed: () => _loadChannels(_selectedWorkspaceId!),
          icon: const Icon(Icons.refresh),
          label: const Text('Retry'),
        ),
      );
    }

    if (_channels.isEmpty) {
      return _messageCard(
        icon: Icons.tag,
        message: 'No channels yet',
        subtitle: 'Create a channel to start conversations in this workspace.',
      );
    }

    return Column(
      children: _channels.map((channel) {
        final isOwner = _workspaces.any(
          (workspace) =>
              workspace.id == _selectedWorkspaceId &&
              workspace.role.toLowerCase() == 'owner',
        );

        return Card(
          margin: const EdgeInsets.only(bottom: 10),
          color: _surface,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(15),
            side: const BorderSide(color: _border),
          ),
          child: ListTile(
            contentPadding: const EdgeInsets.symmetric(
              horizontal: 16,
              vertical: 8,
            ),
            leading: Container(
              width: 42,
              height: 42,
              decoration: BoxDecoration(
                color: const Color(0xFF30263F),
                borderRadius: BorderRadius.circular(13),
              ),
              child: const Icon(Icons.tag, color: _accent),
            ),
            title: Text(
              channel.name,
              style: const TextStyle(
                color: _text,
                fontWeight: FontWeight.w700,
              ),
            ),
            subtitle: Text(
              channel.description != null &&
                      channel.description!.isNotEmpty
                  ? channel.description!
                  : 'Members-only channel',
              style: const TextStyle(color: _muted, fontSize: 12),
            ),
            trailing: PopupMenuButton<String>(
              tooltip: 'Channel options',
              color: _surfaceLight,
              icon: const Icon(Icons.more_horiz, color: _muted),
              onSelected: (value) {
                if (value == 'members') {
                  _showChannelMembers(channel);
                } else if (value == 'add' && isOwner) {
                  _showAddChannelMemberDialog(channel);
                } else if (value == 'leave') {
                  _leaveChannel(channel);
                }
              },
              itemBuilder: (context) => [
                const PopupMenuItem(
                  value: 'members',
                  child: Row(
                    children: [
                      Icon(Icons.groups_outlined, color: _accent),
                      SizedBox(width: 10),
                      Text('View members'),
                    ],
                  ),
                ),
                if (isOwner)
                  const PopupMenuItem(
                    value: 'add',
                    child: Row(
                      children: [
                        Icon(Icons.person_add_alt_1, color: _accent),
                        SizedBox(width: 10),
                        Text('Add members'),
                      ],
                    ),
                  ),
                const PopupMenuItem(
                  value: 'leave',
                  child: Row(
                    children: [
                      Icon(Icons.exit_to_app, color: _danger),
                      SizedBox(width: 10),
                      Text('Leave channel'),
                    ],
                  ),
                ),
              ],
            ),
            onTap: () {
              Navigator.of(context).push(
                MaterialPageRoute(
                  builder: (_) => ChannelChatScreen(
                    channelId: channel.id,
                    workspaceId: channel.workspaceId,
                    channelName: channel.name,
                    currentUserId: widget.user.id,
                    currentUserDisplayName: widget.user.displayName,
                  ),
                ),
              );
            },
          ),
        );
      }).toList(),
    );
  }

  // -------------------------------------------------------
  // DIRECT MESSAGES
  // -------------------------------------------------------

  Future<void> _openDirectMessage(
    Map<String, dynamic> conversation, {
    Map<String, dynamic>? fallbackUser,
  }) async {
    final otherUser = conversation['other_user'] is Map
        ? Map<String, dynamic>.from(conversation['other_user'])
        : fallbackUser ?? {};

    final conversationId = conversation['id']?.toString();
    final username = otherUser['username']?.toString() ?? '';
    final displayName =
        otherUser['display_name']?.toString() ?? username;

    if (conversationId == null || conversationId.isEmpty) return;

    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => DirectChatScreen(
          conversationId: conversationId,
          otherUsername: username,
          otherDisplayName: displayName,
          currentUserId: widget.user.id,
          currentUserDisplayName: widget.user.displayName,
        ),
      ),
    );

    _loadDirectMessages();
  }

  Future<void> _showNewDirectMessageDialog() async {
    String currentQuery = '';
    bool searching = false;
    List<Map<String, dynamic>> results = [];
    String? searchError;

    final selectedUser = await showDialog<Map<String, dynamic>>(
      context: context,
      builder: (dialogContext) {
        return StatefulBuilder(
          builder: (context, setDialogState) {
            return AlertDialog(
              title: const Text('New direct message'),
              content: SizedBox(
                width: 400,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    TextField(
                      autofocus: true,
                      decoration: const InputDecoration(
                        hintText: 'Search by username or name',
                        prefixIcon: Icon(Icons.search),
                        border: OutlineInputBorder(),
                      ),
                      onChanged: (value) async {
                        final query = value.trim();
                        currentQuery = query;

                        if (query.length < 2) {
                          setDialogState(() {
                            results = [];
                            searching = false;
                            searchError = null;
                          });
                          return;
                        }

                        setDialogState(() {
                          searching = true;
                          searchError = null;
                        });

                        try {
                          final found = await DmService.searchUsers(query);

                          if (!dialogContext.mounted ||
                              currentQuery != query) {
                            return;
                          }

                          setDialogState(() {
                            results = found;
                            searching = false;
                          });
                        } catch (e) {
                          if (!dialogContext.mounted ||
                              currentQuery != query) {
                            return;
                          }

                          setDialogState(() {
                            searching = false;
                            searchError = e.toString();
                          });
                        }
                      },
                    ),
                    const SizedBox(height: 12),
                    if (searching)
                      const Padding(
                        padding: EdgeInsets.all(16),
                        child: CircularProgressIndicator(color: _accent),
                      )
                    else if (searchError != null)
                      Text(
                        searchError!,
                        style: const TextStyle(color: _danger),
                      )
                    else if (currentQuery.length < 2)
                      const Text(
                        'Enter at least 2 characters to search.',
                        style: TextStyle(color: _muted),
                      )
                    else if (results.isEmpty)
                      const Text(
                        'No users found.',
                        style: TextStyle(color: _muted),
                      )
                    else
                      SizedBox(
                        height: 250,
                        child: ListView.builder(
                          shrinkWrap: true,
                          itemCount: results.length,
                          itemBuilder: (context, index) {
                            final user = results[index];
                            final username =
                                user['username']?.toString() ?? '';
                            final displayName =
                                user['display_name']?.toString() ??
                                    username;

                            return ListTile(
                              leading: const CircleAvatar(
                                backgroundColor: Color(0xFF30263F),
                                child: Icon(
                                  Icons.person_outline,
                                  color: _accent,
                                ),
                              ),
                              title: Text(displayName),
                              subtitle: Text('@$username'),
                              onTap: () {
                                Navigator.pop(dialogContext, user);
                              },
                            );
                          },
                        ),
                      ),
                  ],
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(dialogContext),
                  child: const Text('Cancel'),
                ),
              ],
            );
          },
        );
      },
    );

    if (selectedUser == null || !mounted) return;

    try {
      final conversation = await DmService.startConversation(
        selectedUser['username'].toString(),
      );

      if (!mounted) return;

      final conversationId = conversation['id']?.toString();

      if (conversationId == null || conversationId.isEmpty) {
        throw Exception('Conversation ID was not returned.');
      }

      await _loadDirectMessages();

      if (!mounted) return;

      await _openDirectMessage(
        {
          'id': conversationId,
          'other_user': selectedUser,
        },
        fallbackUser: selectedUser,
      );
    } catch (e) {
      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Could not open conversation: $e')),
      );
    }
  }

  Widget _buildDirectMessagesSection() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            const Expanded(
              child: Text(
                'Direct Messages',
                style: TextStyle(
                  color: _text,
                  fontSize: 21,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            TextButton.icon(
              onPressed: _showNewDirectMessageDialog,
              icon: const Icon(Icons.add_rounded),
              label: const Text('New message'),
            ),
          ],
        ),
        const SizedBox(height: 12),
        if (_loadingDirectMessages)
          const Center(
            child: Padding(
              padding: EdgeInsets.all(20),
              child: CircularProgressIndicator(color: _accent),
            ),
          )
        else if (_directMessageError != null)
          _messageCard(
            icon: Icons.error_outline,
            message: _directMessageError!,
            action: TextButton(
              onPressed: _loadDirectMessages,
              child: const Text('Retry'),
            ),
          )
        else if (_directMessages.isEmpty)
          InkWell(
            borderRadius: BorderRadius.circular(16),
            onTap: _showNewDirectMessageDialog,
            child: _messageCard(
              icon: Icons.chat_bubble_outline_rounded,
              message: 'No direct messages yet',
              subtitle: 'Start a conversation with someone.',
            ),
          )
        else
          Card(
            color: _surface,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(16),
              side: const BorderSide(color: _border),
            ),
            child: Column(
              children: _directMessages.map((conversation) {
                final otherUser = conversation['other_user'] is Map
                    ? Map<String, dynamic>.from(
                        conversation['other_user'],
                      )
                    : <String, dynamic>{};

                final username =
                    otherUser['username']?.toString() ?? '';
                final displayName =
                    otherUser['display_name']?.toString() ?? username;

                return ListTile(
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 17,
                    vertical: 5,
                  ),
                  leading: CircleAvatar(
                    backgroundColor: const Color(0xFF30263F),
                    child: Text(
                      displayName.isNotEmpty
                          ? displayName[0].toUpperCase()
                          : '?',
                      style: const TextStyle(
                        color: _accent,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  title: Text(
                    displayName,
                    style: const TextStyle(
                      color: _text,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  subtitle: Text(
                    '@$username',
                    style: const TextStyle(color: _muted),
                  ),
                  trailing: const Icon(
                    Icons.arrow_forward_ios_rounded,
                    size: 15,
                    color: _muted,
                  ),
                  onTap: () => _openDirectMessage(conversation),
                );
              }).toList(),
            ),
          ),
      ],
    );
  }

  // -------------------------------------------------------
  // MAIN UI
  // -------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    final selectedWorkspace = _workspaces.where(
      (w) => w.id == _selectedWorkspaceId,
    );

    final selectedWorkspaceName = selectedWorkspace.isEmpty
        ? ''
        : selectedWorkspace.first.name;

    return Scaffold(
      backgroundColor: _bg,
      appBar: AppBar(
        backgroundColor: const Color(0xFF111117),
        foregroundColor: _text,
        elevation: 0,
        title: Row(
          children: [
            const Icon(
              Icons.blur_on_rounded,
              color: _accent,
              size: 27,
            ),
            const SizedBox(width: 10),
            const Text(
              'eunoia',
              style: TextStyle(
                fontSize: 23,
                fontWeight: FontWeight.w700,
                letterSpacing: -0.7,
              ),
            ),
          ],
        ),
        actions: [
          IconButton(
            tooltip: 'Log out',
            onPressed: widget.onLogout,
            icon: const Icon(Icons.logout_rounded),
          ),
          const SizedBox(width: 8),
        ],
      ),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 900),
          child: ListView(
            padding: const EdgeInsets.symmetric(
              horizontal: 22,
              vertical: 26,
            ),
            children: [
              Container(
                padding: const EdgeInsets.all(24),
                decoration: BoxDecoration(
                  color: _surface,
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(color: _border),
                ),
                child: Row(
                  children: [
                    Container(
                      width: 58,
                      height: 58,
                      decoration: BoxDecoration(
                        color: const Color(0xFF30263F),
                        borderRadius: BorderRadius.circular(17),
                      ),
                      child: const Icon(
                        Icons.person_outline_rounded,
                        size: 32,
                        color: _accent,
                      ),
                    ),
                    const SizedBox(width: 17),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Welcome back, ${widget.user.displayName}',
                            style: const TextStyle(
                              color: _text,
                              fontSize: 20,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          const SizedBox(height: 5),
                          Text(
                            '@${widget.user.username}',
                            style: const TextStyle(
                              color: _accent,
                              fontSize: 14,
                            ),
                          ),
                          const SizedBox(height: 3),
                          Text(
                            widget.user.email,
                            style: const TextStyle(
                              color: _muted,
                              fontSize: 13,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 30),
              _buildDirectMessagesSection(),
              const SizedBox(height: 32),
              Row(
                children: [
                  const Expanded(
                    child: Text(
                      'Your workspaces',
                      style: TextStyle(
                        color: _text,
                        fontSize: 21,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  FilledButton.icon(
                    onPressed:
                        _creating ? null : _showCreateWorkspaceDialog,
                    icon: const Icon(Icons.add_rounded),
                    label: const Text('Create'),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              if (_creating) const LinearProgressIndicator(),
              _buildWorkspaceSection(),
              if (_selectedWorkspaceId != null) ...[
                const SizedBox(height: 32),
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        'Channels in $selectedWorkspaceName',
                        style: const TextStyle(
                          color: _text,
                          fontSize: 21,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    FilledButton.icon(
                      onPressed: _creatingChannel
                          ? null
                          : _showCreateChannelDialog,
                      icon: const Icon(Icons.add_rounded),
                      label: const Text('Create'),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                if (_creatingChannel) const LinearProgressIndicator(),
                _buildChannelSection(),
                const SizedBox(height: 12),
                Center(
                  child: TextButton.icon(
                    onPressed: () =>
                        _loadChannels(_selectedWorkspaceId!),
                    icon: const Icon(Icons.refresh_rounded),
                    label: const Text('Refresh channels'),
                  ),
                ),
              ],
              const SizedBox(height: 24),
              Center(
                child: TextButton.icon(
                  onPressed: _loadWorkspaces,
                  icon: const Icon(Icons.refresh_rounded),
                  label: const Text('Refresh workspaces'),
                ),
              ),
              const SizedBox(height: 30),
            ],
          ),
        ),
      ),
    );
  }
}
