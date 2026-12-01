import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:usesense_flutter/usesense_flutter.dart';

/// Dart-side tests for the address MethodChannel (Human at Address, SDK-40):
/// the method names and arguments each call sends, the status mapping from
/// both platforms' maps, and the error taxonomy.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const channel = MethodChannel('com.usesense.flutter/address');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  final address = UseSenseAddress.forTesting(channel);
  final calls = <MethodCall>[];

  void answer(Object? Function(MethodCall call) reply) {
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call);
      return reply(call);
    });
  }

  setUp(calls.clear);
  tearDown(() => messenger.setMockMethodCallHandler(channel, null));

  test('the default instance uses the address channel', () {
    expect(UseSenseAddress.channelName, 'com.usesense.flutter/address');
  });

  test('status maps an Android status', () async {
    answer(
      (_) => <String, Object?>{
        'windowId': 'aow_1',
        'route': 'passive',
        'collecting': true,
        'health': 'working',
        'unitsConfirmed': 2,
        'unitsNeeded': 3,
        'nextAction': 'none',
        'endsAtMs': 1767225600000,
        'queuedBursts': 4,
      },
    );

    final s = await address.status();

    expect(calls.single.method, 'status');
    expect(s, isNotNull);
    expect(s!.windowId, 'aow_1');
    expect(s.route, 'passive');
    expect(s.collecting, isTrue);
    expect(s.health, 'working');
    expect(s.unitsConfirmed, 2);
    expect(s.unitsNeeded, 3);
    expect(s.nextAction, 'none');
    expect(s.endsAt, DateTime.fromMillisecondsSinceEpoch(1767225600000));
    expect(s.queuedBursts, 4);
    expect(s.claimId, isNull);
  });

  test('status maps an iOS status', () async {
    answer(
      (_) => <String, Object?>{
        'windowId': 'aow_2',
        'claimId': 'acl_9',
        'expiresAtMs': 1767225600000,
        'route': 'check_in',
        'health': 'not_working',
        'collecting': false,
        'notWorkingReason': 'Location is set to While Using.',
      },
    );

    final s = (await address.status())!;

    expect(s.claimId, 'acl_9');
    expect(s.expiresAt, DateTime.fromMillisecondsSinceEpoch(1767225600000));
    expect(s.route, 'check_in');
    expect(s.collecting, isFalse);
    expect(s.notWorkingReason, 'Location is set to While Using.');
    expect(s.unitsNeeded, isNull);
  });

  test('status is null when no check runs on the phone', () async {
    answer((_) => null);
    expect(await address.status(), isNull);
  });

  test('isActive and isAvailable read booleans', () async {
    answer((call) => call.method == 'isActive' ? true : false);
    expect(await address.isActive(), isTrue);
    expect(await address.isAvailable(), isFalse);
    expect(calls.map((c) => c.method), ['isActive', 'isAvailable']);
  });

  test('isAvailable never throws', () async {
    answer((_) => throw PlatformException(code: 'boom'));
    expect(await address.isAvailable(), isFalse);
  });

  test('open resolves with the status at close', () async {
    answer(
      (_) => <String, Object?>{
        'opened': true,
        'status': <String, Object?>{'windowId': 'aow_1', 'health': 'degraded'},
      },
    );

    final r = await address.open();

    expect(calls.single.method, 'open');
    expect(r.opened, isTrue);
    expect(r.status!.health, 'degraded');
  });

  test('open reports opened false when no check runs', () async {
    answer((_) => <String, Object?>{'opened': false, 'status': null});
    final r = await address.open();
    expect(r.opened, isFalse);
    expect(r.status, isNull);
  });

  test('stop and clear call through', () async {
    answer((_) => null);
    await address.stop();
    await address.clear();
    expect(calls.map((c) => c.method), ['stop', 'clear']);
  });

  test('setLinkScheme sends the scheme and the optional base URL', () async {
    answer((_) => true);

    expect(await address.setLinkScheme('acmebank'), isTrue);
    expect(
      await address.setLinkScheme(
        'acmebank',
        apiBaseUrl: 'https://staging.api.usesense.ai',
      ),
      isTrue,
    );

    expect(calls[0].method, 'setLinkScheme');
    expect(calls[0].arguments, {'scheme': 'acmebank'});
    expect(calls[1].arguments, {
      'scheme': 'acmebank',
      'apiBaseUrl': 'https://staging.api.usesense.ai',
    });
  });

  test('setLinkScheme returns false for a refused scheme', () async {
    answer((_) => false);
    expect(await address.setLinkScheme('http'), isFalse);
  });

  test('handleLink sends the URL and the optional base URL', () async {
    answer((_) => true);
    final handled = await address.handleLink('acmebank://prompt?code=abc');
    expect(handled, isTrue);
    expect(
      await address.handleLink(
        'acmebank://prompt?code=abc',
        apiBaseUrl: 'https://staging.api.usesense.ai',
      ),
      isTrue,
    );
    expect(calls[0].method, 'handleLink');
    expect(calls[0].arguments, {'url': 'acmebank://prompt?code=abc'});
    expect(calls[1].arguments, {
      'url': 'acmebank://prompt?code=abc',
      'apiBaseUrl': 'https://staging.api.usesense.ai',
    });
  });

  test('handleNotification reads a boolean', () async {
    answer((_) => false);
    expect(await address.handleNotification(), isFalse);
    expect(calls.single.method, 'handleNotification');
  });

  test('a platform without the plugin answers no-ops, never throws', () async {
    // No mock handler: the channel has no implementation.
    expect(await address.isAvailable(), isFalse);
    expect(await address.status(), isNull);
    expect(await address.isActive(), isFalse);
    final r = await address.open();
    expect(r.opened, isFalse);
    expect(r.status, isNull);
    await address.stop();
    await address.clear();
    expect(await address.setLinkScheme('acmebank'), isFalse);
    expect(await address.handleLink('acmebank://prompt?code=abc'), isFalse);
    expect(await address.handleNotification(), isFalse);
  });

  test('a native bridge without the module answers no-ops', () async {
    // What both native bridges send when the module is not compiled in.
    answer((call) {
      switch (call.method) {
        case 'open':
          return <String, Object?>{'opened': false, 'status': null};
        case 'status':
        case 'stop':
        case 'clear':
          return null;
      }
      return false;
    });
    expect((await address.open()).opened, isFalse);
    expect(await address.status(), isNull);
    expect(await address.handleLink('acmebank://prompt'), isFalse);
  });

  test('real native errors still throw AddressError', () async {
    answer(
      (_) => throw PlatformException(
        code: 'no_activity',
        message: 'No current activity to open from',
      ),
    );

    await expectLater(
      address.open(),
      throwsA(
        isA<AddressError>().having(
          (e) => e.code,
          'code',
          AddressErrorCode.noActivity,
        ),
      ),
    );
  });

  test('error codes map from the wire', () {
    expect(
      AddressErrorCode.fromWire('no_activity'),
      AddressErrorCode.noActivity,
    );
    expect(
      AddressErrorCode.fromWire('invalid_argument'),
      AddressErrorCode.invalidArgument,
    );
    expect(
      AddressErrorCode.fromWire('network_unavailable'),
      AddressErrorCode.networkUnavailable,
    );
    expect(
      AddressErrorCode.fromWire('token_expired'),
      AddressErrorCode.tokenInvalid,
    );
    expect(
      AddressErrorCode.fromWire('something_new'),
      AddressErrorCode.unknown,
    );
  });
}
