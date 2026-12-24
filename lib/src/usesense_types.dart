/// Public types for the UseSense Flutter plugin.
///
/// These types provide a clean, idiomatic Dart API on top of the
/// Pigeon-generated message classes.
library;

import 'flow_appearance.dart';

/// The target environment for the UseSense backend.
enum UseSenseEnvironment {
  /// Sandbox environment for testing.
  sandbox,

  /// Production environment.
  production,

  /// Auto-detect from the API key prefix.
  auto,
}

/// The type of verification session.
enum SessionType {
  /// Enroll a new identity.
  enrollment,

  /// Authenticate an existing identity.
  authentication,

  /// Liveness only: check that a real person is in front of the camera.
  /// Creates no identity, enrols no face and runs no duplicate (1:N) search.
  /// Do not set [VerificationRequest.identityId]; the session fails with
  /// [UseSenseError.invalidConfig] (the server rejects it with a 400).
  liveness,
}

/// Branding configuration for the SDK's capture screens.
///
/// Per field, values set here beat the dashboard (Flow, then org), which beats
/// the built-in defaults; unset fields inherit. [appearance] beats the legacy
/// scalar fields ([primaryColor], [buttonRadius], [fontFamily], [logoUrl]).
class BrandingConfig {
  /// Creates a [BrandingConfig].
  const BrandingConfig({
    this.displayName,
    this.logoUrl,
    this.primaryColor,
    this.redirectUrl,
    this.buttonRadius,
    this.fontFamily,
    this.appearance,
    this.copy,
  });

  /// Display name shown in the UI. Null inherits from organization settings.
  final String? displayName;

  /// URL of the logo shown in the UI. Null inherits from organization settings.
  final String? logoUrl;

  /// Primary color hex string (e.g. `#4f46e5`). Null inherits from
  /// organization settings.
  final String? primaryColor;

  /// URL to redirect to after session completion. Null inherits from
  /// organization settings.
  final String? redirectUrl;

  /// Corner radius for buttons in dp. Null inherits the dashboard (Flow, then
  /// org) radius, else the native default.
  final int? buttonRadius;

  /// Custom font family name. Null uses the system default.
  final String? fontFamily;

  /// Full white-label appearance for every capture screen (BRAND-v1): palette
  /// and `mode`, typography, shape, logo, background, icons, loader and the
  /// camera accents ([AppearanceCapture]). Null inherits the dashboard.
  final FlowAppearance? appearance;

  /// Subject-facing string overrides, including the capture screens'
  /// [FlowCopy.capture] strings. Null keeps the dashboard copy, then the
  /// shipped English.
  final FlowCopy? copy;
}

/// Configuration for the UseSense SDK.
class UseSenseConfig {
  /// Creates a [UseSenseConfig].
  ///
  /// [apiKey] is required. All other fields have sensible defaults.
  const UseSenseConfig({
    required this.apiKey,
    this.environment = UseSenseEnvironment.auto,
    this.baseUrl,
    this.branding,
    this.googleCloudProjectNumber,
    this.antispoofOnDeviceEnabled = false,
    this.liveSenseV4Enabled = false,
  });

  /// Your UseSense API key.
  final String apiKey;

  /// The backend environment. Defaults to [UseSenseEnvironment.auto].
  final UseSenseEnvironment environment;

  /// Override the default backend URL. Null uses the SDK default.
  final String? baseUrl;

  /// Optional UI branding overrides.
  final BrandingConfig? branding;

  /// Google Cloud project number for Play Integrity attestation (Android only).
  final int? googleCloudProjectNumber;

  /// Opt in to the on-device antispoof classifier (v4.2). Defaults to false,
  /// in which case the watchtower backend runs the classifier server-side.
  /// When true the native layer loads the bundled CelebA-Spoof model and
  /// attaches per-frame spoof probabilities to the uploaded metadata.
  final bool antispoofOnDeviceEnabled;

  /// Opt the session into the LiveSense v4 capture flow. When true the
  /// native layer inserts a constitutive zoom-motion phase and sends the
  /// `x-usesense-sdk-version: v4` header. Defaults to false.
  final bool liveSenseV4Enabled;
}

/// A request to start a verification session.
class VerificationRequest {
  /// Creates a [VerificationRequest].
  const VerificationRequest({
    required this.sessionType,
    this.externalUserId,
    this.identityId,
    this.metadata,
  });

  /// The type of session to start.
  final SessionType sessionType;

  /// Your internal user identifier. Optional.
  final String? externalUserId;

  /// The identity ID to authenticate against. Required for
  /// [SessionType.authentication]. Must not be set for [SessionType.liveness].
  final String? identityId;

  /// Arbitrary key-value metadata attached to the session.
  final Map<String, String>? metadata;
}

/// The outcome of a completed verification session.
class UseSenseResult {
  /// Creates a [UseSenseResult].
  const UseSenseResult({
    required this.sessionId,
    this.sessionType,
    this.identityId,
    required this.decision,
    required this.timestamp,
  });

  /// Unique session identifier.
  final String sessionId;

