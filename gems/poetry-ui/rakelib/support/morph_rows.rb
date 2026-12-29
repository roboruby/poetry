# frozen_string_literal: true

require_relative "morph_order_page"

# The morph state gate's rows (rake test:morph_state): fields that post
# under one name in every row, or under one that counts places, on the
# page of fields with no id (/mgate/orders). Every row says the same of
# its fields and has a word of its own, so what a person typed, and a
# tick beside it, is in the row with that word after every render: put
# after others, before them, or gone with its row.
class PoetryMorphRows
  READ = <<~JS
    Object.fromEntries([...document.querySelectorAll("[data-gate-field]")].map((row) => [
      row.dataset.gateField,
      [row.querySelector("[name$='[note]']").value,
       row.querySelector("[data-type=hour]").textContent.replace(/–/g, "-"),
       row.querySelector("[type=checkbox]").checked ? "ticked" : "",
       row.contains(document.activeElement) ? "focus" : ""].join(" ").trim()
    ]))
  JS

  PAGES = [%w[1 2 3], %w[2 1 3], %w[0 1 2 3], %w[3 0 1 2], %w[1 3], %w[2 3]].freeze

  def initialize(session)
    @session = session
    @page = PoetryMorphOrderPage.new(session)
    @failures = []
  end

  # @return [Array<String>] what went wrong, a line for each step
  def failures
    %w[page frame stream].product(%w[note count], PAGES).each { |part, kind, rows| moved(part, kind, rows) }
    @failures
  ensure
    @page.leave
  end

  private

  def moved(part, kind, rows)
    @page.start(%w[1 2 3].map { |number| kind + number }, part)
    %w[1 3].each { |number| fill(kind + number, number) }
    names = rows.map { |number| kind + number }
    told = @page.serve(names)
    wanted = names.to_h { |name| [name, "--"] }
    wanted["#{kind}1"] = "mine1 1 ticked" if rows.include?("1")
    wanted["#{kind}3"] = "mine3 3 ticked focus"
    found = @session.evaluate_script(READ)
    return if found == wanted && told.empty?

    @failures << "rows path: the #{part}, #{kind} 1 2 3 to #{rows.join(" ")}: #{found.inspect}, not " \
                 "#{wanted.inspect}; the render sent #{told.inspect}"
  end

  # A note, an hour and a tick in one row, the focus left in the hour's field.
  def fill(name, number)
    row = %([data-gate-field="#{name}"])
    @session.execute_script(%(document.querySelector('#{row} [type=checkbox]').click()))
    type(%(#{row} [name$="[note]"]), "mine#{number}")
    type("#{row} [data-type=hour]", number)
  end

  def type(selector, text)
    @session.execute_script("document.querySelector(arguments[0]).focus()", selector)
    @session.driver.browser.keyboard.type(text)
  end
end
