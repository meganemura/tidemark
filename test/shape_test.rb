require "test_helper"

class ShapeTest < Minitest::Test
  Row = Data.define(:act, :score)
  Point = Struct.new(:x)

  class Plain
    def initialize = @name = "Aki"
  end

  def test_keeps_classes_and_names_never_values
    shape = Tidemark::Shape.of({ rows: [Row.new(act: "Duo", score: 91.5)], "plain" => Plain.new })
    assert_equal({ "Hash" => { ":rows" => { "Array" => [{ "ShapeTest::Row" => { "act" => "String", "score" => "Float" } }] },
                               "plain" => { "ShapeTest::Plain" => { "@name" => "String" } } }, "ColonStrings" => {} }, shape)
  end

  def test_colon_strings_and_symbols_survive_together_in_any_order
    random = Random.new(20261212)
    100.times do
      name = ":" * random.rand(0..5) + random.rand(100).to_s
      keys = [name.to_sym, ":#{name}", "ColonStrings", "Hash"]
      value = keys.to_h { |key| [key, "rye"] }
      expected = { "Hash" => { ":#{name}" => "String", "ColonStrings" => "String", "Hash" => "String" },
                   "ColonStrings" => { ":#{name}" => "String" } }
      assert_equal JSON.generate(expected), JSON.generate(Tidemark::Shape.of(value.to_a.shuffle(random: random).to_h))
    end
  end

  def test_an_array_lists_each_shape_once
    assert_equal({ "Array" => ["Integer", "String"] }, Tidemark::Shape.of([1, 2, "three"]))
  end

  def test_a_struct_lists_its_members
    assert_equal({ "ShapeTest::Point" => { "x" => "nil" } }, Tidemark::Shape.of(Point.new(nil)))
  end

  def test_a_name_drops_the_ids_it_carries
    assert_equal "participant_*", Tidemark::Shape.pattern("participant_K7Q2")
    assert_equal "ranking/*/*/mean", Tidemark::Shape.pattern("ranking/12/3/mean")
    assert_equal "_bakery_session", Tidemark::Shape.pattern("_bakery_session")
  end
end
