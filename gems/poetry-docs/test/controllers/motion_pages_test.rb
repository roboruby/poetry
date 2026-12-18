# frozen_string_literal: true

require "test_helper"

# The Motion section: one page per poetry-motion effect, the library guide,
# and the two API pages.
class MotionPagesTest < ActionDispatch::IntegrationTest
  test "every effect page renders its install step, examples and behaviors" do
    Poetry::Docs::DocsCatalog.motion.each do |entry|
      get entry.path

      assert_response :success, entry.path
      assert_select "h1", entry.title
      assert_select "#installation", 1
      assert_includes response.body, "poetry-motion", entry.path
      assert_select "[data-slot=#{entry.slug}]", minimum: 1
    end

    get "/motion/tilt-card"

    assert_select "#behaviors"
  end

  test "the effects are in the sidebar and the library guide lists the ten behaviors" do
    get "/libraries/motion"

    assert_response :success
    assert_select "a[href='/motion/marquee']"
    %w[useAnimate useSpring useStagger useScrollValue usePointer useFrame useLayout useDrag useGesture
       useCanvas].each { |name| assert_includes response.body, name }
    assert_select "#this-is-css"
  end

  test "the API reference documents the motion gem's Ruby and JavaScript" do
    get "/api/poetry-motion"

    assert_response :success
    assert_includes response.body, "Poetry::Motion::Options"

    get "/api/poetry-motion-controllers"

    assert_response :success
    assert_includes response.body, "poetry--motion--number-ticker"
  end

  # The Animated List page's live example: the list changes by Turbo
  # Stream, which is the only thing that animates it.
  test "the animated list's example has a form that adds an event, and one in each event that removes it" do
    get "/motion/animated-list"

    page = Nokogiri::HTML5(response.body)
    list = page.at_css("ul#activity")

    assert_equal "poetry--motion--animated-list", list["data-controller"]
    assert_equal %w[event-1 event-2 event-3], list.element_children.pluck("id")
    assert_equal [ "Deployed to production", "Reviewed by Ada", "Merged into main" ], list.css("> li > span").map(&:text)
    assert_equal "post", page.at_css("form[action='/motion/animated-list/events']")["method"]
    assert_equal "Add event", page.at_css("form[action='/motion/animated-list/events'] button[type=submit]").text.strip
    list.element_children.each do |item|
      form = item.at_css("form")

      assert_equal "/motion/animated-list/events/#{item["id"]}", form["action"]
      assert_equal "delete", form.at_css("input[name=_method]")["value"]
      assert_equal "Remove #{item.at_css("span").text}", form.at_css("button[type=submit]")["aria-label"]
    end
  end

  test "Add event is answered with one Turbo Stream that prepends an event of its own id to the list" do
    { "0000000a" => "Rolled back by Margaret", "00000007" => "Opened by Grace", "ffffffff" => "Released to staging" }.each do |token, text|
      with_token(token) { post "/motion/animated-list/events" }

      assert_response :success
      assert_equal "text/vnd.turbo-stream.html", response.media_type
      assert_equal 1, response.body.scan("<turbo-stream").size
      assert response.body.start_with?(%(<turbo-stream action="prepend" target="activity"><template>))

      item = Nokogiri::HTML5.fragment(response.body[%r{<template>(.*)</template>}m, 1]).element_children.sole

      assert_equal [ "li", "event-#{token}", text ], [ item.name, item["id"], item.at_css("span").text ]
      assert_equal "/motion/animated-list/events/event-#{token}", item.at_css("form")["action"]
      assert_equal "delete", item.at_css("form input[name=_method]")["value"]
      assert_equal "Remove #{text}", item.at_css("button[type=submit]")["aria-label"]
    end
  end

  test "an event's button is answered with a Turbo Stream that removes that event, and no other id is an address" do
    delete "/motion/animated-list/events/event-0000000a"

    assert_response :success
    assert_equal "text/vnd.turbo-stream.html", response.media_type
    assert_equal %(<turbo-stream action="remove" target="event-0000000a"></turbo-stream>), response.body

    delete "/motion/animated-list/events/activity"

    assert_response :not_found

    delete "/motion/animated-list/events/event-1.json"

    assert_response :not_found
  end

  # The Shared Element page's live example: the card and the detail page
  # it opens, a Turbo visit apart.
  test "the shared element's card opens a detail page with the same name, and both pages ask for view transitions" do
    get "/motion/shared-element"

    page = Nokogiri::HTML5(response.body)
    card = page.css("[data-slot=shared-element]").sole

    assert_equal "same-origin", page.at_css("head meta[name=view-transition]")["content"]
    assert_equal "view-transition-name: product-42", card["style"]
    assert_equal "/motion/shared-element/detail?page=%2Fmotion%2Fshared-element", card.css("a").sole["href"]

    get "/motion/shared-element/detail", params: { page: "/motion/shared-element" }

    assert_response :success
    detail = Nokogiri::HTML5(response.body)

    assert_equal "same-origin", detail.at_css("head meta[name=view-transition]")["content"]
    assert_equal "view-transition-name: product-42", detail.css("[data-slot=shared-element]").sole["style"]
    assert_equal "Field notebook", detail.at_css("[data-slot=shared-element] [data-slot=card-title]").text.strip
    assert_equal "/motion/shared-element#default", detail.css("article a").sole["href"]
    assert_equal "noindex", detail.at_css("head meta[name=robots]")["content"]
    assert_nil detail.at_css("[data-slot=sidebar-container]"), "the detail page is bare, like a standalone example"
  end

  test "the standalone card opens the same detail page, which leads back to it" do
    get "/examples/motion/shared-element/default"

    page = Nokogiri::HTML5(response.body)

    assert_equal "same-origin", page.at_css("head meta[name=view-transition]")["content"]
    assert_equal "/motion/shared-element/detail?page=%2Fexamples%2Fmotion%2Fshared-element%2Fdefault",
                 page.css("[data-slot=shared-element] a").sole["href"]

    { "/examples/motion/shared-element/default" => "/examples/motion/shared-element/default",
      "/motion/shared-element" => "/motion/shared-element#default",
      "https://elsewhere.example/" => "/motion/shared-element#default",
      "/motion/marquee" => "/motion/shared-element#default" }.each do |opened_on, back|
      get "/motion/shared-element/detail", params: { page: opened_on }

      assert_equal back, Nokogiri::HTML5(response.body).css("article a").sole["href"], opened_on
    end

    get "/motion/shared-element/detail"

    assert_equal "/motion/shared-element#default", Nokogiri::HTML5(response.body).css("article a").sole["href"]
  end

  # Turbo loads a page afresh when its tracked assets differ from the
  # current page's, and a fresh load runs no view transition.
  test "a docs page and a bare page track the same assets, so the visit between them stays a Turbo visit" do
    tracked = lambda do |path|
      get path
      Nokogiri::HTML5(response.body).css("head [data-turbo-track]").map(&:to_html)
    end
    docs = tracked.call("/motion/shared-element")

    assert_equal 2, docs.size
    assert_includes docs.first, 'rel="stylesheet"'
    assert_equal docs, tracked.call("/motion/shared-element/detail")
    assert_equal docs, tracked.call("/examples/motion/shared-element/default")
  end

  test "only the shared element's pages ask for view transitions" do
    [ "/motion/animated-list", "/examples/motion/animated-list/default", "/docs" ].each do |path|
      get path

      assert_response :success, path
      assert_nil Nokogiri::HTML5(response.body).at_css("meta[name=view-transition]"), path
    end
  end

  private

  # SecureRandom.hex(4), which mints a new event's id, answers with the
  # token inside the block; every other length is left alone. minitest 6
  # no longer bundles minitest/mock, so the singleton method is swapped.
  def with_token(token)
    original = SecureRandom.method(:hex)
    SecureRandom.define_singleton_method(:hex) { |bytes = nil| bytes == 4 ? token : original.call(bytes) }
    yield
  ensure
    SecureRandom.define_singleton_method(:hex, original)
  end
end