  /// The session type (`enrollment`, `authentication` or `liveness`).
  final String? sessionType;

  /// The identity ID assigned during enrollment, or verified during
  /// authentication.
  final String? identityId;

  /// The verification decision: `APPROVE`, `REJECT`, or `MANUAL_REVIEW`.
  /// A remote verification can also end `DISPUTED`, when the person disputes
  /// the action instead of verifying it.
  final String decision;

  /// ISO 8601 timestamp of the decision.
  final String timestamp;

  /// Whether the decision is `APPROVE`.
  bool get isApproved => decision == 'APPROVE';

  /// Whether the decision is `REJECT`.
  bool get isRejected => decision == 'REJECT';

  /// Whether the decision is `MANUAL_REVIEW`.
  bool get isPendingReview => decision == 'MANUAL_REVIEW';

  @override
  String toString() =>
      'UseSenseResult(sessionId: $sessionId, decision: $decision)';
}

/// Event types emitted by the native SDK during a verification session.
enum UseSenseEventType {
  /// Session created on the server.
  sessionCreated,

  /// Device permissions requested.
  permissionsRequested,

  /// Device permissions granted.
  permissionsGranted,

  /// Device permissions denied by the user.
  permissionsDenied,

  /// Frame capture started.
  captureStarted,

  /// A single frame was captured.
  frameCaptured,

  /// All frames captured.
  captureCompleted,

  /// Audio recording started.
  audioRecordStarted,

  /// Audio recording finished.
  audioRecordCompleted,

  /// Challenge phase started.
  challengeStarted,

  /// Challenge phase finished.
  challengeCompleted,

  /// Upload started. Fires for the face scan and, from UPLOAD-v1 native
  /// SDKs, for every upload item (see [UseSenseEvent.upload]).
  uploadStarted,

  /// Upload progress update (per item from UPLOAD-v1 native SDKs).
  uploadProgress,

  /// Upload finished (per item from UPLOAD-v1 native SDKs).
  uploadCompleted,

  /// Server evaluation started.
  completeStarted,

  /// Verdict received from server.
  decisionReceived,

  /// Image quality analysis result.
  imageQualityCheck,

  /// An error occurred.
  error,

  /// An upload item could not be sent (UPLOAD-v1 native SDKs). The run stays
  /// open; read [UseSenseEvent.upload] for `reason` and `retryable`. Kept last
  /// so it matches the bridge's raw value.
  uploadFailed,
}

/// What an upload item carries (UPLOAD-v1 `kind`).
enum UploadItemKind {
  /// The face scan at the end of capture (`face_scan`).
  faceScan,

  /// An ID document (`document`).
  document,

  /// A proof-of-address document (`proof_of_address`).
  proofOfAddress,

  /// The frontage photo of an address (`frontage_photo`).
  frontagePhoto,

  /// A door photo (`door_photo`).
  doorPhoto,

  /// A door-scan keyframe (`door_keyframe`).
  doorKeyframe,

  /// A video (`video`).
  video,

  /// A kind this version of the plugin does not know, or none was sent.
  unknown;

  /// The kind for a wire value such as `proof_of_address`; [unknown] when
  /// null or not recognised.
  static UploadItemKind fromWire(String? value) {
    switch (value) {
      case 'face_scan':
        return faceScan;
      case 'document':
        return document;
      case 'proof_of_address':
        return proofOfAddress;
      case 'frontage_photo':
        return frontagePhoto;
      case 'door_photo':
        return doorPhoto;
      case 'door_keyframe':
        return doorKeyframe;
      case 'video':
        return video;
      default:
        return unknown;
    }
  }
}

/// Per-item fields on the `upload*` events (UPLOAD-v1 spec section 5).
///
/// Native SDKs before UPLOAD-v1 send none of these, and iOS sends every value
/// as a string, so every field is optional and parsed leniently: a missing or
/// unreadable value is null, never an error.
class UseSenseUploadInfo {
  /// Creates a [UseSenseUploadInfo].
  const UseSenseUploadInfo({
    this.itemId,
    this.kindName,
    this.bytesSent,
    this.bytesTotal,
    this.percent,
    this.reason,
    this.retryable,
  });

  /// Reads the upload fields from an event's `data`.
  factory UseSenseUploadInfo.fromData(Map<String, Object?>? data) {
    final d = data ?? const <String, Object?>{};
    return UseSenseUploadInfo(
      itemId: _string(d['item_id']),
      kindName: _string(d['kind']),
      bytesSent: _int(d['bytes_sent']),
      bytesTotal: _int(d['bytes_total']),
      percent: _double(d['percent']),
      reason: _string(d['reason']),
      retryable: _bool(d['retryable']),
    );
  }

  /// Stable id of the item, the same on every event for that item.
  final String? itemId;

  /// The raw `kind` value, for example `door_photo`.
  final String? kindName;

  /// Bytes sent so far.
  final int? bytesSent;

  /// Bytes to send in all.
  final int? bytesTotal;

