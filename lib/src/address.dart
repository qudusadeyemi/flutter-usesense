/// Human at Address: the address check this phone follows (HaA spec WP 12,
/// 15 and 28; SDK-40).
///
/// A Flow with an observation step sets the check up on the phone and hands
/// back a [FlowRunResult] in state `pending` with
/// [FlowRunResult.awaitingObservation] true. The phone then confirms the
/// address over a few nights (or the person checks in), and the decision
/// arrives later by webhook. This class shows and controls that check.
///
/// `configure` is not here on purpose (SDK-41): it must run in native host
/// code at launch, before Flutter starts, so the module can resume after a
/// cold start, a reboot or a background relaunch. See the README section
/// "Address checks (Human at Address)" for the exact native lines.
///
/// ```dart
/// final status = await UseSenseAddress.instance.status();
/// if (status != null) {
///   final closed = await UseSenseAddress.instance.open();
///   debugPrint('progress screen closed: ${closed.status?.health}');
/// }
/// ```
library;

import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:flutter/services.dart';

/// Why an address call did not go through. A build without the address
/// module is not an error: every call is then a no-op (see
/// [UseSenseAddress]).
enum AddressErrorCode {
  /// No Android activity or iOS view controller to show the screen from.
  noActivity,

  /// An argument was missing or malformed (for example a link that is not a
  /// URL).
  invalidArgument,

  /// iOS: the server could not be told to stop the check (no connection).
  networkUnavailable,

  /// iOS: the address token was refused or expired.
  tokenInvalid,
  unknown;

  static AddressErrorCode fromWire(String? wire) {
    switch (wire) {
      case 'no_activity':
        return AddressErrorCode.noActivity;
      case 'invalid_argument':
        return AddressErrorCode.invalidArgument;
      case 'network_unavailable':
        return AddressErrorCode.networkUnavailable;
      case 'token_invalid':
      case 'token_expired':
        return AddressErrorCode.tokenInvalid;
    }
    return AddressErrorCode.unknown;
  }
}

/// Thrown by [UseSenseAddress] calls that cannot complete.
class AddressError implements Exception {
  AddressError(this.code, this.message);

  final AddressErrorCode code;
  final String message;

  @override
  String toString() => 'AddressError(${code.name}): $message';
}

/// What [UseSenseAddress.status] says about the check this phone follows, as
/// last seen on the phone (no network call). Null fields are not known yet,
/// or not reported on this platform.
class AddressObservationStatus {
  const AddressObservationStatus({
    this.windowId,
    this.route,
    this.collecting = false,
    this.health,
    this.unitsConfirmed,
    this.unitsNeeded,
    this.nextAction,
    this.endsAt,
    this.queuedBursts,
    this.claimId,
    this.expiresAt,
    this.notWorkingReason,
  });

  /// The observation window this phone follows.
  final String? windowId;

  /// `passive` (the phone confirms in the background) or `check_in`.
  final String? route;

  /// True while the phone collects in the background.
  final bool collecting;

  /// `working`, `degraded` or `not_working`, as the server last said.
  final String? health;

  /// Android: units (nights or check-ins) confirmed so far.
  final int? unitsConfirmed;

  /// Android: units needed to confirm the address.
  final int? unitsNeeded;

  /// Android: `check_in`, `door_capture` or `none`.
  final String? nextAction;

  /// Android: when the window ends.
  final DateTime? endsAt;

  /// Android: bursts of readings waiting to be uploaded.
  final int? queuedBursts;

  /// iOS: the address claim the window belongs to.
  final String? claimId;

  /// iOS: when the address token expires.
  final DateTime? expiresAt;

  /// iOS: why the background check cannot work on this phone (location set
  /// to While Using, Precise Location off), in the person's words.
  final String? notWorkingReason;

  static DateTime? _time(Object? ms) =>
      ms is num ? DateTime.fromMillisecondsSinceEpoch(ms.toInt()) : null;

  factory AddressObservationStatus.fromMap(Map<dynamic, dynamic> map) =>
      AddressObservationStatus(
        windowId: map['windowId'] as String?,
        route: map['route'] as String?,
        collecting: (map['collecting'] as bool?) ?? false,
        health: map['health'] as String?,
        unitsConfirmed: (map['unitsConfirmed'] as num?)?.toInt(),
        unitsNeeded: (map['unitsNeeded'] as num?)?.toInt(),
        nextAction: map['nextAction'] as String?,
        endsAt: _time(map['endsAtMs']),
        queuedBursts: (map['queuedBursts'] as num?)?.toInt(),
        claimId: map['claimId'] as String?,
        expiresAt: _time(map['expiresAtMs']),
        notWorkingReason: map['notWorkingReason'] as String?,
      );

  @override
  String toString() => 'AddressObservationStatus(window: $windowId, '
      'route: $route, collecting: $collecting, health: $health)';
}

/// The answer of [UseSenseAddress.open].
class AddressOpenResult {
  const AddressOpenResult({required this.opened, this.status});

  /// False when no address check runs on this phone; nothing was shown.
  final bool opened;

  /// The status when the screen closed (null when none is held any more).
  final AddressObservationStatus? status;
}

