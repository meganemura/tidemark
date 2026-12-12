require "test_helper"
require "json"
require "open3"
require "rbconfig"
require "tmpdir"

# Records the invented bakery's two versions in separate processes, as two
# deploys would, and checks each record with the other version's code.
class BakeryTest < Minitest::Test
  BAKERY = File.expand_path("fixtures/bakery", __dir__)
  LIB = File.expand_path("../lib", __dir__)

  def test_the_new_version_reads_what_the_old_version_wrote
    assert_equal [
      ["broken", "cache", "loaf/*", "reading the entry raises TypeError: struct Loaf not compatible (struct size differs)"],
      ["broken", "job", "BakeJob", "perform does not take these arguments: keyword oven: missing"],
      ["broken", "job", "CleanJob", "no job class CleanJob: the job fails on every attempt"],
      ["broken", "job", "WrapJob", "perform does not take these arguments: unknown keyword \"gift\""],
      ["changed", "cache", "order/*", "the entry loads, but this version writes {\"Hash\":{},\"ColonStrings\":{\":gift\":\"false\"}}, not {\"Hash\":{\":gift\":\"false\"},\"ColonStrings\":{}}; old values reach code that expects the new shape"],
      ["changed", "cache", "stock/*", "the entry loads, but this version writes {\"Hash\":{\"1\":\"false\"},\"IntegerKeys\":{}}, not {\"Hash\":{},\"IntegerKeys\":{\"1\":\"false\"}}; old values reach code that expects the new shape"],
      ["changed", "cookie", "customer_*", "the cookie reads, but this version writes {\"Hash\":{\"since\":\"Integer\",\"token\":\"String\"}}, not \"String\""],
      ["changed", "job", "PackJob", "perform takes them, but this version enqueues {\"Array\":[{\"Hash\":{},\"ColonStrings\":{\":gift\":\"false\"}}]}, not {\"Array\":[{\"Hash\":{\":gift\":\"false\"},\"ColonStrings\":{}}]}"],
      ["miss", "cache", "crumb/*", "the entry does not load (undefined class/module Crumb), so every old entry is computed again after the deploy"],
      ["unread", "cookie", "theme", "this version never reads this cookie"],
      ["ok", "cookie", "newsletter", "the cookie reads with the shape this version writes"],
      ["ok", "cookie", "pickup", "the cookie reads with the shape this version writes"],
      ["ok", "cookie", "wholesale", "the cookie reads with the shape this version writes"]
    ], check("head", records.fetch("base"), records.fetch("head"))
  end

  def test_the_old_version_reads_what_the_new_version_writes
    assert_equal [
      ["broken", "cache", "loaf/*", "reading the entry raises TypeError: struct Loaf not compatible (struct size differs)"],
      ["broken", "job", "BakeJob", "perform does not take these arguments: it takes at most 1 positional, got 2"],
      ["broken", "job", "SweepJob", "no job class SweepJob: the job fails on every attempt"],
      ["changed", "cache", "order/*", "the entry loads, but this version writes {\"Hash\":{\":gift\":\"false\"},\"ColonStrings\":{}}, not {\"Hash\":{},\"ColonStrings\":{\":gift\":\"false\"}}; old values reach code that expects the new shape"],
      ["changed", "cache", "stock/*", "the entry loads, but this version writes {\"Hash\":{},\"IntegerKeys\":{\"1\":\"false\"}}, not {\"Hash\":{\"1\":\"false\"},\"IntegerKeys\":{}}; old values reach code that expects the new shape"],
      ["changed", "cookie", "customer_*", "the cookie reads, but this version writes \"String\", not {\"Hash\":{\"since\":\"Integer\",\"token\":\"String\"}}"],
      ["changed", "job", "PackJob", "perform takes them, but this version enqueues {\"Array\":[{\"Hash\":{\":gift\":\"false\"},\"ColonStrings\":{}}]}, not {\"Array\":[{\"Hash\":{},\"ColonStrings\":{\":gift\":\"false\"}}]}"],
      ["ok", "cookie", "pickup", "the cookie reads with the shape this version writes"]
    ], check("base", records.fetch("head"), records.fetch("base"))
  end

  def test_a_version_reads_everything_it_wrote_itself
    verdicts = check("base", records.fetch("base"), records.fetch("base")).map(&:first)
    assert_equal ["ok"] * 13, verdicts
  end

  def test_the_original_bytes_disambiguate_a_legacy_ledger
    # Both versions used to record the same shape, even though the cache
    # and the job each retain the type of the key.
    Dir.mktmpdir do |folder|
      old = { "Hash" => { ":gift" => "false" } }
      Tidemark::Archive.new(records.fetch("head")).records.each do |record|
        next unless %w[order/* PackJob].include?(record["name"]) && record["kind"] != "read"

        record["shape"] = record["kind"] == "job" ? { "Array" => [old] } : old
        dir = File.join(folder, record.fetch("kind"))
        FileUtils.mkdir_p(dir)
        File.write(File.join(dir, "old.json"), JSON.generate(record))
      end
      assert_equal %w[ok ok], check("head", folder, records.fetch("head")).map(&:first)
      assert_equal %w[changed changed], check("base", folder, records.fetch("base")).map(&:first)
      assert_equal %w[ok ok], check("head", folder, folder).map(&:first)
    end
  end

  def test_a_legacy_numeric_cache_key_is_read_from_the_saved_bytes
    Dir.mktmpdir do |folder|
      record = Tidemark::Archive.new(records.fetch("base")).records.find { |r| r["name"] == "stock/*" && r["kind"] == "cache" }
      Tidemark::Archive.new(folder).add(record.merge("shape" => { "Hash" => { "1" => "false" } }))
      assert_equal ["ok"], check("base", folder, folder).map(&:first)
      assert_equal ["ok"], check("base", folder, records.fetch("base")).map(&:first)
      assert_equal ["changed"], check("head", folder, records.fetch("head")).map(&:first)
    end
  end

  def test_a_record_keeps_no_value_in_its_shape
    shapes = Dir[File.join(records.fetch("base"), "*.jsonl")].flat_map { |path| File.readlines(path).map { |line| JSON.parse(line)["shape"] } }
    refute_match(/rye|dark|token/, JSON.generate(shapes))
  end

  def test_plain_cookies_keep_the_text_the_next_request_reads
    { "base" => "false", "head" => "1" }.each do |version, text|
      cookie = Tidemark::Archive.new(records.fetch(version)).records.find { |record| record["name"] == "pickup" && record["kind"] == "cookie" }
      assert_equal ["String", text], cookie.values_at("shape", "raw")
    end
  end

  def test_a_plain_false_recorded_by_an_older_version_is_read_as_text
    Dir.mktmpdir do |folder|
      Tidemark::Archive.new(folder).add({ "kind" => "cookie", "name" => "pickup", "key" => "pickup", "jar" => "plain", "shape" => "false", "raw" => false })
      assert_equal ["ok"], check("head", folder, records.fetch("head")).map(&:first)
    end
  end

  def test_false_survives_signing_and_encryption
    cookies = Tidemark::Archive.new(records.fetch("base")).records.select do |record|
      record["kind"] == "cookie" && %w[newsletter wholesale].include?(record["name"])
    end
    assert_equal [["signed", "false"], ["encrypted", "false"]], cookies.map { |record| record.values_at("jar", "shape") }
  end

  def test_the_ledger_keeps_what_the_old_version_wrote_after_the_new_version_stops_writing_it
    ledger = File.join(Dir.mktmpdir("tidemark-ledger"), ".tidemark")
    keep = ->(version, day) { run_command("keep", records.fetch(version), "--into", ledger, "--today", day) }
    assert_equal "#{ledger}: 13 added, 0 retired, 0 written again, 0 past their lifetime\n", keep.call("base", "2026-12-01")
    assert_equal "#{ledger}: 7 added, 12 retired, 0 written again, 0 past their lifetime\n", keep.call("head", "2026-12-02")

    findings = check("head", ledger, records.fetch("head"), env: { "BAKERY_SECRET" => "another machine" * 4 })
    assert_equal ["ok"] * 10, findings.select { |finding| finding.first == "ok" }.map(&:first)
    assert_equal [
      ["broken", "cache", "loaf/*", "reading the entry raises TypeError: struct Loaf not compatible (struct size differs) (no longer written since 2026-12-02)"],
      ["broken", "job", "BakeJob", "perform does not take these arguments: keyword oven: missing (no longer written since 2026-12-02)"],
      ["broken", "job", "CleanJob", "no job class CleanJob: the job fails on every attempt (no longer written since 2026-12-02)"],
      ["broken", "job", "WrapJob", "perform does not take these arguments: unknown keyword \"gift\" (no longer written since 2026-12-02)"],
      ["changed", "cache", "order/*", "the entry loads, but this version writes {\"Hash\":{},\"ColonStrings\":{\":gift\":\"false\"}}, not {\"Hash\":{\":gift\":\"false\"},\"ColonStrings\":{}}; old values reach code that expects the new shape (no longer written since 2026-12-02)"],
      ["changed", "cache", "stock/*", "the entry loads, but this version writes {\"Hash\":{\"1\":\"false\"},\"IntegerKeys\":{}}, not {\"Hash\":{},\"IntegerKeys\":{\"1\":\"false\"}}; old values reach code that expects the new shape (no longer written since 2026-12-02)"],
      ["changed", "cookie", "customer_*", "the cookie reads, but this version writes {\"Hash\":{\"since\":\"Integer\",\"token\":\"String\"}}, not \"String\" (no longer written since 2026-12-02)"],
      ["changed", "job", "PackJob", "perform takes them, but this version enqueues {\"Array\":[{\"Hash\":{},\"ColonStrings\":{\":gift\":\"false\"}}]}, not {\"Array\":[{\"Hash\":{\":gift\":\"false\"},\"ColonStrings\":{}}]} (no longer written since 2026-12-02)"],
      ["miss", "cache", "crumb/*", "the entry does not load (undefined class/module Crumb), so every old entry is computed again after the deploy (no longer written since 2026-12-02)"],
      ["unread", "cookie", "theme", "this version never reads this cookie (no longer written since 2026-12-02)"]
    ], findings.reject { |finding| finding.first == "ok" }
  end

  private

  # One recording per version for the whole class: each boots Rails.
  def records
    self.class.instance_variable_get(:@records) || self.class.instance_variable_set(:@records, record_both)
  end

  def record_both
    folder = Dir.mktmpdir("tidemark-bakery")
    Minitest.after_run { FileUtils.rm_rf(folder) }
    %w[base head].to_h do |version|
      out = File.join(folder, version)
      run_ruby(version, "record.rb", env: { "TIDEMARK_RECORD" => out })
      [version, out]
    end
  end

  def check(version, written, current, env: {})
    run_ruby(version, "check.rb", written, current, env:).lines.map { |line| JSON.parse(line).values_at("verdict", "kind", "name", "detail") }
  end

  def run_command(*args)
    out, err, status = Open3.capture3(RbConfig.ruby, File.expand_path("../exe/tidemark", __dir__), *args)
    assert status.success?, err
    out
  end

  def run_ruby(version, script, *args, env: {})
    out, err, status = Open3.capture3({ "BAKERY_VERSION" => version }.merge(env), RbConfig.ruby, "-I", LIB, File.join(BAKERY, script), *args)
    assert status.success?, err
    out
  end
end
