#
# To learn more about a Podspec see http://guides.cocoapods.org/syntax/podspec.html.
# Run `pod lib lint fluetooth_plus.podspec` to validate before publishing.
#
Pod::Spec.new do |s|
  s.name             = 'fluetooth_plus'
  s.version          = '2.0.0'
  s.summary          = 'Flutter plugin for discovering, connecting, and sending raw bytes to Bluetooth devices.'
  s.description      = <<-DESC
Flutter plugin for discovering, connecting, and sending raw bytes to Bluetooth devices (such as ESC/POS thermal printers) on Android and iOS.
                       DESC
  s.homepage         = 'https://github.com/robbysoerya/fluetooth_plus'
  s.license          = { :file => '../LICENSE' }
  s.author           = { 'Robby Surya Pratama' => 'https://github.com/robbysoerya' }
  s.source           = { :path => '.' }
  s.source_files     = 'fluetooth_plus/Sources/fluetooth_plus/**/*.swift'
  s.dependency 'Flutter'
  s.platform         = :ios, '13.0'

  # Flutter.framework does not contain an i386 slice.
  s.pod_target_xcconfig = { 'DEFINES_MODULE' => 'YES', 'EXCLUDED_ARCHS[sdk=iphonesimulator*]' => 'i386' }
  s.swift_version = '5.9'

  s.resource_bundles = {
    'fluetooth_plus_privacy' => ['fluetooth_plus/Sources/fluetooth_plus/PrivacyInfo.xcprivacy']
  }
end
