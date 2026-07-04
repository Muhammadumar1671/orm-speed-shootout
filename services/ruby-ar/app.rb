# Ruby + ActiveRecord + Sinatra service. Implements bench/CONTRACT.md.
require "sinatra/base"
require "active_record"
require "bigdecimal"
require "json"

DATABASE_URL = ENV["DATABASE_URL"] || "postgresql://umar@localhost:5432/orm_bench"
POOL_SIZE    = (ENV["POOL_SIZE"] || 20).to_i

# Pool size is passed through the URL query string.
ActiveRecord::Base.establish_connection("#{DATABASE_URL}?pool=#{POOL_SIZE}")

class User < ActiveRecord::Base
  self.table_name = "users"
end

class Product < ActiveRecord::Base
  self.table_name = "products"
end

class Order < ActiveRecord::Base
  self.table_name = "orders"
  belongs_to :user
  has_many :items, class_name: "OrderItem", foreign_key: "order_id"
end

class OrderItem < ActiveRecord::Base
  self.table_name = "order_items"
  belongs_to :order
  belongs_to :product
end

# BigDecimal#to_s defaults to scientific notation; force plain "1234.56".
def money(v)
  v.is_a?(BigDecimal) ? v.to_s("F") : v.to_s
end

class App < Sinatra::Base
  set :default_content_type, "application/json"

  get "/health" do
    { status: "ok" }.to_json
  end

  get "/orders/:id" do
    order = Order.includes(:user, items: :product).find_by(id: params[:id])
    halt 404, { detail: "order not found" }.to_json if order.nil?

    {
      id: order.id,
      status: order.status,
      total_amount: money(order.total_amount),
      created_at: order.created_at.iso8601,
      user: {
        id: order.user.id,
        email: order.user.email,
        full_name: order.user.full_name,
        country: order.user.country,
      },
      items: order.items.map { |it|
        {
          id: it.id,
          product_id: it.product_id,
          product_name: it.product.name,
          quantity: it.quantity,
          unit_price: money(it.unit_price),
        }
      },
    }.to_json
  end

  get "/orders" do
    status = params["status"]
    limit  = [(params["limit"] || 50).to_i, 200].min
    offset = (params["offset"] || 0).to_i

    scope = Order.joins(:user)
                 .select(
                   "orders.id, orders.status, orders.total_amount, orders.created_at, " \
                   "users.email AS user_email, " \
                   "(SELECT count(*) FROM order_items oi WHERE oi.order_id = orders.id) AS item_count"
                 )
                 .order(created_at: :desc)
                 .limit(limit)
                 .offset(offset)
    scope = scope.where(status: status) if status

    orders = scope.map { |o|
      {
        id: o.id,
        status: o.status,
        total_amount: money(o.total_amount),
        created_at: o.created_at.iso8601,
        user_email: o.read_attribute(:user_email),
        item_count: o.read_attribute(:item_count).to_i,
      }
    }
    { limit: limit, offset: offset, count: orders.size, orders: orders }.to_json
  end

  get "/stats/top-products" do
    limit = [(params["limit"] || 10).to_i, 100].min
    # step 1: aggregate by product_id only (fast parallel hash aggregate)
    rows = OrderItem
             .select(
               "product_id, " \
               "sum(quantity) AS total_quantity, " \
               "sum(quantity * unit_price) AS total_revenue, " \
               "count(*) AS line_item_count"
             )
             .group("product_id")
             .order("total_revenue DESC")
             .limit(limit)
             .to_a
    # step 2: look up names for just the top N
    ids = rows.map(&:product_id)
    names = Product.where(id: ids).pluck(:id, :name).to_h

    top = rows.map { |r|
      {
        product_id: r.product_id,
        product_name: names[r.product_id],
        total_quantity: r.read_attribute(:total_quantity).to_i,
        total_revenue: money(r.read_attribute(:total_revenue)),
        line_item_count: r.read_attribute(:line_item_count).to_i,
      }
    }
    { top_products: top }.to_json
  end
end
