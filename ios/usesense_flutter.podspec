Pod::Spec.new do |s|
  s.name             = 'usesense_flutter'
  s.version          = '2.11.1'
  s.summary          = 'Flutter plugin for UseSense human presence verification.'
  s.description      = <<-DESC
  Flutter plugin wrapping the UseSense iOS SDK for human presence verification
  with DeepSense (device integrity), LiveSense (proof-of-life), and MatchSense
  (identity collision detection).
                       DESC
  s.homepage         = 'https://usesense.ai'
  s.license          = { :type => 'MIT', :file => '../LICENSE' }
  s.author           = { 'UseSense' => 'support@usesense.ai' }
  s.source           = { :path => '.' }
  s.source_files     = 'Classes/**/*'

  s.dependency 'Flutter'
  # Native UseSense iOS SDK. Minimum version 4.4.0 — vendors patched MediaPipe
  # (UseSenseMediaPipe) so on-device face mesh works with no per-app pod,
  # pre_install patch, or linkage change. Face capture needs face mesh, so on
  # < 4.4 the liveness step fails with "No frames captured". 4.4 also carries the
  # V4 capture API (startV4Session / LiveSenseV4Config) and the Flows runner
  # (UseSenseFlows.run) this plugin's bridge calls into. UseSenseSDK 4.4 is a
  # static_framework, so it works under the default `use_frameworks!`.
  # 4.6.1 raised the floor: earlier 4.6.x tore the runner down on a failed
  # document upload, ejecting the subject mid-flow, and cancelling the
  # scanner or photo picker cancelled the whole verification.
  # 4.6.2 is the floor: below it an upload that arrived incomplete was reported
  # as `provider`, so the runner told a subject holding a perfectly good
  # document that verification was "temporarily unavailable" and offered a
  # retry that re-sent identical bytes.
  # 4.6.3 is the floor: from it the runner reports whether the subject scanned
  # the document or chose a file, so failure guidance can name an action they
  # can actually take. Below it the server has to guess from the step config.
  # 4.7.0 is the floor: below it the signals upload could not complete on a
  # slow connection. Frames were encoded at the camera's full 1080x1920 with no
  # downscale, so a session put 12.9 MB on the wire, against a 30s request
  # timeout and a 120s URLSession resource timeout. Clearing those needed
  # ~430 KB/s and ~107 KB/s of uplink; a measured production session managed
  # 14.6 KB/s, so the upload was cancelled mid-transfer every time and the
  # subject just saw a spinner. 4.7.0 caps frames at 960, raises both timeouts
  # to 300s, gzips the metadata, and emits real upload progress.
  #
  # Note `~> 4.7.0` means >= 4.7.0, < 4.8.0. The previous `~> 4.6.3` excluded
  # 4.7.0 outright, so this pin has to be raised by hand for every native fix.
  #
  # 4.8.0 is the floor: it adds server step-up round 2 and the camera-free
  # Device Trust step. `~> 4.8.0` means >= 4.8.0, < 4.9.0.
  # 4.8.1: face-capture screens take the org brand colour; a nonce-less
  # Device Trust step no longer spins. `~> 4.8.2` means >= 4.8.2, < 4.9.0.
  # 4.9.0: capture and result screens match Android; code-wins branding.
  # 4.11.0 is the floor: the guided capture redesign, the extra check, the
  # EVIDENCE-v1 upload, the covered-face model (about +16 MB) and BRAND-v1
  # (every capture screen follows BrandingConfig.appearance / copy). Below it
  # the appearance / copy this plugin forwards in session mode are dropped.
  # 4.12.0 is the floor: step_events v2 (the first move of each challenge
  # step, for server replay detection) and branding fixes.
  # 4.13.0 is the floor: the headless silent device check for Your KYC
  # (UseSense.deviceCheck), bridged as UseSenseDeviceCheck.
  # 4.13.1 is the floor: device checks send the device telemetry (cpu_abi,
  # RAM, storage) the server scores; 4.13.0 scored them 0 on every iOS check.
  # 4.14.0 is the floor: SessionType.liveness (liveness-only sessions).
  # 4.14.1: one Flow end screen. `~> 4.14.1` means >= 4.14.1, < 4.15.0.
  s.dependency 'UseSenseSDK', '~> 4.14.1'

  s.platform         = :ios, '16.0'
  s.swift_version    = '5.9'

  # Human at Address (HaA SDK-40): the first UseSenseSDK release with the
  # address module (UseSenseAddress). Set to the next minor after the
  # current pin (4.14.1), so no released version turns it on; the real number
  # follows the native release (RELEASING.md, "Human at Address pins"). The plugin's typed address calls compile only under the
  # USESENSE_ADDRESS condition, set here when the pin above reaches it, so the
  # plugin builds against an older pinned SDK too. USESENSE_ADDRESS_MODULE=1
  # (or 0) at `pod install` overrides it, for example to build against a local
  # candidate of the native SDK.
  address_module_min_ios = '4.15.0'
  native_ios_pin = Array(s.attributes_hash.dig('dependencies', 'UseSenseSDK')).join[/\d+\.\d+\.\d+/] || '0.0.0'
  address_module = case ENV['USESENSE_ADDRESS_MODULE']
                   when '1', 'true' then true
                   when '0', 'false' then false
                   else Gem::Version.new(native_ios_pin) >= Gem::Version.new(address_module_min_ios)
                   end

  # Flutter.framework does not contain a i386 slice.
  xcconfig = { 'DEFINES_MODULE' => 'YES', 'EXCLUDED_ARCHS[sdk=iphonesimulator*]' => 'i386' }
  xcconfig['SWIFT_ACTIVE_COMPILATION_CONDITIONS'] = '$(inherited) USESENSE_ADDRESS' if address_module
  s.pod_target_xcconfig = xcconfig

  # HaA SDK-41: UseSenseAddress.configure must run in the host's AppDelegate
  # (didFinishLaunching, before returning). This phase warns, never fails,
  # when the app's Dart code uses UseSenseAddress but no launch call is found
  # in ios/Runner. Silence it with USESENSE_SKIP_ADDRESS_SETUP_CHECK=1.
  s.script_phase = {
    :name => 'UseSense address setup check',
    :execution_position => :before_compile,
    :always_out_of_date => '1',
    :script => <<-'SCRIPT'
[ "${USESENSE_SKIP_ADDRESS_SETUP_CHECK:-0}" = "1" ] && exit 0
host_ios="${PODS_ROOT}/.."
lib="${host_ios}/../lib"
runner="${host_ios}/Runner"
[ -d "$lib" ] && [ -d "$runner" ] || exit 0
grep -rqs --include='*.dart' 'UseSenseAddress' "$lib" || exit 0
if ! grep -rqsE --include='*.swift' --include='*.m' 'UseSense(Flutter)?Address[[:space:]]*\.[[:space:]]*configure[[:space:]]*\([[:space:]]*launchOptions|UseSenseFlutterAddress configureWithLaunchOptions' "$runner"; then
  echo "warning: usesense_flutter: your Dart code uses UseSenseAddress, but no UseSenseFlutterAddress.configure(launchOptions:...) call was found in ios/Runner. Add it to AppDelegate application(_:didFinishLaunchingWithOptions:) before returning, or background address observation does not resume after a relaunch. See the usesense_flutter README, Address checks (Human at Address)."
fi
exit 0
SCRIPT
  }
end
