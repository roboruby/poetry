# frozen_string_literal: true

require "test_helper"

# Counts registry builds and twins written, only while a test switches it
# on (the integration session runs the request on the test's own thread).
module ComponentTwinsCount
  TALLY = Hash.new(0)

  def self.counting
    TALLY.clear
    Thread.current[:component_twins_count] = true
    yield
    TALLY.dup
  ensure
    Thread.current[:component_twins_count] = nil
  end

  module Build
    def initialize(...)
      ComponentTwinsCount::TALLY[self.class.name] += 1 if Thread.current[:component_twins_count]
      super
    end
  end
end
[ Poetry::Core::Registry, Poetry::Core::SkillText ].each do |klass|
  klass.prepend(ComponentTwinsCount::Build) unless klass.ancestors.include?(ComponentTwinsCount::Build)
end

# A component page's markdown twin, written from the committed registry
# (Poetry::Docs::ComponentTwins). Its page asks only whether it has one, so
# no request builds a registry; a twin is written once.
class ComponentTwinsTest < ActionDispatch::IntegrationTest
  setup { Poetry::Docs::ComponentTwins.instance_variable_set(:@current, nil) }

  test "every component's twin is what the live registry writes" do
    live = Poetry::Ui.registry
    writer = Poetry::Core::SkillText.new(registry: live, families: Poetry::Ui::SKILL_FAMILIES)

    live.entries.each_key do |key|
      slug = key.split("/")[2..].join("-").tr("_", "-")

      assert_equal key, Poetry::Docs::ComponentTwins.key(slug), slug
      assert_equal writer.sections([ key ]), Poetry::Docs::ComponentTwins.text(slug), slug
    end
  end

  test "a component page builds no registry and writes no twin to link to its twin" do
    get "/components/badge"

    tally = ComponentTwinsCount.counting { get "/components/command-dialog" }

    assert_response :success
    assert_empty tally, "built or written for an HTML page: #{tally.inspect}"
    assert_includes response.body, '<link rel="alternate" type="text/markdown" href="/components/command-dialog.md">'
    assert_includes response.headers["Link"], '</components/command-dialog.md>; rel="alternate"; type="text/markdown"'
  end

  test "a twin is written once, and never from a registry built for the request" do
    first = ComponentTwinsCount.counting { get "/components/badge.md" }
    body = response.body
    again = ComponentTwinsCount.counting { get "/components/badge.md" }

    assert_equal({ "Poetry::Core::SkillText" => 1 }, first)
    assert_empty again
    assert_equal body, response.body
  end

  test "a changed registry file is read again" do
    before = Poetry::Docs::ComponentTwins.current[:registry]
    Poetry::Docs::ComponentTwins.instance_variable_get(:@current)[:stamp] = Time.at(0)

    refute_same before, Poetry::Docs::ComponentTwins.current[:registry]
  end

  test "a slug no component has has no twin, and its pages stay not found" do
    assert_nil Poetry::Docs::ComponentTwins.key("never-shipped")
    assert_nil Poetry::Docs::ComponentTwins.text("never-shipped")

    get "/components/never-shipped"

    assert_response :not_found
    get "/components/never-shipped.md"

    assert_response :not_found
  end
end
