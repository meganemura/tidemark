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
      # Ruby drops empty forwarded keywords even for a positional-only
      # method, but an ordinary empty hash is still an argument.
      last = args.last
      forwarded = last.is_a?(Hash) && Hash.ruby2_keywords_hash?(last)
      keywords = forwarded && (takes_keywords || last.empty?) ? args.pop : {} #: Hash[untyped, untyped]

      required = params.count { |type, _| type == :req }
      optional = params.count { |type, _| type == :opt }
      rest = params.any? { |type, _| type == :rest }
      if forwarded && !last.empty? && params.any? { |type, _| type == :nokey }
        # With perform(*arguments), Ruby 3.3 enforces **nil even without
        # a rest parameter. Ruby 3.4 and 4.0 pass a positional hash there.
        return "no keywords accepted" if rest || RUBY_VERSION.start_with?("3.3.")
      end
      return "it needs #{required} positional, got #{args.size}" if args.size < required
      return "it takes at most #{required + optional} positional, got #{args.size}" if !rest && args.size > required + optional

      missing = params.filter_map { |type, name| name if type == :keyreq && !keywords.key?(name) }
      return "keyword #{missing.map { |name| "#{name}:" }.join(", ")} missing" if missing.any?

      known = params.filter_map { |type, name| name if %i[key keyreq].include?(type) }
      # A string key survives Active Job serialization and cannot bind
      # a named keyword, even when it has the same spelling.
      unknown = keywords.keys - known
      if unknown.any? && params.none? { |type, _| type == :keyrest }
        names = unknown.map { |name| name.is_a?(Symbol) ? "#{name}:" : name.inspect }
        return "unknown keyword #{names.join(", ")}"
      end

      nil
    end
  end
end
