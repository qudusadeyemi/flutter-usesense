Pod::Spec.new do |s|
  s.name             = 'usesense_flutter'
  s.version          = '2.12.0'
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
  s.platform         = :ios, '16.0'
  s.swift_version    = '5.9'

  # Native UseSense iOS SDK, vendored. CocoaPods Trunk is read-only from
  # 2026-12-02, so the plugin ships the native frameworks instead of naming
  # the UseSenseSDK pod. native-ios.json is the one place the native version
  # and the sha256 of each framework zip are written (scripts/native_pins.py
  # keeps it on the latest native release). A published package carries the
  # frameworks; a git or path checkout downloads and checks them here.
  # USESENSE_IOS_FRAMEWORKS=<dir of zips> uses a local release candidate.
  native_pin = File.join(__dir__, 'native-ios.json')
  unless system('bash', File.join(__dir__, 'fetch-ios-frameworks.sh'), native_pin, File.join(__dir__, 'Frameworks'))
    raise '[usesense_flutter] could not get the UseSense iOS frameworks (see the message above)'
  end

  # Human at Address is optional. UseSenseAddress links CoreLocation, MapKit
  # and BackgroundTasks; an app that does not use it must not carry it (App
  # Store review flags location APIs without location purpose strings). It is
  # added when the app's Dart code uses UseSenseAddress, or with
  # USESENSE_ADDRESS_MODULE=1 at `pod install` (0 forces it off).
  host_lib = File.expand_path(File.join(Dir.pwd, '..', 'lib'))
  uses_address = Dir.glob(File.join(host_lib, '**', '*.dart')).any? { |f| File.read(f).include?('UseSenseAddress') }
  address_module = case ENV['USESENSE_ADDRESS_MODULE']
                   when '1', 'true' then true
                   when '0', 'false' then false
                   else uses_address
                   end
  s.vendored_frameworks = ['Frameworks/UseSenseSDK.xcframework'] +
                          (address_module ? ['Frameworks/UseSenseAddress.xcframework'] : [])
  s.preserve_paths = 'Frameworks/**/*', 'native-ios.json', 'fetch-ios-frameworks.sh'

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
