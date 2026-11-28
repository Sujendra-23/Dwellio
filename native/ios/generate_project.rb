require 'xcodeproj'
project = Xcodeproj::Project.new('Dwellio.xcodeproj')
app=project.new_target(:application,'Dwellio',:ios,'16.0')
sources=project.main_group.new_group('Sources','Sources')
Dir.glob('Sources/**/*.swift').sort.each{|path|app.add_file_references([sources.new_file(path.delete_prefix("Sources/"))])}
resources=project.main_group.new_group('Resources','Resources')
['Resources/catalog.json','Resources/account-config.json','Resources/Assets.xcassets'].each{|p|app.resources_build_phase.add_file_reference(resources.new_file(File.basename(p)))}
app.build_configurations.each do |config|
 s=config.build_settings
 s['CODE_SIGN_IDENTITY[sdk=iphonesimulator*]']='-'
 s['CODE_SIGN_ENTITLEMENTS[sdk=iphonesimulator*]']='Resources/Simulator.entitlements'
 s['PRODUCT_BUNDLE_IDENTIFIER']=config.name=='Debug' ? 'com.dwellio.dwellio.dev' : 'com.dwellio.dwellio'
 s['INFOPLIST_FILE']='Resources/Info.plist';s['SWIFT_VERSION']='5.0';s['TARGETED_DEVICE_FAMILY']='1,2';s['ASSETCATALOG_COMPILER_APPICON_NAME']='AppIcon';s['CODE_SIGN_STYLE']='Automatic';s['ENABLE_USER_SCRIPT_SANDBOXING']='YES';s['SWIFT_EMIT_LOC_STRINGS']='YES'
end
ui=project.new_target(:ui_test_bundle,'DwellioUITests',:ios,'16.0');ui.add_dependency(app)
testgroup=project.main_group.new_group('UITests','UITests')
Dir.glob('UITests/*.swift').each{|p|ui.add_file_references([testgroup.new_file(File.basename(p))])}
ui.build_configurations.each{|c|c.build_settings['PRODUCT_BUNDLE_IDENTIFIER']='com.dwellio.dwellio.uitests';c.build_settings['GENERATE_INFOPLIST_FILE']='YES';c.build_settings['SWIFT_VERSION']='5.0';c.build_settings['TEST_TARGET_NAME']='Dwellio';c.build_settings['TARGETED_DEVICE_FAMILY']='1,2'}
project.save
scheme=Xcodeproj::XCScheme.new;scheme.add_build_target(app);scheme.set_launch_target(app);scheme.add_test_target(ui);scheme.save_as(project.path,'Dwellio',true)
