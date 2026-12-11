# rbs_inline: enabled

# Responsibility: describe a value by its classes and names, never by its
# content, so two versions of the code can be compared on what they write.
# Boundary: it never loads or calls application code beyond reading ivars.
module Tidemark
  module Shape
    DEPTH = 6 #: Integer

    # @rbs value: untyped
    # @rbs depth: Integer
    # @rbs return: untyped
    def self.of(value, depth = DEPTH)
      return "..." if depth.zero?

      case value
      when nil, true, false then value.inspect
      when Integer, Float, String, Symbol then value.class.name
      when Array
        elements = value.map { |each| of(each, depth - 1) }.uniq
        { "Array" => elements.sort_by(&:to_s) }
      when Hash
        { "Hash" => value.to_h { |key, each| [key_name(key), of(each, depth - 1)] }.sort.to_h }
      when ->(each) { record?(each) } then "#{value.class.name} record"
      when Struct, Data
        { value.class.name.to_s => value.to_h.to_h { |key, each| [key.to_s, of(each, depth - 1)] } }
      else
        ivars = value.instance_variables.sort
        return value.class.name.to_s if ivars.empty?

        { value.class.name.to_s => ivars.to_h { |name| [name.to_s, of(value.instance_variable_get(name), depth - 1)] } }
      end
    end

    # A record carries its own columns through Marshal and GlobalID, and its
    # ivars are Active Record internals, not the app's shape.
    # @rbs value: untyped
    # @rbs return: bool
    def self.record?(value)
      defined?(ActiveRecord::Base) ? value.is_a?(ActiveRecord::Base) : false
    end

    # A key's own class matters to the reader: :name and "name" are two keys.
    # @rbs key: untyped
    # @rbs return: String
    def self.key_name(key)
      key.is_a?(Symbol) ? ":#{key}" : key.to_s
    end

    # Cache keys and cookie names carry ids: "participant_K7Q2" and
    # "participant_ZZ91" are one name for the code that reads them.
    # @rbs name: String
    # @rbs return: String
    def self.pattern(name)
      name.to_s.split(%r{([/:._\-])}).map { |part| part.match?(/\d/) || part.match?(/\A[A-Z0-9]{4,}\z/) ? "*" : part }.join
    end
  end
end
