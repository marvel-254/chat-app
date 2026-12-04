import 'package:flutter/material.dart';

import '../../theme/app_colors.dart' as app_colors;
import '../services/admin_service.dart';

class CreateProviderDialog extends StatefulWidget {
  const CreateProviderDialog({
    super.key,
    required this.service,
    required this.onSuccess,
  });

  final AdminService service;
  final VoidCallback onSuccess;

  @override
  State<CreateProviderDialog> createState() => _CreateProviderDialogState();
}

class _CreateProviderDialogState extends State<CreateProviderDialog> {
  final _formKey = GlobalKey<FormState>();
  final _nameController = TextEditingController();
  final _endpointUrlController = TextEditingController();
  final _modelNameController = TextEditingController();
  final _apiKeyController = TextEditingController();
  final _quotaLimitController = TextEditingController(text: '10000');
  final _priorityController = TextEditingController(text: '100');
  String _selectedProviderType = 'dahl';
  bool _enabled = true;
  bool _submitting = false;
  String? _notice;

  @override
  void dispose() {
    _nameController.dispose();
    _endpointUrlController.dispose();
    _modelNameController.dispose();
    _apiKeyController.dispose();
    _quotaLimitController.dispose();
    _priorityController.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate()) return;

    setState(() => _submitting = true);

