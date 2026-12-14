Pod::Spec.new do |s|
  s.name = 'cantus_pdf'
  s.version = '0.1.1'
  s.summary = 'System glyph outlines for CantusKit PDF export.'
  s.homepage = 'https://github.com/CathAssist/CantusKit'
  s.license = { :type => 'Unspecified' }
  s.author = 'CantusKit'
  s.source = { :path => '.' }
  s.source_files = 'cantus_pdf/Sources/cantus_pdf/**/*.swift'
  s.dependency 'Flutter'
  s.ios.deployment_target = '13.0'
  s.swift_version = '5.0'
end
