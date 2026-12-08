require_relative "../PodConfigs/config_podspec.rb"

Pod::Spec.new do |spec|
  spec.name         = 'NEAdaptiveUIKitSwiftUI'
  spec.version      = YXConfig.swiftui_uikit_version
  spec.summary      = 'Netease XKit IM UIKit - SwiftUI Adaptive Shell Module'
  spec.homepage     = YXConfig.homepage
  spec.license      = YXConfig.license
  spec.author       = YXConfig.author
  spec.ios.deployment_target = YXConfig.deployment_target
  spec.swift_version = YXConfig.swift_version
  spec.source       = { :git => '', :tag => spec.version.to_s }
  spec.source_files = ['NEAdaptiveUIKitSwiftUI/Classes/**/*', 'AutoReport/**/*.m']
  YXConfig.pod_target_xcconfig(spec)

  spec.dependency 'NEBaseUIKitSwiftUI'
end
