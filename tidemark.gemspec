# frozen_string_literal: true

require_relative "lib/tidemark/version"

Gem::Specification.new do |spec|
  spec.name = "tidemark"
  spec.version = Tidemark::VERSION
  spec.summary = "Keep what each version of a Rails app writes to its queues, cache and cookies, and check that the next version still reads it"
  spec.authors = ["meganemura"]
  spec.homepage = "https://github.com/meganemura/tidemark"
  spec.license = "MIT"
  spec.metadata = {
    "source_code_uri" => spec.homepage,
    "changelog_uri" => "#{spec.homepage}/blob/main/CHANGELOG.md",
    "bug_tracker_uri" => "#{spec.homepage}/issues",
    "rubygems_mfa_required" => "true"
  }
  spec.required_ruby_version = ">= 3.3"
  spec.files = Dir["lib/**/*.rb", "sig/**/*.rbs", "sig/manifest.yaml", "exe/*", "README.md", "README.ja.md", "LICENSE", "CHANGELOG.md"]
  spec.bindir = "exe"
  spec.executables = ["tidemark"]
  # No runtime dependency: tidemark records and checks inside the app, with
  # the app's own Rails.
end
