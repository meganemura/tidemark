# Reads ARGV[0] (and ARGV[1], this version's own record) with this version.
require_relative "app"
require "tidemark/check"
written, current = ARGV
Tidemark::Check.new(Tidemark::Archive.new(written), current && Tidemark::Archive.new(current)).findings.each do |finding|
  puts JSON.generate(finding.to_h)
end
