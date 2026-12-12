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
    # @rbs @folder: String
    # @rbs @seen: Hash[String, true]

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

    # Reads a test run's JSON lines and a ledger's one file per shape alike.
    # @rbs return: Array[Hash[String, untyped]]
    def records
      lines = Dir.glob(File.join(@folder, "*.jsonl")).sort.flat_map { |path| File.readlines(path, chomp: true) }
      kept = Dir.glob(File.join(@folder, "*", "*.json")).sort.map { |path| File.read(path) }
      unique = (lines + kept).map { |text| JSON.parse(text) }.uniq { |record| record.except("payload", "raw", "key", "since", "retired") }
      unique.sort_by { |record| [record["kind"], record["name"].to_s, JSON.generate(record["shape"])] }
    end
  end
end
