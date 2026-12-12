# rbs_inline: enabled

require "base64"
require "yaml"
require_relative "shape"
require_relative "archive"

# Responsibility: while the app's own test suite runs, keep each job
# payload, cache entry and cookie the code writes, in the bytes a store would
# hold, and the cache keys and cookie names the code reads.
# Boundary: it changes no return value and raises nothing into the app; a
# failure to record is dropped. It is loaded with `require
# "tidemark/record"` after the app boots, only when TIDEMARK_RECORD names a
# folder.
module Tidemark
  module Record
    # @rbs!
    #   interface _CacheEntry
    #     def value: () -> untyped
    #     def expires_at: () -> Numeric?
    #     def version: () -> untyped
    #   end
    #
    #   interface _CacheCoder
    #     def dump: (_CacheEntry) -> String
    #   end
    # @rbs self.@archive: Archive?
    # @rbs self.@cache_coder: _CacheCoder?

    # @rbs return: Archive
    def self.archive
      @archive ||= Archive.new(ENV.fetch("TIDEMARK_RECORD"))
    end

    # @rbs record: Hash[String, untyped]
    # @rbs return: void
    def self.keep(record)
      archive.add(record)
    rescue StandardError => error
      warn "tidemark: not recorded (#{error.class}: #{error.message})" if ENV["TIDEMARK_DEBUG"]
    end

    # The test store is often :null_store; production's store dumps with the
    # default coder of the app's cache format, so the record does too.
    # @rbs return: _CacheCoder
    def self.cache_coder
      @cache_coder ||= ActiveSupport::Cache::Store.new.instance_variable_get(:@coder)
    end

    # @rbs job: untyped
    # @rbs return: void
    def self.job(job)
      keep({ "kind" => "job", "name" => job.class.name, "queue" => job.queue_name.to_s,
             "shape" => Shape.of(job.arguments), "payload" => job.serialize })
    end

    # @rbs key: String
    # @rbs value: untyped
    # @rbs options: Hash[Symbol, untyped]
    # @rbs return: void
    def self.cache(key, value, options)
      entry = ActiveSupport::Cache::Entry.new(value, expires_in: options[:expires_in], version: options[:version])
      keep({ "kind" => "cache", "name" => Shape.pattern(key), "key" => key, "shape" => Shape.of(value),
             "expires_in" => options[:expires_in]&.to_i, "raw" => Base64.strict_encode64(cache_coder.dump(entry)) })
    end

    # A signed or encrypted cookie is kept as the cookie serializer's output,
    # before signing: the check signs it again with its own app's secret, so a
    # ledger made on one machine reads on another, whose test secret differs.
    # @rbs jar: untyped
    # @rbs name: String
    # @rbs value: untyped
    # @rbs raw: String?
    # @rbs return: void
    def self.cookie(jar, name, value, raw)
      return if raw.nil?

      kind = jar_name(jar)
      record = { "kind" => "cookie", "name" => Shape.pattern(name), "key" => name, "jar" => kind, "shape" => Shape.of(kind == "plain" ? raw : value) }
      if kind == "plain"
        keep(record.merge("raw" => raw))
      else
        keep(record.merge("dumped" => Base64.strict_encode64(jar.send(:serializer).dump(value))))
      end
    end

    # @rbs store: String
    # @rbs name: String
    # @rbs return: void
    def self.read(store, name)
      keep({ "kind" => "read", "store" => store, "name" => Shape.pattern(name) })
    end

    NO_EXCEPTIONS = Hash.new.freeze #: Hash[String, Integer]

    # Solid Queue enqueues recurring tasks from this file, so an old
    # scheduler still running during a deploy enqueues the old class and args.
    # @rbs path: String
    # @rbs return: void
    def self.recurring(path)
      return unless File.exist?(path)

      YAML.safe_load_file(path, aliases: true).to_h.each_value do |tasks|
        tasks.to_h.each do |task, spec|
          next unless spec.is_a?(Hash) && spec["class"]

          args = Array(spec["args"])
          queue = (spec["queue"] || "default").to_s
          payload = { "job_class" => spec["class"], "queue_name" => queue, "arguments" => ActiveJob::Arguments.serialize(args),
                      "executions" => 0, "exception_executions" => NO_EXCEPTIONS }
          keep({ "kind" => "job", "name" => spec["class"], "queue" => queue, "source" => "recurring:#{task}", "shape" => Shape.of(args), "payload" => payload })
        end
      end
    end

    module CacheWrites
      # @rbs name: untyped
      # @rbs value: untyped
      # @rbs options: Hash[Symbol, untyped]?
      def write(name, value, options = nil)
        super.tap { Record.cache(normalize_key(name, merged_options(options)), value, merged_options(options)) }
      end

      # @rbs name: untyped
      # @rbs options: Hash[Symbol, untyped]?
      def read(name, options = nil)
        Record.read("cache", normalize_key(name, merged_options(options)))
        super
      end

      # @rbs name: untyped
      # @rbs options: Hash[Symbol, untyped]?
      def fetch(name, options = nil, &block)
        Record.read("cache", normalize_key(name, merged_options(options)))
        super
      end
    end

    # A signed or encrypted jar hands the cookie to the plain jars under it;
    # only the outermost write is the app's own.
    module JarWrites
      # @rbs name: untyped
      # @rbs options: untyped
      def []=(name, options)
        # Rails replaces the value when it signs or encrypts the cookie.
        # Keep the original even when it is false.
        value = options.is_a?(Hash) ? options.fetch(:value) { options["value"] } : options
        outer = !Thread.current[:tidemark_in_jar]
        begin
          Thread.current[:tidemark_in_jar] = true
          super
        ensure
          if outer
            Thread.current[:tidemark_in_jar] = false
            # The jar still holds the Ruby value. Rack sends plain cookies
            # as text, joining array elements with & between escaped parts.
            raw = Record.root_jar(self)[name.to_s]
            raw = raw.map(&:to_s).join("&") if raw.is_a?(Array)
            Record.cookie(self, name.to_s, value, raw&.to_s)
          end
        end
      end

      # @rbs name: untyped
      def [](name)
        Record.read("cookie", name.to_s) unless Thread.current[:tidemark_in_jar]
        super
      end
    end

    # @rbs jar: untyped
    # @rbs return: String
    def self.jar_name(jar)
      case jar
      when ActionDispatch::Cookies::EncryptedKeyRotatingCookieJar then "encrypted"
      when ActionDispatch::Cookies::SignedKeyRotatingCookieJar then "signed"
      else "plain"
      end
    end

    # @rbs jar: untyped
    # @rbs return: untyped
    def self.root_jar(jar)
      jar = jar.instance_variable_get(:@parent_jar) until jar.is_a?(ActionDispatch::Cookies::CookieJar)
      jar
    end

    # @rbs return: void
    def self.install
      ActiveSupport::Notifications.subscribe(/\Aenqueue(_at|_all)?\.active_job\z/) do |event|
        jobs = event.payload[:jobs] || [event.payload[:job]]
        jobs.compact.each { |job| Record.job(job) }
      end
      ActiveSupport::Cache::Store.prepend(CacheWrites)
      require "action_dispatch/middleware/cookies"
      ActionDispatch::Cookies::AbstractCookieJar.prepend(JarWrites)
      ActionDispatch::Cookies::CookieJar.prepend(JarWrites)
      recurring(Rails.root.join("config/recurring.yml").to_s)
    end
  end
end

Tidemark::Record.install if ENV["TIDEMARK_RECORD"]
