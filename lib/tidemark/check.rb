# rbs_inline: enabled

require "base64"
require "yaml"
require_relative "shape"
require_relative "archive"
require_relative "signature"
require_relative "stand_ins"

# Responsibility: read what another version of the app wrote, with the code
# that runs now, the way the stores and Rails read it, and say what happens
# to each record: it runs, it is dropped, its shape changed, or it fails.
# Boundary: it never runs a job's perform and never writes to a store. It
# runs inside the booted app (`bin/rails runner`).
module Tidemark
  class Check
    # @rbs @written: Array[Hash[String, untyped]]
    # @rbs @current: Array[Hash[String, untyped]]

    Finding = Data.define(
      :verdict, #: String
      :kind, #: String
      :name, #: String
      :detail #: String
    )

    # Ordered from what hurts a person most.
    VERDICTS = %w[broken changed miss unread ok].freeze #: Array[String]

    # A miss is a slower page for a cache and a forgotten person for a cookie;
    # neither is a choice to make silently.
    FAILING = %w[broken changed miss].freeze #: Array[String]

    # @rbs written: Archive -- what the other version wrote
    # @rbs current: Archive? -- what the running version writes, from its own suite
    def initialize(written, current = nil)
      @written = written.records
      @current = current&.records || []
    end

    # @rbs return: Array[Finding]
    def findings
      @written.filter_map do |record|
        finding = case record["kind"]
                  when "job" then job(record)
                  when "cache" then cache(record)
                  when "cookie" then cookie(record)
                  end
        finding && retired(record, finding)
      end.sort_by { |finding| [VERDICTS.index(finding.verdict), finding.kind, finding.name] }
    end

    private

    # A retired shape is one the code stopped writing; the date tells the
    # reader whether the deploy that stopped it is long past.
    # @rbs record: Hash[String, untyped]
    # @rbs finding: Finding
    # @rbs return: Finding
    def retired(record, finding)
      return finding unless record["retired"] && finding.verdict != "ok"

      finding.with(detail: "#{finding.detail} (no longer written since #{record["retired"]})")
    end

    # @rbs record: Hash[String, untyped]
    # @rbs return: Finding
    def job(record)
      payload = record.fetch("payload")
      name = record["source"] ? "#{record["name"]} (#{record["source"]})" : record["name"]
      found = ->(verdict, detail) { Finding.new(verdict, "job", name, detail) }
      klass = payload["job_class"].safe_constantize
      return found.("broken", "no job class #{payload["job_class"]}: the job fails on every attempt") unless klass.is_a?(Class) && klass <= ActiveJob::Base

      begin
        ActiveJob::Base.deserialize(payload)
        args = StandIns.around { ActiveJob::Arguments.deserialize(payload["arguments"]) }
      rescue ActiveJob::DeserializationError => error
        cause = error.cause || error
        return found.("broken", "its arguments do not load: #{cause.class}: #{cause.message}")
      end

      problem = Signature.refusal(klass.instance_method(:perform), args)
      return found.("broken", "perform does not take these arguments: #{problem}") if problem

      queue = record["queue"]
      return found.("broken", "no worker takes queue #{queue.inspect} in config/queue.yml") unless queue_served?(queue)

      # An old shape cannot tell :name from ":name". The job payload
      # still carries the key types, even for nested arguments.
      loaded = Shape.legacy_keys?(record["shape"]) ? Shape.of(args) : record["shape"]
      changed = shape_change(record, loaded)
      return found.("changed", "perform takes them, but this version enqueues #{changed}") if changed

      found.("ok", "perform takes the arguments")
    end

    # Rails reads a cache entry it cannot load as a miss only when Marshal
    # raises ArgumentError; any other error reaches the caller.
    # @rbs record: Hash[String, untyped]
    # @rbs return: Finding
    def cache(record)
      found = ->(verdict, detail) { Finding.new(verdict, "cache", record["name"], detail) }
      store = ActiveSupport::Cache::Store.new
      begin
        entry = store.send(:deserialize_entry, Base64.strict_decode64(record.fetch("raw")))
        return found.("miss", "the entry does not load, so every old entry is computed again after the deploy") if entry.nil?

        value = entry.value
      rescue ActiveSupport::Cache::DeserializationError => error
        return found.("miss", "the entry does not load (#{error.message}), so every old entry is computed again after the deploy")
      rescue StandardError => error
        return found.("broken", "reading the entry raises #{error.class}: #{error.message}")
      end

      return found.("unread", "this version never reads this key") if read_known? && !reads?("cache", record["name"])

      changed = shape_change(record, Shape.of(value))
      return found.("changed", "the entry loads, but this version writes #{changed}; old values reach code that expects the new shape") if changed

      found.("ok", "the entry loads with the shape this version writes")
    end

    # @rbs record: Hash[String, untyped]
    # @rbs return: Finding
    def cookie(record)
      found = ->(verdict, detail) { Finding.new(verdict, "cookie", record["name"], detail) }
      read_cookie(record, found)
    end

    # @rbs record: Hash[String, untyped]
    # @rbs found: ^(String, String) -> Finding
    # @rbs return: Finding
    def read_cookie(record, found)
      key = record.fetch("key")
      # Older recordings can hold a plain false rather than its text.
      raw = record.fetch("raw") { signed_again(record) }.to_s
      env = Rails.application.env_config.merge(Rack::MockRequest.env_for("/", "HTTP_COOKIE" => "#{key}=#{Rack::Utils.escape(raw)}"))
      jar = ActionDispatch::Request.new(env).cookie_jar
      value = case record["jar"]
              when "signed" then jar.signed[key]
              when "encrypted" then jar.encrypted[key]
              else jar[key]
              end
      return found.("miss", "this version cannot read the #{record["jar"]} cookie, so a person who has it is forgotten") if value.nil?
      return found.("unread", "this version never reads this cookie") if read_known? && !reads?("cookie", record["name"])

      changed = shape_change(record, Shape.of(value))
      return found.("changed", "the cookie reads, but this version writes #{changed}") if changed

      found.("ok", "the cookie reads with the shape this version writes")
    rescue StandardError => error
      found.("broken", "reading the cookie raises #{error.class}: #{error.message}")
    end

    # Signs or encrypts the kept serializer output the way this app's jar
    # would, with this app's secret and the cookie's purpose.
    # @rbs record: Hash[String, untyped]
    # @rbs return: String
    def signed_again(record)
      key = record.fetch("key")
      request = ActionDispatch::Request.new(Rails.application.env_config.merge(Rack::MockRequest.env_for("/")))
      dumped = Base64.strict_decode64(record.fetch("dumped"))
      metadata = request.use_cookies_with_metadata ? { purpose: "cookie.#{key}" } : {} #: Hash[Symbol, String]
      if record["jar"] == "encrypted"
        request.cookie_jar.encrypted.instance_variable_get(:@encryptor).encrypt_and_sign(dumped, **metadata)
      else
        request.cookie_jar.signed.instance_variable_get(:@verifier).generate(dumped, **metadata)
      end
    end

    # @rbs record: Hash[String, untyped]
    # @rbs loaded: untyped
    # @rbs return: String?
    def shape_change(record, loaded)
      now = @current.select { |each| each["kind"] == record["kind"] && each["name"] == record["name"] && each["source"] == record["source"] }.map { |each| each["shape"] }
      return if now.empty? || now.include?(loaded)
      # Two old recordings have only their original level of detail.
      return if now.include?(record["shape"]) && Shape.legacy_keys?(record["shape"])

      "#{JSON.generate(now.first)}, not #{JSON.generate(loaded)}"
    end

    # @rbs return: bool
    def read_known?
      @current.any? { |each| each["kind"] == "read" }
    end

    # @rbs store: String
    # @rbs name: String
    # @rbs return: bool
    def reads?(store, name)
      @current.any? { |each| each["kind"] == "read" && each["store"] == store && each["name"] == name }
    end

    # @rbs queue: String?
    # @rbs return: bool
    def queue_served?(queue)
      path = Rails.root.join("config/queue.yml")
      return true unless File.exist?(path)

      config = YAML.safe_load(ERB.new(File.read(path)).result, aliases: true).to_h #: Hash[String, untyped]
      section = (config["production"] || config["default"] || config) #: Hash[String, untyped]
      workers = Array(section["workers"]) #: Array[Hash[String, untyped]]
      queues = workers.flat_map { |worker| Array(worker["queues"]) } #: Array[String]
      queues.empty? || queues.any? { |each| each == "*" || each == queue || (each.end_with?("*") && queue.to_s.start_with?(each.delete_suffix("*"))) }
    end
  end
end
