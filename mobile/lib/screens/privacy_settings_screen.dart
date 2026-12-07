import 'package:flutter/material.dart';
import '../services/privacy_service.dart';

class PrivacySettingsScreen extends StatefulWidget {
  const PrivacySettingsScreen({super.key});

  @override
  State<PrivacySettingsScreen> createState() =>
      _PrivacySettingsScreenState();
}

class _PrivacySettingsScreenState extends State<PrivacySettingsScreen> {
  bool _loading = true;
  bool _saving = false;
  bool _analysisEnabled = false;
  int _retentionDays = 30;
  String? _error;

  static const List<int> _retentionOptions = [
    7, 30, 60, 90, 180, 365
  ];

  @override
  void initState() {
    super.initState();
    _loadPreferences();
  }

  Future<void> _loadPreferences() async {
    setState(() {
      _loading = true;
      _error = null;
    });

    try {
      final data = await PrivacyService.getPreferences();
      if (!mounted) return;

      setState(() {
        _analysisEnabled = data['analysis_enabled'] == true;
        final days = data['retention_days'];
        _retentionDays = days is int ? days : 30;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.toString();
        _loading = false;
      });
    }
  }

  Future<void> _savePreferences() async {
    setState(() {
      _saving = true;
      _error = null;
    });

    try {
      await PrivacyService.updatePreferences(
        analysisEnabled: _analysisEnabled,
        retentionDays: _retentionDays,
      );

      if (!mounted) return;

      setState(() => _saving = false);

      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Privacy preferences saved.')),
      );
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = e.toString();
      });
    }
  }

  Future<void> _toggleAnalysis(bool value) async {
    if (!value && _analysisEnabled) {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Turn off AI analysis?'),
          content: const Text(
            'Turning this off stops future AI analysis. '
            'Previously saved insights remain available; your messages are unchanged.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Turn off'),
            ),
          ],
        ),
      );

      if (confirmed != true || !mounted) return;
    }

    setState(() => _analysisEnabled = value);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Privacy Settings')),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : RefreshIndicator(
              onRefresh: _loadPreferences,
              child: ListView(
                padding: const EdgeInsets.all(20),
                children: [
                  const Icon(Icons.shield_outlined, size: 48),
                  const SizedBox(height: 16),
                  Text(
                    'Your privacy matters',
                    style: Theme.of(context).textTheme.headlineSmall,
                  ),
                  const SizedBox(height: 8),
                  const Text(
                    'Control whether Eunoia analyses your conversations '
                    'to provide private emotional insights.',
                  ),
                  const SizedBox(height: 24),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('AI conversation analysis'),
                    subtitle: const Text(
                      'Analyse your messages for emotion, toxicity '
                      'and conversation tension.',
                    ),
                    value: _analysisEnabled,
                    onChanged: _saving ? null : _toggleAnalysis,
                  ),
                  const Divider(),
                  const SizedBox(height: 12),
                  const Text(
                    'Insight retention',
                    style: TextStyle(fontWeight: FontWeight.bold),
                  ),
                  const SizedBox(height: 8),
                  const Text(
                    'Choose how long your AI insights are retained.',
                  ),
                  const SizedBox(height: 12),
                  DropdownButtonFormField<int>(
                    value: _retentionDays,
                    decoration: const InputDecoration(
                      border: OutlineInputBorder(),
                      labelText: 'Retention period',
                    ),
                    items: _retentionOptions.map((days) {
                      return DropdownMenuItem(
                        value: days,
                        child: Text('$days days'),
                      );
                    }).toList(),
                    onChanged: _saving
                        ? null
                        : (value) {
                            if (value != null) {
                              setState(() => _retentionDays = value);
                            }
                          },
                  ),
                  const SizedBox(height: 16),
                  const Text(
                    'Turning off AI analysis stops future analysis. '
                    'Existing insights are preserved; messages and account remain unchanged.',
                    style: TextStyle(fontSize: 12),
                  ),
                  if (_error != null) ...[
                    const SizedBox(height: 16),
                    Text(
                      _error!,
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.error,
                      ),
                    ),
                    TextButton(
                      onPressed: _loadPreferences,
                      child: const Text('Retry'),
                    ),
                  ],
                  const SizedBox(height: 24),
                  FilledButton.icon(
                    onPressed: _saving ? null : _savePreferences,
                    icon: _saving
                        ? const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                            ),
                          )
                        : const Icon(Icons.save_outlined),
                    label: Text(_saving ? 'Saving...' : 'Save preferences'),
                  ),
                ],
              ),
            ),
    );
  }
}
