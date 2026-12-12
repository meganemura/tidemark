# rbs_inline: enabled

require "json"
require "date"
require "digest"
require "fileutils"
require_relative "archive"

# Responsibility: the record of every shape the app has written and may still
# find in a store, kept in the repository (`.tidemark/`) and brought up to
# date by each pull request from that pull request's own test run.
# A shape the suite no longer writes is retired, not removed: jobs, cache
# entries and cookies written by the code already deployed stay until their
# lifetime passes.
# Boundary: it reads and writes files only; it never boots the app.
module Tidemark
  class Ledger
    # @rbs @folder: String
    # @rbs @lifetimes: Hash[String, Integer]

    # Days a written thing can stay after the code stops writing it.
    # A job: retries and scheduled runs. A cache entry: Solid Cache's default
    # max_age, unless the entry says a shorter expires_in. A cookie: browsers
    # cap a cookie's life at 400 days.
    LIFETIMES = { "job" => 30, "cache" => 14, "cookie" => 400 }.freeze #: Hash[String, Integer]

    KINDS = LIFETIMES.keys.freeze #: Array[String]

    Change = Data.define(
      :added, #: Integer
      :retired, #: Integer
      :back, #: Integer
      :dropped #: Integer
    )

    # @rbs folder: String
    # @rbs lifetimes: Hash[String, Integer]
    def initialize(folder, lifetimes: LIFETIMES)
      @folder = folder
      @lifetimes = LIFETIMES.merge(lifetimes)
    end

    # @rbs record: Hash[String, untyped]
    # @rbs return: String
    def self.identity(record)
      Digest::SHA256.hexdigest(JSON.generate(record.except("payload", "raw", "key", "since", "retired")))[0, 16].to_s
    end

    # Brings the ledger up to date with one test run. With dry, it writes
    # nothing and only says what would change.
    # @rbs run: Archive
    # @rbs today: Date
    # @rbs dry: bool
    # @rbs return: Change
    def keep(run, today: Date.today, dry: false)
      written = run.records.select { |record| KINDS.include?(record["kind"]) }.to_h { |record| [Ledger.identity(record), record] }
      kept = entries
      added = written.keys - kept.keys
      retired = [] #: Array[String]
      back = [] #: Array[String]
      dropped = [] #: Array[String]
      kept.each do |id, entry|
        if written.key?(id)
          back << id if entry["retired"]
        elsif !entry["retired"]
          retired << id
        elsif today - Date.iso8601(entry["retired"]) > lifetime(entry)
          dropped << id
        end
      end
      return Change.new(added: added.size, retired: retired.size, back: back.size, dropped: dropped.size) if dry

      added.each { |id| write(id, written.fetch(id).merge("since" => today.iso8601)) }
      retired.each { |id| write(id, kept.fetch(id).merge("retired" => today.iso8601)) }
      back.each { |id| write(id, kept.fetch(id).except("retired")) }
      dropped.each { |id| File.delete(path(kept.fetch(id)["kind"], id)) }
      Change.new(added: added.size, retired: retired.size, back: back.size, dropped: dropped.size)
    end

    # @rbs return: Hash[String, Hash[String, untyped]]
    def entries
      Dir.glob(File.join(@folder, "*", "*.json")).sort.to_h do |file|
        [File.basename(file, ".json"), JSON.parse(File.read(file))]
      end
    end

    private

    # A cache entry with a shorter expires_in is gone sooner.
    # @rbs entry: Hash[String, untyped]
    # @rbs return: Integer
    def lifetime(entry)
      days = @lifetimes.fetch(entry["kind"])
      expires = entry["expires_in"]
      expires ? [days, (expires.to_f / 86_400).ceil].min : days
    end

    # @rbs kind: String
    # @rbs id: String
    # @rbs return: String
    def path(kind, id)
      File.join(@folder, kind, "#{id}.json")
    end

    # One file per shape, so two pull requests that each add a shape do not
    # touch the same file.
    # @rbs id: String
    # @rbs entry: Hash[String, untyped]
    # @rbs return: void
    def write(id, entry)
      file = path(entry.fetch("kind"), id)
      FileUtils.mkdir_p(File.dirname(file))
      File.write(file, "#{JSON.pretty_generate(entry)}\n")
    end
  end
end
