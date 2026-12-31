# frozen_string_literal: true

# installed by the poetry `screen-workspace-ruby-llm` recipe - this file is
# yours, and the first one to change: a stand-in for a query on your own
# models. A tool answers with a Hash. The model can put any key of it on a
# screen by name, so give it the totals a screen needs beside the rows.
class OrdersTool < RubyLLM::Tool
  ORDERS = [
    ["ORD-1041", "Lumen Labs", "Processing", 482.50, -1], ["ORD-1039", "Gable & Sons", "Processing", 2040.00, 3],
    ["ORD-1036", "Northwind", "Shipped", 918.20, 1], ["ORD-1033", "Lumen Labs", "Delivered", 1260.00, -4],
    ["ORD-1030", "Oak Street Books", "Late", 312.75, -3], ["ORD-1028", "Northwind", "Delivered", 640.00, -9],
    ["ORD-1025", "Gable & Sons", "Late", 1575.40, -2], ["ORD-1021", "Harbor Coffee", "Delivered", 228.90, -12]
  ].freeze

  description "Looks up orders. Returns rows (number, customer, status, total in dollars, due date), count, total, " \
              "and by_status and by_customer, each a list of { name, orders, total }."
  parameter :status, description: "Only this status: Processing, Shipped, Delivered or Late", required: false
  parameter :customer, description: "Only customers whose name contains this", required: false

  def execute(status: nil, customer: nil)
    rows = orders.select do |order|
      (status.blank? || order[:status].casecmp?(status.strip)) &&
        (customer.blank? || order[:customer].downcase.include?(customer.strip.downcase))
    end
    { rows: rows, count: rows.size, total: sum(rows), by_status: grouped(rows, :status),
      by_customer: grouped(rows, :customer) }
  end

  private

  def orders
    ORDERS.map do |number, customer, status, total, days|
      { number: number, customer: customer, status: status, total: total, due: (Date.current + days).iso8601 }
    end
  end

  def grouped(rows, key)
    rows.group_by { |row| row[key] }.map { |name, group| { name: name, orders: group.size, total: sum(group) } }
  end

  def sum(rows)
    rows.sum { |row| row[:total] }.round(2)
  end
end
