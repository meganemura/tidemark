Loaf = Data.define(:flour, :grams)

class Crumb
  def initialize = @size = 1
end

class BakeJob < ActiveJob::Base
  def perform(loaf_id) = loaf_id
end

class CleanJob < ActiveJob::Base
  def perform = nil
end

class WrapJob < ActiveJob::Base
  def perform(**options) = options["gift"]
end

class PackJob < ActiveJob::Base
  def perform(options) = options
end

class OrdersController < ActionController::Base
  def remember
    cookies.signed["customer_7Q2K"] = "token"
    cookies.signed[:newsletter] = { value: false }
    cookies.encrypted[:wholesale] = { value: false }
    cookies["theme"] = "dark"
    cookies[:pickup] = false
    head :ok
  end

  def greet
    cookies[:pickup]
    cookies.signed[:newsletter]
    cookies.encrypted[:wholesale]
    render plain: cookies.signed["customer_7Q2K"].to_s
  end
end

BAKERY_ROUTES = proc do
  get "remember" => "orders#remember"
  get "greet" => "orders#greet"
end

# What the bakery's suite does, in one place: each write a store keeps.
module Visit
  def self.run
    BakeJob.perform_later(12)
    CleanJob.perform_later
    WrapJob.perform_later(**{ "gift" => true })
    options = { gift: false }
    PackJob.perform_later(options)
    Rails.cache.write("order/12", options)
    Rails.cache.read("order/12")
    Rails.cache.write("stock/12", { 1 => false })
    Rails.cache.read("stock/12")
    Rails.cache.write("loaf/12", Loaf.new(flour: "rye", grams: 500))
    Rails.cache.read("loaf/12")
    Rails.cache.write("crumb/3", Crumb.new)
    Rails.cache.read("crumb/3")
    cookie = Rack::MockRequest.new(Bakery).get("/remember")["set-cookie"]
    Rack::MockRequest.new(Bakery).get("/greet", "HTTP_COOKIE" => cookie.to_s.split(";").first)
  end
end