/// Shows and controls the address check this phone follows.
///
/// Every call goes over the `com.usesense.flutter/address` MethodChannel to
/// the native `UseSenseAddress` (Android `com.usesense.sdk.address`, iOS
/// `UseSenseSDK`). On a native SDK without the address module (or a platform
/// without the plugin) every call is a no-op and never throws: [isAvailable]
/// and [isActive] are false, [status] is null, [open] resolves with
/// `opened: false`, [setLinkScheme], [handleLink] and [handleNotification]
/// return false, and [stop] and [clear] do nothing. [AddressError] is for
/// real failures only.
class UseSenseAddress {
  UseSenseAddress._(this._channel);

  static const String channelName = 'com.usesense.flutter/address';

  static final UseSenseAddress instance = UseSenseAddress._(
    const MethodChannel(channelName),
  );

  /// Construct an instance with an injected [MethodChannel]. For testing only.
  @visibleForTesting
  factory UseSenseAddress.forTesting(MethodChannel channel) =>
      UseSenseAddress._(channel);

  final MethodChannel _channel;

  /// True when the native SDK in this build carries the address module.
  /// Never throws.
  Future<bool> isAvailable() async {
    try {
      return (await _channel.invokeMethod<bool>('isAvailable')) ?? false;
    } on PlatformException {
      return false;
    } on MissingPluginException {
      return false;
    }
  }

  /// The address check this phone follows, read on the phone with no network
  /// call. Null when there is none (or the native SDK has no address module).
  Future<AddressObservationStatus?> status() async {
    final map = await _invoke<Map<dynamic, dynamic>>('status', null);
    return map == null ? null : AddressObservationStatus.fromMap(map);
  }

  /// True when an address check runs on this phone.
  Future<bool> isActive() async =>
      (await _invoke<bool>('isActive', false)) ?? false;

  /// Shows the progress screen (units, health, the next action, check-in or
  /// door capture, "What's collected and how to stop"). Resolves when the
  /// screen is closed, with the status then. Resolves with `opened: false`,
  /// showing nothing, when no address check runs on this phone.
  Future<AddressOpenResult> open() async {
    final map = await _invoke<Map<dynamic, dynamic>>('open', null);
    if (map == null || map['opened'] != true) {
      return const AddressOpenResult(opened: false);
    }
    final status = map['status'];
    return AddressOpenResult(
      opened: true,
      status: status is Map ? AddressObservationStatus.fromMap(status) : null,
    );
  }

  /// Stops the check, on the person's or your app's request: collection stops
  /// at once on the phone, what is queued is uploaded and the server is told
  /// (the window ends `cancelled`). The token is kept so a late upload works.
  Future<void> stop() => _invoke<void>('stop', null);

  /// Forgets everything the module holds on this phone (sign-out). Nothing
  /// is sent to the server: call [stop] first to end the check there.
  Future<void> clear() => _invoke<void>('clear', null);

  /// Sets your organisation's deep link scheme for reminder links (the
  /// `deep_link_scheme` set in the dashboard), when it was not given to the
  /// native `configure` at launch. Returns false when the scheme was refused
  /// (Android checks it here; iOS logs a refused scheme and returns true).
  /// [apiBaseUrl] is the API the module talks to; it is passed on only when
  /// given (iOS then keeps the SDK's default, production).
  Future<bool> setLinkScheme(String scheme, {String? apiBaseUrl}) async =>
      (await _invoke<bool>('setLinkScheme', false, <String, Object?>{
        'scheme': scheme,
        if (apiBaseUrl != null) 'apiBaseUrl': apiBaseUrl,
      })) ??
      false;

  /// Handles a `<your scheme>://prompt` reminder link your app received
  /// (for example from `app_links` or `uni_links`). Returns false for any
  /// other link, so it can be called on every link. When it is this app's
  /// link the progress screen opens (on iOS once a view controller is up, or
  /// on the next [handleNotification]). [apiBaseUrl] is used on Android; iOS
  /// takes the API from the native `configure` or [setLinkScheme].
  Future<bool> handleLink(String url, {String? apiBaseUrl}) async =>
      (await _invoke<bool>('handleLink', false, <String, Object?>{
        'url': url,
        if (apiBaseUrl != null) 'apiBaseUrl': apiBaseUrl,
      })) ??
      false;

  /// Opens the progress screen when the app was opened (or brought back) by
  /// a tap on one of the module's own notifications. Returns false, showing
  /// nothing, otherwise. Each notification is handled once.
  ///
  /// Android: reads the activity's launch (or newest) intent. iOS: the plugin
  /// receives the tap when your AppDelegate is the
  /// `UNUserNotificationCenter` delegate (see the README); a native
  /// `UseSenseAddress.handle(notificationResponse:)` in your own delegate
  /// works too.
  Future<bool> handleNotification() async =>
      (await _invoke<bool>('handleNotification', false)) ?? false;

  /// Calls [method]; answers [whenUnavailable] instead of throwing when the
  /// address module is not in this build (or the plugin is not on this
  /// platform).
  Future<T?> _invoke<T>(
    String method,
    T? whenUnavailable, [
    Object? args,
  ]) async {
    try {
      return await _channel.invokeMethod<T>(method, args);
    } on MissingPluginException {
      return whenUnavailable;
    } on PlatformException catch (e) {
      throw AddressError(
        AddressErrorCode.fromWire(e.code),
        e.message ?? 'Address call failed',
      );
    }
  }
}
