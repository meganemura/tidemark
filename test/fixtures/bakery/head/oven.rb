# The next version: a loaf learns its salt, the bake job takes an oven, the
# clean job is renamed, the customer cookie holds a hash, Crumb is gone though
# its key is still read, and the theme cookie is no longer read.
Loaf = Data.define(:flour, :grams, :salt)

class BakeJob < ActiveJob::Base
  def perform(loaf_id, oven:) = [loaf_id, oven]
end

class SweepJob < ActiveJob::Base
  def perform = nil
end

# Only the symbol keyword is accepted now.
class WrapJob < ActiveJob::Base
  def perform(gift: false) = gift
end

class PackJob < ActiveJob::Base
  def perform(options) = options
end

class OrdersController < ActionController::Base
  def remember
    cookies.signed["customer_7Q2K"] = { value: { "token" => "token", "since" => 1 } }
    cookies[:pickup] = 1
    head :ok
  end

  def greet
    cookies[:pickup]
    cookies.signed[:newsletter]
    cookies.encrypted[:wholesale]
    render plain: cookies.signed["customer_7Q2K"]&.fetch("token").to_s
  end
end

BAKERY_ROUTES = proc do
  get "remember" => "orders#remember"
  get "greet" => "orders#greet"
end

module Visit
  def self.run
    BakeJob.perform_later(12, oven: "stone")
    SweepJob.perform_later
    options = { ":gift" => false }
    PackJob.perform_later(options)
    Rails.cache.write("order/12", options)
    Rails.cache.read("order/12")
    Rails.cache.write("stock/12", { "1" => false })
    Rails.cache.read("stock/12")
    Rails.cache.write("loaf/12", Loaf.new(flour: "rye", grams: 500, salt: 9))
    Rails.cache.read("loaf/12")
    Rails.cache.read("crumb/3")
    cookie = Rack::MockRequest.new(Bakery).get("/remember")["set-cookie"]
    Rack::MockRequest.new(Bakery).get("/greet", "HTTP_COOKIE" => cookie.to_s.split(";").first)
  end
end
