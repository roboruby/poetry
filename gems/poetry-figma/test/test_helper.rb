# frozen_string_literal: true

$LOAD_PATH.unshift File.expand_path("../lib", __dir__)
require "poetry/figma"
require "minitest/autorun"
require "json"

# The bridge's callers reach it on Poetry::Figma::Bridge.port, which only the gem's tests move: no test reaches a
# bridge on 4141, where a real one may run. Port 1 answers nothing; a test's own bridge listens on a free port
# (CliFakeFigma#on_port), and every command line a test starts inherits it.
ENV[Poetry::Figma::Bridge::TEST_PORT] = "1"

module FigmaFixtures
  FIXTURES = File.expand_path("fixtures", __dir__)

  def facts
    @facts ||= JSON.parse(File.read(File.join(FIXTURES, "facts.json")))
  end

  def color_names
    Poetry::Figma::Tokens.color_names(File.read(File.join(FIXTURES, "tokens.css")))
  end

  def compiler(codes: {})
    collection = Poetry::Figma::Tokens.color_collection(color_names, facts.dig("tokens", "colors"))
    colors = collection["variables"].to_h { |variable| [variable["name"], variable["values"]] }
    icons = %w[plus circle-alert].to_h do |name|
      [Poetry::Figma::Compiler.shape(facts.dig("cells", "icons|icon=#{name}", "svg")), name]
    end
    Poetry::Figma::Compiler.new(
      colors: colors, spacing: 4.0, radius: 10.0,
      radius_names: Poetry::Figma::Tokens.radius_names(File.read(File.join(FIXTURES, "tailwind-theme.css"))),
      components: %w[poetry/ui/button poetry/ui/badge poetry/ui/input poetry/ui/alert poetry/ui/card],
      icon_shapes: icons, codes: codes
    )
  end

  # The one element of a list that must have exactly one.
  def sole(list)
    assert_equal 1, list.length, list.inspect[0, 300]
    list.first
  end

  # Every node in a tree, depth first.
  def nodes(tree)
    [tree] + Array(tree["children"]).flat_map { |child| nodes(child) }
  end
end
