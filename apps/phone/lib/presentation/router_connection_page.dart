import 'package:flutter/material.dart';

import '../infrastructure/router_sync_client.dart';
import '../infrastructure/sync_store.dart';
import 'pairing_scanner_page.dart';

class RouterConnectionPage extends StatefulWidget {
  const RouterConnectionPage({
    required this.client,
    required this.store,
    super.key,
  });

  final RouterSyncClient client;
  final SyncStore store;

  @override
  State<RouterConnectionPage> createState() => _RouterConnectionPageState();
}

class _RouterConnectionPageState extends State<RouterConnectionPage> {
  final _formKey = GlobalKey<FormState>();
  final _nameController = TextEditingController(text: 'CNR Phone');
  bool _busy = false;
  String? _message;

  @override
  void initState() {
    super.initState();
    final connection = widget.store.loadConnection();
    if (connection != null) _nameController.text = connection.name;
  }

  @override
  void dispose() {
    _nameController.dispose();
    super.dispose();
  }

  Future<void> _scanAndPair() async {
    if (!_formKey.currentState!.validate()) return;
    final rawQr = await Navigator.of(context).push<String>(
      MaterialPageRoute(builder: (_) => const PairingScannerPage()),
    );
    if (rawQr == null || !mounted) return;
    setState(() {
      _busy = true;
      _message = null;
    });
    try {
      await widget.client.pairFromQr(rawQr: rawQr, name: _nameController.text);
      final result = await widget.client.sync();
      if (!mounted) return;
      setState(() {
        _busy = false;
        _message =
            result.message ?? 'Router connected and tasks imported locally.';
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _message = error.toString();
      });
    }
  }

  Future<void> _unpair() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Unpair Router?'),
        content: const Text(
          'Local tasks stay on this phone. The Router will not deliver new tasks here.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Keep'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Unpair'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    await widget.client.unpair();
    if (mounted) setState(() => _message = 'Router unpaired.');
  }

  @override
  Widget build(BuildContext context) {
    final connection = widget.store.loadConnection();
    return Scaffold(
      appBar: AppBar(title: const Text('Router connection')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 32),
        children: [
          Card.filled(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(
                    connection == null
                        ? Icons.devices_other_outlined
                        : Icons.devices_other,
                    color: Theme.of(context).colorScheme.primary,
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          connection == null
                              ? 'No Router paired'
                              : 'Paired with ${connection.name}',
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
                        if (connection != null) ...[
                          const SizedBox(height: 4),
                          Text('Router ID: ${connection.routerId}'),
                          const SizedBox(height: 2),
                          const Text('Transport: Direct local network'),
                        ],
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 20),
          Text(
            'Pair a desktop Router',
            style: Theme.of(context).textTheme.titleLarge,
          ),
          const SizedBox(height: 8),
          const Text(
            'Start the Router on the same Wi-Fi network, then scan the QR generated on the desktop. The phone connects directly to that Router.',
          ),
          const SizedBox(height: 16),
          Form(
            key: _formKey,
            child: TextFormField(
              controller: _nameController,
              decoration: const InputDecoration(
                labelText: 'Device name',
                border: OutlineInputBorder(),
              ),
              validator: (value) => value == null || value.trim().isEmpty
                  ? 'Enter a device name.'
                  : null,
            ),
          ),
          const SizedBox(height: 16),
          FilledButton.icon(
            onPressed: _busy ? null : _scanAndPair,
            icon: _busy
                ? const SizedBox.square(
                    dimension: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.qr_code_scanner),
            label: const Text('Scan pairing QR'),
          ),
          if (connection != null) ...[
            const SizedBox(height: 12),
            OutlinedButton.icon(
              onPressed: _busy ? null : _unpair,
              icon: const Icon(Icons.link_off),
              label: const Text('Unpair Router'),
            ),
          ],
          if (_message != null) ...[
            const SizedBox(height: 16),
            Text(_message!),
          ],
        ],
      ),
    );
  }
}
