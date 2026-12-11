# rbs_inline: enabled

require "json"
require "digest"
require "fileutils"

# Responsibility: keep what one version of the app wrote to the stores that
# outlive a deploy (job queues, the cache, cookies), as JSON lines in a
# folder, and read a folder back.
# Boundary: it knows nothing of Rails; a record is a plain Hash.
module Tidemark
  class Archive
    # @rbs folder: String
    def initialize(folder)
      @folder = folder
      @seen = {} #: Hash[String, true]
    end

    # One file per process, so parallel test workers never share a file.
    # A record seen once is kept once: the suite writes the same shape many times.
    # @rbs record: Hash[String, untyped]
    # @rbs return: void
    def add(record)
      key = Digest::SHA256.hexdigest(JSON.generate(record.except("payload", "raw", "key")))
      return if @seen[key]

      @seen[key] = true
      FileUtils.mkdir_p(@folder)
      File.open(File.join(@folder, "#{record.fetch("kind")}-#{Process.pid}.jsonl"), "a") { |file| file.puts(JSON.generate(record)) }
    end

    # @rbs return: Array[Hash[String, untyped]]
    def records
      lines = Dir.glob(File.join(@folder, "*.jsonl")).sort.flat_map { |path| File.readlines(path, chomp: true) }
      unique = lines.map { |line| JSON.parse(line) }.uniq { |record| record.except("payload", "raw", "key") }
      unique.sort_by { |record| [record["kind"], record["name"].to_s, JSON.generate(record["shape"])] }
    end
  end
end