    try {
      final result = await widget.service.createProvider(
        provider: _selectedProviderType,
        name: _nameController.text.trim(),
        endpointUrl: _endpointUrlController.text.trim(),
        modelName: _modelNameController.text.trim(),
        apiKey: _apiKeyController.text.trim(),
        enabled: _enabled,
        quotaLimit: int.parse(_quotaLimitController.text.trim()),
        priority: int.parse(_priorityController.text.trim()),
      );

      if (mounted) {
        if (result.success) {
          Navigator.of(context).pop();
          widget.onSuccess();
        } else {
          setState(() => _notice = result.message ?? 'Creation failed');
        }
      }
    } catch (e) {
      if (mounted) setState(() => _notice = 'Error: $e');
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Add Provider'),
      content: SizedBox(
        width: 480,
        child: SingleChildScrollView(
          child: Form(
            key: _formKey,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (_notice != null) ...[
                  _InlineMessage(message: _notice!, success: false),
                  const SizedBox(height: 16),
                ],
                DropdownButtonFormField<String>(
                  initialValue: _selectedProviderType,
                  decoration: const InputDecoration(
                    labelText: 'Provider Type',
                    prefixIcon: Icon(Icons.bolt),
                  ),
                  items: const [
                    DropdownMenuItem(value: 'dahl', child: Text('Dahl (inference.dahl.global)')),
                    DropdownMenuItem(value: 'openai', child: Text('OpenAI')),
                    DropdownMenuItem(value: 'anthropic', child: Text('Anthropic')),
                    DropdownMenuItem(value: 'custom', child: Text('Custom')),
                  ],
                  onChanged: (v) => setState(() => _selectedProviderType = v ?? 'dahl'),
                ),
                const SizedBox(height: 16),
                TextFormField(
                  controller: _nameController,
                  decoration: const InputDecoration(
                    labelText: 'Display Name',
                    prefixIcon: Icon(Icons.label),
                  ),
                  validator: (v) => v?.trim().isEmpty ?? true ? 'Required' : null,
                ),
                const SizedBox(height: 16),
                TextFormField(
                  controller: _endpointUrlController,
                  decoration: const InputDecoration(
                    labelText: 'Endpoint URL',
                    prefixIcon: Icon(Icons.link),
                    hintText: 'https://...',
                  ),
                  validator: (v) {
                    if (v?.trim().isEmpty ?? true) return 'Required';
                    final url = v!.trim();
                    if (!url.startsWith('http://') && !url.startsWith('https://')) {
                      return 'Must start with http:// or https://';
                    }
                    return null;
                  },
                ),
                const SizedBox(height: 16),
                TextFormField(
                  controller: _modelNameController,
                  decoration: const InputDecoration(
                    labelText: 'Model Name',
                    prefixIcon: Icon(Icons.memory),
                  ),
                  validator: (v) => v?.trim().isEmpty ?? true ? 'Required' : null,
                ),
                const SizedBox(height: 16),
                TextFormField(
                  controller: _apiKeyController,
                  obscureText: true,
                  decoration: const InputDecoration(
                    labelText: 'API Key',
                    prefixIcon: Icon(Icons.key),
                    helperText: 'Required for new providers.',
                  ),
                  validator: (v) {
                    if (v?.trim().isEmpty ?? true) return 'Required';
                    if (v!.trim().length < 16) return 'Key too short';
                    return null;
                  },
                ),
                const SizedBox(height: 16),
                Row(
                  children: [
                    Expanded(
                      child: TextFormField(
                        controller: _quotaLimitController,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(
                          labelText: 'Monthly Quota',
                          prefixIcon: Icon(Icons.speed),
                        ),
                        validator: (v) => int.tryParse(v ?? '') == null ? 'Invalid number' : null,
                      ),
                    ),
                    const SizedBox(width: 16),
                    Expanded(
                      child: TextFormField(
                        controller: _priorityController,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(
                          labelText: 'Priority (lower = higher)',
                          prefixIcon: Icon(Icons.priority_high),
                        ),
                        validator: (v) => int.tryParse(v ?? '') == null ? 'Invalid number' : null,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                SwitchListTile(
                  title: const Text('Enabled'),
                  value: _enabled,
                  onChanged: (v) => setState(() => _enabled = v),
                  contentPadding: EdgeInsets.zero,
                ),
              ],
            ),
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: _submitting ? null : () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: _submitting ? null : _submit,
          child: _submitting
              ? const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Text('Create Provider'),
        ),
      ],
    );
  }
}

class EditProviderDialog extends StatefulWidget {
  const EditProviderDialog({
    super.key,
    required this.provider,
    required this.service,
    required this.onSuccess,
  });

  final AiProvider provider;
  final AdminService service;
  final VoidCallback onSuccess;

  @override
  State<EditProviderDialog> createState() => _EditProviderDialogState();
}

class _EditProviderDialogState extends State<EditProviderDialog> {
  final _formKey = GlobalKey<FormState>();
  final _nameController = TextEditingController();
  final _endpointUrlController = TextEditingController();
  final _modelNameController = TextEditingController();
  final _apiKeyController = TextEditingController();
  final _quotaLimitController = TextEditingController();
  final _priorityController = TextEditingController();
  String _selectedProviderType = 'dahl';
  bool _enabled = true;
  bool _submitting = false;
  String? _notice;

  @override
  void initState() {
    super.initState();
    final p = widget.provider;
    _nameController.text = p.name;
    _endpointUrlController.text = p.endpointUrl;
    _modelNameController.text = p.modelName;
    _quotaLimitController.text = p.quotaLimit.toString();
    _priorityController.text = p.priority.toString();
    _selectedProviderType = p.provider;
    _enabled = p.enabled;
  }

  @override
  void dispose() {
    _nameController.dispose();
    _endpointUrlController.dispose();
    _modelNameController.dispose();
    _apiKeyController.dispose();
    _quotaLimitController.dispose();
    _priorityController.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate()) return;

    setState(() => _submitting = true);

    try {
      final result = await widget.service.updateProvider(
        providerId: widget.provider.id,
        name: _nameController.text.trim().isEmpty ? null : _nameController.text.trim(),
        endpointUrl: _endpointUrlController.text.trim().isEmpty ? null : _endpointUrlController.text.trim(),
        modelName: _modelNameController.text.trim().isEmpty ? null : _modelNameController.text.trim(),
        apiKey: _apiKeyController.text.trim().isEmpty ? null : _apiKeyController.text.trim(),
        enabled: _enabled,
        quotaLimit: int.parse(_quotaLimitController.text.trim()),
        priority: int.parse(_priorityController.text.trim()),
      );

      if (mounted) {
        if (result.success) {
          Navigator.of(context).pop();
          widget.onSuccess();
        } else {
          setState(() => _notice = result.message ?? 'Update failed');
        }
      }
    } catch (e) {
      if (mounted) setState(() => _notice = 'Error: $e');
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text('Edit ${widget.provider.name}'),
      content: SizedBox(
        width: 480,
        child: SingleChildScrollView(
          child: Form(
            key: _formKey,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (_notice != null) ...[
                  _InlineMessage(message: _notice!, success: false),
                  const SizedBox(height: 16),
                ],
                DropdownButtonFormField<String>(
                  initialValue: _selectedProviderType,
                  decoration: const InputDecoration(
                    labelText: 'Provider Type',
                    prefixIcon: Icon(Icons.bolt),
                  ),
                  items: const [
                    DropdownMenuItem(value: 'dahl', child: Text('Dahl (inference.dahl.global)')),
                    DropdownMenuItem(value: 'openai', child: Text('OpenAI')),
                    DropdownMenuItem(value: 'anthropic', child: Text('Anthropic')),
                    DropdownMenuItem(value: 'custom', child: Text('Custom')),
                  ],
                  onChanged: (v) => setState(() => _selectedProviderType = v ?? 'dahl'),
                ),
                const SizedBox(height: 16),
                TextFormField(
                  controller: _nameController,
                  decoration: const InputDecoration(
                    labelText: 'Display Name',
                    prefixIcon: Icon(Icons.label),
                  ),
                  validator: (v) => v?.trim().isEmpty ?? true ? 'Required' : null,
                ),
                const SizedBox(height: 16),
                TextFormField(
                  controller: _endpointUrlController,
                  decoration: const InputDecoration(
                    labelText: 'Endpoint URL',
                    prefixIcon: Icon(Icons.link),
                    hintText: 'https://...',
                  ),
                  validator: (v) {
                    if (v?.trim().isEmpty ?? true) return 'Required';
                    final url = v!.trim();
                    if (!url.startsWith('http://') && !url.startsWith('https://')) {
                      return 'Must start with http:// or https://';
                    }
                    return null;
                  },
                ),
                const SizedBox(height: 16),
                TextFormField(
                  controller: _modelNameController,
                  decoration: const InputDecoration(
                    labelText: 'Model Name',
                    prefixIcon: Icon(Icons.memory),
                  ),
                  validator: (v) => v?.trim().isEmpty ?? true ? 'Required' : null,
                ),
                const SizedBox(height: 16),
                TextFormField(
                  controller: _apiKeyController,
                  obscureText: true,
                  decoration: const InputDecoration(
                    labelText: 'API Key (leave blank to keep current)',
                    prefixIcon: Icon(Icons.key),
                    helperText: 'Write-only. Current key is not shown.',
                  ),
                  validator: (v) {
                    if (v != null && v.trim().isNotEmpty && v.trim().length < 16) return 'Key too short';
                    return null;
                  },
                ),
                const SizedBox(height: 16),
                Row(
                  children: [
                    Expanded(
                      child: TextFormField(
                        controller: _quotaLimitController,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(
                          labelText: 'Monthly Quota',
                          prefixIcon: Icon(Icons.speed),
                        ),
                        validator: (v) => int.tryParse(v ?? '') == null ? 'Invalid number' : null,
                      ),
                    ),
                    const SizedBox(width: 16),
                    Expanded(
                      child: TextFormField(
                        controller: _priorityController,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(
                          labelText: 'Priority (lower = higher)',
                          prefixIcon: Icon(Icons.priority_high),
                        ),
                        validator: (v) => int.tryParse(v ?? '') == null ? 'Invalid number' : null,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                SwitchListTile(
                  title: const Text('Enabled'),
                  value: _enabled,
                  onChanged: (v) => setState(() => _enabled = v),
                  contentPadding: EdgeInsets.zero,
                ),
              ],
            ),
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: _submitting ? null : () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: _submitting ? null : _submit,
          child: _submitting
              ? const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Text('Save Changes'),
        ),
      ],
    );
  }
}

class _InlineMessage extends StatelessWidget {
  const _InlineMessage({required this.message, required this.success});

  final String message;
  final bool success;

  @override
  Widget build(BuildContext context) {
    final color = success ? app_colors.P.success : const Color(0xFFFF8D8D);
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: color.withValues(alpha: 0.4)),
      ),
      child: Text(message, style: TextStyle(color: color, fontSize: 13)),
    );
  }
}
