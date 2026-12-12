require "test_helper"
require "tidemark/ledger"
require "open3"
require "rbconfig"
require "tmpdir"

class LedgerTest < Minitest::Test
  EXE = File.expand_path("../exe/tidemark", __dir__)
  DAY = Date.new(2026, 12, 1)

  def setup
    @folder = Dir.mktmpdir("tidemark-ledger")
  end

  def teardown
    FileUtils.rm_rf(@folder)
  end

  def test_a_shape_the_code_stops_writing_is_retired_then_dropped_after_its_lifetime
    ledger = Tidemark::Ledger.new(File.join(@folder, "ledger"))
    assert_equal change(1, 0, 0, 0), ledger.keep(written_by("a", job("BakeJob", "Integer")), today: DAY)
    assert_equal change(0, 1, 0, 0), ledger.keep(written_by("b"), today: DAY + 1)
    assert_equal "2026-12-02", ledger.entries.values.fetch(0)["retired"]
    assert_equal change(0, 0, 0, 0), ledger.keep(written_by("c"), today: DAY + 31)
    assert_equal change(0, 0, 0, 1), ledger.keep(written_by("d"), today: DAY + 32)
    assert_empty ledger.entries
  end

  def test_a_shape_written_again_is_no_longer_retired
    ledger = Tidemark::Ledger.new(File.join(@folder, "ledger"))
    ledger.keep(written_by("a", job("BakeJob", "Integer")), today: DAY)
    ledger.keep(written_by("b"), today: DAY + 1)
    assert_equal change(0, 0, 1, 0), ledger.keep(written_by("c", job("BakeJob", "Integer")), today: DAY + 2)
    refute ledger.entries.values.fetch(0).key?("retired")
    assert_equal "2026-12-01", ledger.entries.values.fetch(0)["since"]
  end

  def test_a_cache_entry_with_a_short_expiry_is_dropped_sooner
    ledger = Tidemark::Ledger.new(File.join(@folder, "ledger"))
    ledger.keep(written_by("a", { "kind" => "cache", "name" => "loaf/*", "shape" => "String", "expires_in" => 3600, "raw" => "x" }), today: DAY)
    ledger.keep(written_by("b"), today: DAY)
    assert_equal change(0, 0, 0, 1), ledger.keep(written_by("c"), today: DAY + 2)
  end

  def test_a_legacy_colon_key_cannot_hide_a_new_write_in_the_ledger
    assert_legacy_key_kept(:gift, ":gift")
  end

  def test_a_legacy_numeric_key_cannot_hide_a_new_write_in_the_ledger
    assert_legacy_key_kept(1, "1")
  end

  # Over generated runs: after keep, the ledger holds every shape the run
  # wrote, keeping again changes nothing, and reads are never kept.
  def test_keeps_every_written_shape_and_keeping_twice_changes_nothing
    random = Random.new(Integer(ENV.fetch("SEED", 20261212)))
    ledger = Tidemark::Ledger.new(File.join(@folder, "ledger"))
    40.times do |index|
      records = Array.new(random.rand(0..5)) do
        kind = %w[job cache cookie read].sample(random: random)
        { "kind" => kind, "name" => "name_#{random.rand(4)}", "shape" => %w[String Integer nil].sample(random: random), "raw" => random.rand.to_s }
      end
      archive = written_by("run#{index}", *records)
      today = DAY + index
      ledger.keep(archive, today: today)
      kept = ledger.entries
      written = archive.records.reject { |record| record["kind"] == "read" }
      written.each { |record| assert kept.key?(Tidemark::Ledger.identity(record)), record.inspect }
      assert kept.values.none? { |entry| entry["kind"] == "read" }
      assert_equal change(0, 0, 0, 0), ledger.keep(archive, today: today)
    end
  end

  def test_the_command_keeps_a_run_and_frozen_fails_until_the_ledger_is_kept
    archive = written_by("a", job("BakeJob", "Integer"))
    ledger = File.join(@folder, ".tidemark")
    out, status = command("keep", archive_folder("a"), "--into", ledger, "--frozen", "--today", "2026-12-01")
    assert_equal [1, "#{ledger}: 1 added, 0 retired, 0 written again, 0 past their lifetime\n"], [status.exitstatus, out]
    out, status = command("keep", archive_folder("a"), "--into", ledger, "--today", "2026-12-01")
    assert_equal [0, "#{ledger}: 1 added, 0 retired, 0 written again, 0 past their lifetime\n"], [status.exitstatus, out]
    _, status = command("keep", archive_folder("a"), "--into", ledger, "--frozen", "--today", "2026-12-01")
    assert_equal 0, status.exitstatus
    assert archive
  end

  private

  def assert_legacy_key_kept(key, spelling)
    ledger = Tidemark::Ledger.new(File.join(@folder, "ledger"))
    old = { "kind" => "cache", "name" => "order", "shape" => { "Hash" => { spelling => "false" } }, "raw" => "kept" }
    ledger.keep(written_by("old", old), today: DAY)
    values = [{ key => false }, { spelling => false }, { key => true, spelling => false }]
    rows = values.map { |value| old.merge("shape" => Tidemark::Shape.of(value), "raw" => "new") }
    run = written_by("current", *rows)
    assert_equal 3, run.records.size
    assert_equal change(3, 1, 0, 0), ledger.keep(run, today: DAY + 1)
    assert_equal change(0, 0, 0, 0), ledger.keep(run, today: DAY + 1)
    assert_equal old.merge("since" => DAY.iso8601, "retired" => (DAY + 1).iso8601), ledger.entries.fetch(Tidemark::Ledger.identity(old))
  end

  def change(added, retired, back, dropped)
    Tidemark::Ledger::Change.new(added:, retired:, back:, dropped:)
  end

  def job(name, shape)
    { "kind" => "job", "name" => name, "queue" => "default", "shape" => { "Array" => [shape] }, "payload" => { "job_class" => name } }
  end

  def archive_folder(name) = File.join(@folder, "runs", name)

  def written_by(name, *records)
    archive = Tidemark::Archive.new(archive_folder(name))
    FileUtils.mkdir_p(archive_folder(name))
    records.each { |record| archive.add(record) }
    archive
  end

  def command(*args)
    out, _err, status = Open3.capture3(RbConfig.ruby, EXE, *args)
    [out, status]
  end
end
