import 'package:flutter/material.dart';
import 'package:usesense_flutter/usesense_flutter.dart';

/// Human at Address demo: the address check this phone follows after a Flow
/// with an observation step ("Run a Flow" on the home screen).
///
/// Behind a flag while the native SDKs with the address module are not
/// released: run with `--dart-define=USESENSE_ADDRESS=true`. The native launch
/// call (`UseSenseFlutterAddress.configure`) is added to the example's
/// MainApplication and AppDelegate by `tool/setup_platforms.sh`.
class AddressScreen extends StatefulWidget {
  const AddressScreen({super.key});

  /// `--dart-define=USESENSE_ADDRESS=true` shows the screen's entry.
  static const bool enabled = bool.fromEnvironment('USESENSE_ADDRESS');

  @override
  State<AddressScreen> createState() => _AddressScreenState();
}

class _AddressScreenState extends State<AddressScreen> {
  final _address = UseSenseAddress.instance;
  final _scheme = TextEditingController();
  final _link = TextEditingController();
  final _log = <String>[];
  bool? _available;
  AddressObservationStatus? _status;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _refresh();
  }

  @override
  void dispose() {
    _scheme.dispose();
    _link.dispose();
    super.dispose();
  }

  void _say(String line) => setState(() => _log.insert(0, line));

  Future<void> _run(String label, Future<void> Function() body) async {
    setState(() => _busy = true);
    try {
      await body();
    } on AddressError catch (e) {
      _say('$label: ${e.code.name} (${e.message})');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _refresh() => _run('status', () async {
        final available = await _address.isAvailable();
        final status = await _address.status();
        setState(() {
          _available = available;
          _status = status;
        });
      });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final s = _status;
    return Scaffold(
      appBar: AppBar(title: const Text('Address check')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Text(
            _available == null
                ? 'Checking the native SDK...'
                : _available!
                    ? 'The native SDK has the address module.'
                    : 'This build\'s native SDK has no address module yet.',
            style: theme.textTheme.bodyMedium,
          ),
          const SizedBox(height: 12),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: s == null
                  ? const Text('No address check runs on this phone.')
                  : Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('Window: ${s.windowId ?? '-'}'),
                        Text('Route: ${s.route ?? '-'}'),
                        Text('Health: ${s.health ?? '-'}'),
                        Text('Collecting: ${s.collecting}'),
                        if (s.unitsNeeded != null)
                          Text('Units: ${s.unitsConfirmed ?? 0} of '
                              '${s.unitsNeeded}'),
                        if (s.nextAction != null) Text('Next: ${s.nextAction}'),
                        if (s.notWorkingReason != null)
                          Text('Not working: ${s.notWorkingReason}'),
                      ],
                    ),
            ),
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              OutlinedButton(
                onPressed: _busy ? null : _refresh,
                child: const Text('Refresh'),
              ),
              FilledButton(
                onPressed: _busy
                    ? null
                    : () => _run('open', () async {
                          final r = await _address.open();
                          _say(r.opened
                              ? 'closed, health ${r.status?.health ?? '-'}'
                              : 'no check to open');
                          await _refresh();
                        }),
                child: const Text('Open progress'),
              ),
              OutlinedButton(
                onPressed: _busy
                    ? null
                    : () => _run('stop', () async {
                          await _address.stop();
                          _say('stopped');
                          await _refresh();
                        }),
                child: const Text('Stop check'),
              ),
              OutlinedButton(
                onPressed: _busy
                    ? null
                    : () => _run('clear', () async {
                          await _address.clear();
                          _say('cleared');
                          await _refresh();
                        }),
                child: const Text('Clear (sign-out)'),
              ),
              OutlinedButton(
                onPressed: _busy
                    ? null
                    : () => _run('notification', () async {
                          final handled = await _address.handleNotification();
                          _say('notification handled: $handled');
                        }),
                child: const Text('Handle notification'),
              ),
            ],
          ),
          const SizedBox(height: 16),
          TextField(
            controller: _scheme,
            decoration: const InputDecoration(
              labelText: 'Reminder link scheme',
              hintText: 'acmebank',
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 8),
          OutlinedButton(
            onPressed: _busy
                ? null
                : () => _run('scheme', () async {
                      final ok = await _address.setLinkScheme(
                        _scheme.text.trim(),
                      );
                      _say('scheme set: $ok');
                    }),
            child: const Text('Set scheme'),
          ),
          const SizedBox(height: 8),
          TextField(
            controller: _link,
            decoration: const InputDecoration(
              labelText: 'Reminder link',
              hintText: 'acmebank://prompt?...',
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 8),
          OutlinedButton(
            onPressed: _busy
                ? null
                : () => _run('link', () async {
                      final ok = await _address.handleLink(_link.text.trim());
                      _say('link handled: $ok');
                    }),
            child: const Text('Handle link'),
          ),
          const SizedBox(height: 16),
          Text('Log', style: theme.textTheme.titleSmall),
          const Divider(),
          for (final line in _log) Text(line),
        ],
      ),
    );
  }
}
