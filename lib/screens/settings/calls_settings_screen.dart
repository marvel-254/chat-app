import 'package:flutter/material.dart';
import 'package:bro_chat/call/call_settings.dart';

/// Settings page for call preferences including noise suppression and background blur.
class CallsSettingsScreen extends StatefulWidget {
  const CallsSettingsScreen({super.key});

  @override
  State<CallsSettingsScreen> createState() => _CallsSettingsScreenState();
}

class _CallsSettingsScreenState extends State<CallsSettingsScreen> {
  bool _noiseSuppression = true;
  bool _backgroundBlur = true;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _loadSettings();
  }

  Future<void> _loadSettings() async {
    final settings = await CallSettings.load();
    if (!mounted) return;
    setState(() {
      _noiseSuppression = settings.noiseSuppression;
      _backgroundBlur = settings.backgroundBlur;
      _loading = false;
    });
  }

  Future<void> _saveSettings() async {
    await CallSettings.save(
      noiseSuppression: _noiseSuppression,
      backgroundBlur: _backgroundBlur,
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return Scaffold(
        appBar: AppBar(title: const Text('Calls')),
        body: const Center(child: CircularProgressIndicator()),
      );
    }

    return Scaffold(
      appBar: AppBar(title: const Text('Calls')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          _SectionHeader('Audio'),
          Card(
            child: SwitchListTile(
              title: const Text('Noise Suppression'),
              subtitle: const Text(
                'Reduce background noise during calls.',
              ),
              value: _noiseSuppression,
              onChanged: (v) {
                setState(() => _noiseSuppression = v);
                _saveSettings();
              },
            ),
          ),
          const SizedBox(height: 16),
          _SectionHeader('Video'),
          Card(
            child: SwitchListTile(
              title: const Text('Background Blur'),
              subtitle: const Text(
                'Blur your background during video calls for privacy.',
              ),
              value: _backgroundBlur,
              onChanged: (v) {
                setState(() => _backgroundBlur = v);
                _saveSettings();
              },
            ),
          ),
        ],
      ),
    );
  }
}

class _SectionHeader extends StatelessWidget {
  const _SectionHeader(this.text);
  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Text(
        text,
        style: Theme.of(context).textTheme.titleSmall?.copyWith(
              fontWeight: FontWeight.w600,
              letterSpacing: 0.5,
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
      ),
    );
  }
}
