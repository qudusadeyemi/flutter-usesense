// UPLOAD-v1: the `upload` copy group and the per-item upload events.

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:usesense_flutter/src/generated/usesense_api.g.dart';
import 'package:usesense_flutter/src/usesense_flutter_method_channel.dart';
import 'package:usesense_flutter/usesense_flutter.dart';

const _initializeChannel =
    'dev.flutter.pigeon.usesense_flutter.UseSenseHostApi.initialize';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('UploadCopy', () {
    test('serialises every SPEC key under copy.upload', () {
      const copy = FlowCopy(
        upload: UploadCopy(
          preparing: 'Getting your photo ready',
          sending: 'Sending your {item}',
          sendingSize: '{sent} of {total}',
          checking: 'Checking it can be read',
          checkingPhoto: 'Checking your photo',
          checkingHint: 'Usually under 10 seconds',
          checkingHintLong: 'This can take up to 20 seconds',
          added: 'Photo {n} added',
          documentAdded: 'Document received',
          slow: 'This is taking longer than usual',
          verySlow:
              'Still sending. Keep waiting, or try again on a better connection.',
          keepWaiting: 'Keep waiting',
          offline:
              'You\'re offline. Your photos are saved and will send when you\'re back online.',
          failed: 'Couldn\'t send this {item}. Your {item} is saved.',
          retry: 'Try again',
          retake: 'Retake photo {n}',
          cancel: 'Cancel',
          waiting: 'Finishing your uploads',
          summary: '{added} added · {sending} sending · {waiting} waiting',
          itemPhoto: 'photo',
          itemDocument: 'document',
          itemScan: 'scan',
        ),
      );
      expect(copy.toMap()['upload'], <String, dynamic>{
        'preparing': 'Getting your photo ready',
        'sending': 'Sending your {item}',
        'sendingSize': '{sent} of {total}',
        'checking': 'Checking it can be read',
        'checkingPhoto': 'Checking your photo',
        'checkingHint': 'Usually under 10 seconds',
        'checkingHintLong': 'This can take up to 20 seconds',
        'added': 'Photo {n} added',
        'documentAdded': 'Document received',
        'slow': 'This is taking longer than usual',
        'verySlow':
            'Still sending. Keep waiting, or try again on a better connection.',
        'keepWaiting': 'Keep waiting',
        'offline':
            'You\'re offline. Your photos are saved and will send when you\'re back online.',
        'failed': 'Couldn\'t send this {item}. Your {item} is saved.',
        'retry': 'Try again',
        'retake': 'Retake photo {n}',
        'cancel': 'Cancel',
        'waiting': 'Finishing your uploads',
        'summary': '{added} added · {sending} sending · {waiting} waiting',
        'itemPhoto': 'photo',
        'itemDocument': 'document',
        'itemScan': 'scan',
      });
    });

    test('omits unset keys and an empty group', () {
      expect(const FlowCopy(upload: UploadCopy()).toMap(), isEmpty);
      expect(
        const FlowCopy(
          upload: UploadCopy(sendingSize: '{sent} / {total}'),
        ).toMap(),
        <String, dynamic>{
          'upload': <String, dynamic>{'sendingSize': '{sent} / {total}'},
        },
      );
    });

    test('does not touch capture.upload', () {
      final map = const FlowCopy(
        capture: <String, dynamic>{
          'upload': <String, dynamic>{'title': 'Uploading'},
        },
        upload: UploadCopy(retry: 'Retry'),
      ).toMap();
      expect(map['capture'], <String, dynamic>{
        'upload': <String, dynamic>{'title': 'Uploading'},
      });
      expect(map['upload'], <String, dynamic>{'retry': 'Retry'});
    });

    test('reaches the native bridge in the initialize message', () async {
      const codec = UseSenseHostApi.pigeonChannelCodec;
      PigeonUseSenseConfig? sent;
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMessageHandler(_initializeChannel, (
        ByteData? message,
      ) async {
        final args = codec.decodeMessage(message)! as List<Object?>;
        sent = args[0]! as PigeonUseSenseConfig;
        return codec.encodeMessage(<Object?>[null]);
      });
      addTearDown(
        () => messenger.setMockMessageHandler(_initializeChannel, null),
      );

      await MethodChannelUseSenseFlutter().initialize(
        const UseSenseConfig(
          apiKey: 'sk_sandbox_test',
          branding: BrandingConfig(
            copy: FlowCopy(upload: UploadCopy(waiting: 'Almost there')),
          ),
        ),
      );
      final copy = sent!.branding!.copy!;
      expect(copy['upload'], <String, Object?>{'waiting': 'Almost there'});
    });
  });

  group('upload events', () {
    UseSenseEvent deliver(PigeonEventType type, Map<String, Object?>? data) {
      final channel = MethodChannelUseSenseFlutter();
      UseSenseEvent? got;
      channel.addEventListener((e) => got = e);
      // Round-trip through the generated codec, as the native side does.
      const codec = UseSenseFlutterApi.pigeonChannelCodec;
      final decoded = codec.decodeMessage(
        codec.encodeMessage(
          PigeonUseSenseEvent(type: type, timestamp: 1, data: data),
        ),
      )! as PigeonUseSenseEvent;
      channel.onEvent(decoded);
      return got!;
    }

    test('uploadFailed arrives as UseSenseEventType.uploadFailed', () {
      final e = deliver(PigeonEventType.uploadFailed, <String, Object?>{
        'item_id': 'door-2',
        'kind': 'door_photo',
        'reason': 'network',
        'retryable': true,
      });
      expect(e.type, UseSenseEventType.uploadFailed);
      final info = e.upload!;
      expect(info.itemId, 'door-2');
      expect(info.kind, UploadItemKind.doorPhoto);
      expect(info.reason, 'network');
      expect(info.retryable, isTrue);
    });

    test('enum raw values line up with the bridge', () {
      expect(PigeonEventType.error.index, 17);
      expect(PigeonEventType.uploadFailed.index, 18);
      for (final t in PigeonEventType.values) {
        expect(UseSenseEventType.values.byName(t.name).index, t.index);
      }
    });

    test('progress fields parse from Android numbers', () {
      final e = deliver(PigeonEventType.uploadProgress, <String, Object?>{
        'item_id': 'doc-1',
        'kind': 'proof_of_address',
        'bytes_sent': 512000,
        'bytes_total': 2048000,
        'percent': 25,
      });
      final info = e.upload!;
      expect(info.hasItem, isTrue);
      expect(info.kind, UploadItemKind.proofOfAddress);
      expect(info.bytesSent, 512000);
      expect(info.bytesTotal, 2048000);
      expect(info.percent, 25.0);
    });

    test('progress fields parse from iOS strings', () {
      final e = deliver(PigeonEventType.uploadProgress, <String, Object?>{
        'item_id': 'face',
        'kind': 'face_scan',
        'bytes_sent': '100',
        'bytes_total': '400',
        'percent': '25.5',
      });
      final info = e.upload!;
      expect(info.kind, UploadItemKind.faceScan);
      expect(info.bytesSent, 100);
      expect(info.bytesTotal, 400);
      expect(info.percent, 25.5);
    });

    test('failed fields parse from iOS strings', () {
      final info = UseSenseUploadInfo.fromData(<String, Object?>{
        'item_id': 'x',
        'kind': 'video',
        'retryable': 'false',
      });
      expect(info.kind, UploadItemKind.video);
      expect(info.retryable, isFalse);
    });

    test('older native SDKs: missing or odd fields never throw', () {
      final legacy = deliver(PigeonEventType.uploadProgress, <String, Object?>{
        'progress': 0.4,
      });
      expect(legacy.type, UseSenseEventType.uploadProgress);
      expect(legacy.upload!.hasItem, isFalse);
      expect(legacy.upload!.kind, UploadItemKind.unknown);
      expect(legacy.data!['progress'], 0.4);

      final noData = deliver(PigeonEventType.uploadCompleted, null);
      expect(noData.upload!.bytesSent, isNull);

      final odd = UseSenseUploadInfo.fromData(<String, Object?>{
        'item_id': '',
        'kind': 'hologram',
        'bytes_sent': 'lots',
        'percent': <int>[1],
        'retryable': 'maybe',
      });
      expect(odd.itemId, isNull);
      expect(odd.kind, UploadItemKind.unknown);
      expect(odd.kindName, 'hologram');
      expect(odd.bytesSent, isNull);
      expect(odd.percent, isNull);
      expect(odd.retryable, isNull);
    });

    test('non-upload events have no upload info', () {
      final e = deliver(PigeonEventType.captureStarted, null);
      expect(e.upload, isNull);
    });
  });
}
