require "test_helper"

# will_paginate's links drawn as Poetry's pager (Poetry::Docs::PoetryLinkRenderer).
class PoetryLinkRendererTest < ActiveSupport::TestCase
  # A view that answers the two calls the renderer makes of it.
  class View
    attr_reader :given

    def poetry_pagination(**options)
      @given = options
      "<nav>#{options.fetch(:path).call(2)}</nav>"
    end

    def url_for(params) = "/items?#{params.to_query}"
  end

  test "the pager is Poetry's, on the collection's page, each page linked by the address" do
    html, given = render

    assert_equal "<nav>/items?only_path=true&page=2</nav>", html
    assert_equal [ 3, 5 ], given.values_at(:current, :total)
  end

  test "what the page gives under poetry: is handed to Poetry's pager" do
    _html, given = render(poetry: { size: :sm, label: "Products" })

    assert_equal [ :sm, "Products" ], given.values_at(:size, :label)
  end

  private

  def render(**options)
    view = View.new
    renderer = Poetry::Docs::PoetryLinkRenderer.new
    renderer.prepare(WillPaginate::Collection.create(3, 10, 45) { |pager| pager.replace([]) }, { param_name: :page }.merge(options), view)
    [ renderer.to_html, view.given ]
  end
end
