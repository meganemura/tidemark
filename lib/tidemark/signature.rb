# rbs_inline: enabled

module Tidemark
  # Responsibility: say whether a method could be called with these
  # arguments, the way Active Job calls perform(*arguments), without calling it.
  module Signature
    # @rbs method: UnboundMethod
    # @rbs args: Array[untyped]
    # @rbs return: String?
    def self.refusal(method, args)
      params = method.parameters
      args = args.dup
      takes_keywords = params.any? { |type, _| %i[key keyreq keyrest].include?(type) }
      keywords = args.last.is_a?(Hash) && Hash.ruby2_keywords_hash?(args.last) && takes_keywords ? args.pop : {} #: Hash[untyped, untyped]

      required = params.count { |type, _| type == :req }
      optional = params.count { |type, _| type == :opt }
      rest = params.any? { |type, _| type == :rest }
      return "it needs #{required} positional, got #{args.size}" if args.size < required
      return "it takes at most #{required + optional} positional, got #{args.size}" if !rest && args.size > required + optional

      missing = params.filter_map { |type, name| name if type == :keyreq && !keywords.key?(name) }
      return "keyword #{missing.map { |name| "#{name}:" }.join(", ")} missing" if missing.any?

      known = params.filter_map { |type, name| name if %i[key keyreq].include?(type) }
      unknown = keywords.keys.map(&:to_sym) - known
      return "unknown keyword #{unknown.map { |name| "#{name}:" }.join(", ")}" if unknown.any? && params.none? { |type, _| type == :keyrest }

      nil
    end
  end
end
