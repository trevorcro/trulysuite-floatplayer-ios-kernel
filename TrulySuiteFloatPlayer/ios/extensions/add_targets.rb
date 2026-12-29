# Float Player's Share Extension target (ShareLink), added to the Xcode
# project on the Mac that builds it (2026-12-29). tools/apple/apple_build.yml
# runs this (`ruby ios/extensions/add_targets.rb`, from the app's folder,
# before `flutter build ios --config-only`) in the runner's checkout only; it
# can be run any number of times.
#
# After Screen Capture's add_targets.rb, which explains each step. LOGGED
# DUPLICATION: Screen Capture, Spam Shield, Keyboard and this one each hold
# their own copy of the target making; one shared Ruby file for all four needs
# apple_build.ps1 to copy it into every build repo.
#
# Different here: no entitlements (no App Group, the link goes in the app's
# address), and APPLICATION_EXTENSION_API_ONLY is off, for the one call that
# opens the app (ShareViewController.swift).
require 'xcodeproj'

EXT_NAME = 'ShareLink'
EXT_ID = "com.trulysuite.floatplayer.#{EXT_NAME}"
DEPLOYMENT = '16.0'

project = Xcodeproj::Project.open(File.join(File.expand_path('..', __dir__), 'Runner.xcodeproj'))
runner = project.targets.find { |t| t.name == 'Runner' }
abort 'add_targets.rb: no Runner target' unless runner

# The files
extensions_group = project.main_group.children.find { |g| g.display_name == 'extensions' } ||
                   project.main_group.new_group('extensions', 'extensions')
ext_group = extensions_group.children.find { |g| g.display_name == EXT_NAME } ||
            extensions_group.new_group(EXT_NAME, EXT_NAME)

def file_in(group, name)
  group.files.find { |f| f.path == name } || group.new_reference(name)
end

swift_ref = file_in(ext_group, 'ShareViewController.swift')
file_in(ext_group, 'Info.plist')
xcconfig_ref = file_in(ext_group, "#{EXT_NAME}.xcconfig")

# The target
ext = project.targets.find { |t| t.name == EXT_NAME } ||
      project.new_target(:app_extension, EXT_NAME, :ios, DEPLOYMENT, nil, :swift)
unless ext.source_build_phase.files_references.include?(swift_ref)
  ext.add_file_references([swift_ref])
end

# Debug, Release and Profile, each from Release's settings when missing.
configs = ext.build_configuration_list
%w[Debug Release Profile].each do |name|
  next if configs[name]
  source = configs['Release'] || configs.build_configurations.first
  copy = project.new(Xcodeproj::Project::Object::XCBuildConfiguration)
  copy.name = name
  copy.build_settings = Marshal.load(Marshal.dump(source.build_settings))
  configs.build_configurations << copy
end

ext.build_configurations.each do |config|
  config.base_configuration_reference = xcconfig_ref
  s = config.build_settings
  s['PRODUCT_BUNDLE_IDENTIFIER'] = EXT_ID
  s['PRODUCT_NAME'] = '$(TARGET_NAME)'
  s['INFOPLIST_FILE'] = "extensions/#{EXT_NAME}/Info.plist"
  s['GENERATE_INFOPLIST_FILE'] = 'NO'
  s['CODE_SIGN_STYLE'] = 'Automatic'
  s['IPHONEOS_DEPLOYMENT_TARGET'] = DEPLOYMENT
  s['SWIFT_VERSION'] = '5.0'
  s['TARGETED_DEVICE_FAMILY'] = '1,2'
  s['SDKROOT'] = 'iphoneos'
  s['SKIP_INSTALL'] = 'YES'
  s['APPLICATION_EXTENSION_API_ONLY'] = 'NO'
  s['ENABLE_BITCODE'] = 'NO'
  s['LD_RUNPATH_SEARCH_PATHS'] = ['$(inherited)', '@executable_path/Frameworks',
                                  '@executable_path/../../Frameworks']
  s['SWIFT_OPTIMIZATION_LEVEL'] = config.name == 'Debug' ? '-Onone' : '-O'
end

# Embedded in Runner, before Thin Binary, and built first.
embed = runner.copy_files_build_phases.find { |p| p.name == 'Embed App Extensions' } ||
        runner.new_copy_files_build_phase('Embed App Extensions')
embed.dst_subfolder_spec = '13' # PlugIns
embed.dst_path = ''
unless embed.files_references.include?(ext.product_reference)
  build_file = embed.add_file_reference(ext.product_reference, true)
  build_file.settings = { 'ATTRIBUTES' => ['RemoveHeadersOnCopy'] }
end
thin = runner.build_phases.index { |p| p.respond_to?(:name) && p.name == 'Thin Binary' }
runner.build_phases.move(embed, thin) if thin && runner.build_phases.index(embed) > thin
runner.add_dependency(ext) unless runner.dependencies.any? { |d| d.target == ext }

project.save
puts "add_targets.rb (Float Player): #{EXT_NAME} is in Runner"
