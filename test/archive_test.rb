require "test_helper"
require "tmpdir"

class ArchiveTest < Minitest::Test
  def test_keeps_one_record_per_shape_and_reads_them_back_in_order
    Dir.mktmpdir do |folder|
      archive = Tidemark::Archive.new(File.join(folder, "nested", "base"))
      archive.add({ "kind" => "cookie", "name" => "participant_*", "key" => "participant_AAAA", "shape" => "String", "raw" => "one" })
      archive.add({ "kind" => "cookie", "name" => "participant_*", "key" => "participant_BBBB", "shape" => "String", "raw" => "two" })
      archive.add({ "kind" => "job", "name" => "RoomSummaryJob", "shape" => { "Array" => ["Room record"] }, "payload" => {} })

      records = Tidemark::Archive.new(File.join(folder, "nested", "base")).records
      assert_equal [["cookie", "participant_*"], ["job", "RoomSummaryJob"]], records.map { |record| record.values_at("kind", "name") }
      assert_equal "one", records.first["raw"]
    end
  end
end
