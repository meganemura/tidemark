require "test_helper"
require "tidemark/signature"

# Signature.refusal must agree with Ruby itself: a call it refuses raises
# ArgumentError, and a call it allows does not. Each case defines a real
# method and calls it the way Active Job calls perform(*arguments).
class SignatureTest < Minitest::Test
  NAMES = %i[a b c d].freeze

  def test_agrees_with_a_real_call_on_generated_cases
    random = Random.new(Integer(ENV.fetch("SEED", 20261211)))
    500.times do
      params, call = generated(random)
      holder = Class.new { class_eval("def perform(#{params}) = :ran", __FILE__, __LINE__) }
      refusal = Tidemark::Signature.refusal(holder.instance_method(:perform), call)
      raised = begin
        holder.new.perform(*call)
        false
      rescue ArgumentError
        true
      end
      assert_equal raised, !refusal.nil?, "perform(#{params}) with #{call.inspect}: refusal #{refusal.inspect}"
    end
  end

  def test_names_the_missing_keyword
    holder = Class.new { def perform(room, final_only:) = room }
    assert_equal "keyword final_only: missing", Tidemark::Signature.refusal(holder.instance_method(:perform), [1])
  end

  def test_a_string_keyword_does_not_fill_an_optional_symbol_keyword
    holder = Class.new { def perform(gift: false) = gift }
    keywords = Hash.ruby2_keywords_hash({ "gift" => true })
    assert_equal 'unknown keyword "gift"', Tidemark::Signature.refusal(holder.instance_method(:perform), [keywords])
  end

  def test_an_empty_keyword_hash_is_not_a_positional_argument
    holder = Class.new { def perform = nil }
    method = holder.instance_method(:perform)
    assert_nil Tidemark::Signature.refusal(method, [Hash.ruby2_keywords_hash({})])
    assert_equal "it takes at most 0 positional, got 1", Tidemark::Signature.refusal(method, [{}])
  end

  def test_a_rest_parameter_does_not_swallow_keywords_rejected_by_double_splat_nil
    holder = Class.new { def perform(*args, **nil) = args }
    method = holder.instance_method(:perform)
    assert_nil Tidemark::Signature.refusal(method, [{ gift: true }])
    assert_equal "no keywords accepted", Tidemark::Signature.refusal(method, [Hash.ruby2_keywords_hash({ gift: true })])
  end

  def test_counts_positional_arguments
    holder = Class.new { def perform(room) = room }
    keywords = Hash.ruby2_keywords_hash({ final_only: true })
    assert_equal "it takes at most 1 positional, got 2", Tidemark::Signature.refusal(holder.instance_method(:perform), [1, keywords])
  end

  private

  def generated(random)
    required = random.rand(0..2)
    optional = random.rand(0..1)
    keywords = NAMES.sample(random.rand(0..2), random: random)
    required_keywords = keywords.select { random.rand(2).zero? }
    params = []
    params += Array.new(required) { |index| "r#{index}" }
    params += Array.new(optional) { |index| "o#{index} = nil" }
    params << "*rest" if random.rand(4).zero?
    params += keywords.map { |name| required_keywords.include?(name) ? "#{name}:" : "#{name}: nil" }
    if random.rand(4).zero?
      params << (keywords.empty? && random.rand(2).zero? ? "**nil" : "**options")
    end

    call = Array.new(random.rand(0..3)) { |index| index }
    given = NAMES.sample(random.rand(0..2), random: random)
    if given.any? || random.rand(2).zero?
      call << Hash.ruby2_keywords_hash(given.to_h { |name| [random.rand(2).zero? ? name : name.to_s, true] })
    end
    [params.join(", "), call]
  end
end
