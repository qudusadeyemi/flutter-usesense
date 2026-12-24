/// Flutter plugin for UseSense — human presence verification.
///
/// Provides cross-platform access to the UseSense native SDKs for identity
/// verification with DeepSense (device integrity), LiveSense (proof-of-life),
/// and Dedupe (identity collision detection).
///
/// ## Getting started
///
/// ```dart
/// import 'package:usesense_flutter/usesense_flutter.dart';
///
/// final useSense = UseSenseFlutter();
/// await useSense.initialize(UseSenseConfig(apiKey: 'your_api_key'));
///
/// final result = await useSense.startVerification(
///   VerificationRequest(sessionType: SessionType.enrollment),
/// );
/// ```
library;

export 'src/usesense_error.dart' show UseSenseError;
export 'src/usesense_flutter_platform_interface.dart'
    show UseSenseFlutterPlatform;
export 'src/usesense_flutter_plugin.dart' show UseSenseFlutter;
// The capture embedded in your own screen (platform view).
export 'src/usesense_view.dart' show UseSenseView;
export 'src/usesense_types.dart'
    show
        BrandingConfig,
        SessionType,
        UploadItemKind,
        UseSenseConfig,
        UseSenseEnvironment,
        UseSenseEvent,
        UseSenseEventType,
        UseSenseResult,
        UseSenseUploadInfo,
        VerificationRequest;

// Slice 5c: Flows. A parallel surface to Sessions — host apps choose one
// per call. See guides/flows/sessions-vs-flows in the API docs.
export 'src/flows.dart'
    show
        FlowError,
        FlowErrorCode,
        FlowOutcome,
        FlowRunResult,
        FlowRunState,
        UseSenseFlows;

// Human at Address: the address check this phone follows after a Flow's
// observation step. `configure` runs in native host code (see the README).
export 'src/address.dart'
    show
        AddressError,
        AddressErrorCode,
        AddressObservationStatus,
        AddressOpenResult,
        UseSenseAddress;

// Headless silent device check for Your KYC: runs next to your own KYC
// provider's SDK with no UI, no camera and no permission prompt.
export 'src/device_check.dart'
    show
        DeviceCheckError,
        DeviceCheckErrorCode,
        DeviceCheckPhase,
        DeviceCheckResult,
        UseSenseDeviceCheck;

// White-label customization (appearance + copy) for capture screens, in
// session mode (BrandingConfig) and in Flows (UseSenseFlows.runFlow).
export 'src/flow_appearance.dart'
    show
        AppearanceBackground,
        AppearanceCapture,
        AppearanceColors,
        AppearanceIcons,
        AppearanceLoader,
        AppearanceLogo,
        AppearanceShape,
        AppearanceTypography,
        ButtonsCopy,
        DocumentCopy,
        ErrorsCopy,
        FaceCopy,
        FlowAppearance,
        FlowCopy,
        FormCopy,
        IdNumberCopy,
        LoadingCopy,
        PrivacyCopy,
        ResultCopy,
        UploadCopy,
        WelcomeCopy;