  /// Progress from 0 to 100, as the native SDK sent it.
  final double? percent;

  /// Why the upload failed (`uploadFailed` only).
  final String? reason;

  /// Whether trying again may work (`uploadFailed` only).
  final bool? retryable;

  /// [kindName] as an [UploadItemKind].
  UploadItemKind get kind => UploadItemKind.fromWire(kindName);

  /// Whether the event carried per-item fields at all.
  bool get hasItem => itemId != null;

  static String? _string(Object? v) {
    if (v == null) return null;
    final s = v.toString();
    return s.isEmpty ? null : s;
  }

  static int? _int(Object? v) {
    if (v is int) return v;
    if (v is num) return v.round();
    if (v is String) return int.tryParse(v) ?? double.tryParse(v)?.round();
    return null;
  }

  static double? _double(Object? v) {
    if (v is num) return v.toDouble();
    if (v is String) return double.tryParse(v);
    return null;
  }

  static bool? _bool(Object? v) {
    if (v is bool) return v;
    if (v is num) return v != 0;
    if (v is String) {
      switch (v.toLowerCase()) {
        case 'true':
        case '1':
          return true;
        case 'false':
        case '0':
          return false;
      }
    }
    return null;
  }

  @override
  String toString() => 'UseSenseUploadInfo(itemId: $itemId, kind: $kindName, '
      'bytesSent: $bytesSent, bytesTotal: $bytesTotal, percent: $percent, '
      'reason: $reason, retryable: $retryable)';
}

/// An event emitted by the native SDK during a verification session.
class UseSenseEvent {
  /// Creates a [UseSenseEvent].
  const UseSenseEvent({
    required this.type,
    required this.timestamp,
    this.data,
  });

  /// The event type.
  final UseSenseEventType type;

  /// Millisecond timestamp of the event.
  final int timestamp;

  /// Optional event payload.
  final Map<String, Object?>? data;

  /// Per-item upload fields for the `upload*` events; null for other events.
  /// On an `upload*` event from a native SDK before UPLOAD-v1 the fields are
  /// all null ([UseSenseUploadInfo.hasItem] is false).
  UseSenseUploadInfo? get upload {
    switch (type) {
      case UseSenseEventType.uploadStarted:
      case UseSenseEventType.uploadProgress:
      case UseSenseEventType.uploadCompleted:
      case UseSenseEventType.uploadFailed:
        return UseSenseUploadInfo.fromData(data);
      default:
        return null;
    }
  }

  @override
  String toString() => 'UseSenseEvent(type: $type, timestamp: $timestamp)';
}

// ---------------------------------------------------------------------------
// LiveSense v4 (F-1)
// ---------------------------------------------------------------------------

/// Request to start a LiveSense v4 zoom-motion verification.
class V4VerificationRequest {
  /// Creates a [V4VerificationRequest].
  const V4VerificationRequest({
    required this.sessionId,
    required this.sessionToken,
    required this.nonce,
    required this.apiBaseUrl,
    this.environment,
    this.displayName,
    this.brandPrimaryColor,
  });

  /// Session id returned by POST /v1/sessions or exchange-token.
  final String sessionId;

  /// Session token returned alongside sessionId.
  final String sessionToken;

  /// Session nonce; used for replay protection.
  final String nonce;

  /// API base URL, e.g. `https://api.usesense.ai/v1`.
  final String apiBaseUrl;

  /// Deployment environment. Defaults to `production` when null.
  final UseSenseEnvironment? environment;

  /// Optional display name for the capture UI.
  final String? displayName;

  /// Optional hex primary colour (e.g. `#7BD89C`) applied to the oval.
  final String? brandPrimaryColor;
}

/// Decision from a v4 session.
enum V4Decision { pass, fail, review }

/// Confidence tier of a v4 verdict.
enum V4Confidence { high, medium, low }

/// Assurance tier the session achieved.
enum V4AssuranceLevel { mobileHardware, webAttested, webUnattested }

/// Opaque v4 verdict. Matches the server's V4VerdictResponse shape.
/// Pillar sub-scores never appear here.
class V4Verdict {
  /// Creates a [V4Verdict].
  const V4Verdict({
    required this.sessionId,
    required this.verdict,
    required this.confidence,
    required this.assuranceLevelAchieved,
    required this.captureChannel,
    this.matchSenseEmbeddingId,
    required this.timestamp,
  });

  /// Session ID this verdict is for.
  final String sessionId;

  /// pass | fail | review.
  final V4Decision verdict;

  /// high | medium | low.
  final V4Confidence confidence;

  /// mobileHardware | webAttested | webUnattested.
  final V4AssuranceLevel assuranceLevelAchieved;

  /// Always 'flutter' when the session came from this SDK.
  final String captureChannel;

  /// Optional embedding id for downstream dedupe queries.
  final String? matchSenseEmbeddingId;

  /// Server-emitted ISO8601 timestamp.
  final String timestamp;

  @override
  String toString() =>
      'V4Verdict(session=$sessionId, verdict=$verdict, confidence=$confidence)';
}
