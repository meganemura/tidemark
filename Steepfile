# Checks lib/ against sig/, which rbs-inline writes from the comments in lib/,
# and sig-deps/, the few parts of Rails that lib/ calls. tidemark runs inside
# the app's own Rails, so it ships no Rails signatures.
target :lib do
  signature "sig", "sig-deps"
  check "lib"
  ignore "lib/tidemark/runner.rb"
  library "json", "digest", "fileutils", "base64", "yaml", "erb", "date"

  configure_code_diagnostics do |hash|
    hash[Steep::Diagnostic::Ruby::UnexpectedError] = :error
  end
end
