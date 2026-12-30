require 'xcodeproj'
require 'rexml/document'
project_path = 'ios/Runner.xcodeproj'
project = Xcodeproj::Project.open(project_path)
app = project.targets.find { |target| target.name == 'Runner' }
abort 'Runner target not found' unless app
test = project.new_target(:ui_test_bundle, 'ScreenshotUITests', :ios, '16.4')
test.add_dependency(app)
group = project.main_group.new_group('ScreenshotUITests', 'ScreenshotUITests')
test.add_file_references([group.new_file('ScreenshotUITests.swift')])
test.build_configurations.each do |config|
  settings = config.build_settings
  # Keep the generated test wrapper and executable names nonempty.
  settings['PRODUCT_NAME'] = 'ScreenshotUITests'
  settings['PRODUCT_MODULE_NAME'] = 'ScreenshotUITests'
  settings['EXECUTABLE_NAME'] = 'ScreenshotUITests'
  settings['PRODUCT_BUNDLE_IDENTIFIER'] = ENV.fetch('SCREENSHOT_TEST_BUNDLE')
  settings['GENERATE_INFOPLIST_FILE'] = 'YES'
  settings['TEST_TARGET_NAME'] = 'Runner'
  settings['TARGETED_DEVICE_FAMILY'] = '1,2'
  settings['SWIFT_VERSION'] = '5.0'
  settings['CODE_SIGN_STYLE'] = 'Automatic'
  settings['LD_RUNPATH_SEARCH_PATHS'] = ['$(inherited)', '@executable_path/Frameworks', '@loader_path/Frameworks']
end
attributes = project.root_object.attributes
attributes['TargetAttributes'] ||= {}
attributes['TargetAttributes'][test.uuid] = { 'TestTargetID' => app.uuid }
project.save

# Preserve the Flutter scheme's build preparation, but run only the
# generated UI test rather than the project's ordinary unit tests.
scheme_dir = File.join(project_path, 'xcshareddata', 'xcschemes')
doc = REXML::Document.new(File.read(File.join(scheme_dir, 'Runner.xcscheme')))
testables = doc.elements['Scheme/TestAction/Testables']
testables.elements.to_a.each { |element| testables.delete_element(element) }
ref = testables.add_element('TestableReference', {'skipped' => 'NO', 'parallelizable' => 'NO'})
ref.add_element('BuildableReference', {
  'BuildableIdentifier' => 'primary',
  'BlueprintIdentifier' => test.uuid,
  'BuildableName' => 'ScreenshotUITests.xctest',
  'BlueprintName' => test.name,
  'ReferencedContainer' => 'container:Runner.xcodeproj'
})
File.open(File.join(scheme_dir, 'ScreenshotUITests.xcscheme'), 'w') { |file| doc.write(file, 2) }
