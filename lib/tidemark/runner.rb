# Responsibility: the check's output, run inside the booted app by `tidemark
# check` through `bin/rails runner`. ARGV is WRITTEN [CURRENT] [--json].
require_relative "check"

json = ARGV.delete("--json")
written, current = ARGV
findings = Tidemark::Check.new(Tidemark::Archive.new(written.to_s), current && Tidemark::Archive.new(current)).findings
if json
  findings.each { |finding| puts JSON.generate(finding.to_h) }
else
  findings.each { |finding| puts format("%-8s %-7s %-40s %s", finding.verdict, finding.kind, finding.name, finding.detail) }
  counts = Tidemark::Check::VERDICTS.filter_map do |verdict|
    count = findings.count { |finding| finding.verdict == verdict }
    "#{count} #{verdict}" if count.positive?
  end
  puts "#{findings.size} records: #{counts.join(", ")}"
end
exit(findings.any? { |finding| Tidemark::Check::FAILING.include?(finding.verdict) } ? 1 : 0)
