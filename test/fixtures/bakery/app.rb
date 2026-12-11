# An invented bakery app, one Rails application with two versions of its code:
# BAKERY_VERSION names the folder (base or head) whose files it loads.
require "rails"
require "active_job/railtie"
require "action_controller/railtie"

class Bakery < Rails::Application
  config.load_defaults 8.1
  config.root = __dir__
  config.eager_load = false
  config.logger = Logger.new(nil)
  config.secret_key_base = "bakery" * 16
  config.active_job.queue_adapter = :test
  config.cache_store = :null_store
  config.hosts.clear
end

Dir[File.join(__dir__, ENV.fetch("BAKERY_VERSION"), "*.rb")].sort.each { |path| require path }
Bakery.initialize!
# Rails draws config/routes.rb at boot and drops routes drawn before it.
Bakery.routes.draw(&BAKERY_ROUTES)
