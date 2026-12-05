# frozen_string_literal: true

# Compiles a captured page again from its facts.json (written by
# script/screens/capture_page.rb), without the host app: for iterating on the
# compiler against a real page.
#
#   ruby script/screens/recompile.rb tmp/screens/<name>-1440 tmp/library/plan.json [--debug <layer name>]
#
# Rewrites <screen dir>/plan.json and report.json the way the capture does.
require "json"
GEMS = File.expand_path("../../..", __dir__)
$LOAD_PATH.unshift(File.join(GEMS, "poetry-core/lib"))
require File.join(GEMS, "poetry-figma/lib/poetry/figma")

dir = File.expand_path(ARGV.fetch(0))
library = JSON.parse(File.read(File.expand_path(ARGV.fetch(1))))
name = File.basename(dir).sub(/-\d+\z/, "")
width = File.basename(dir)[/\d+\z/].to_i
facts = JSON.parse(File.read(File.join(dir, "facts.json")))
core = File.join(GEMS, "poetry-core")
token_names = Poetry::Figma::Tokens.color_names(File.read(File.join(core, "tokens/tokens.css")))
mode = library.fetch("mode", "light")
probe = facts.fetch("tokens")
colors = Poetry::Figma::Tokens.color_collection(token_names, probe.fetch("colors"), first: mode)
compiler = Poetry::Figma::ScreenCompiler.new(
  library: library.fetch("components"), mode: mode,
  colors: colors["variables"].to_h { |variable| [variable["name"], variable["values"]] },
  spacing: Poetry::Figma::Tokens.pixels(probe["spacing"]), radius: Poetry::Figma::Tokens.pixels(probe["radius"]),
  radius_names: Poetry::Figma::Tokens.radius_names(File.read(File.join(core, "tokens/tailwind-theme.css")))
)
tree = compiler.screen(facts.fetch("cells").first.fetch("root"))
tree["name"] = name.tr("_", " ").capitalize
plan = Poetry::Figma::Plan.new(theme: library.fetch("theme"), poetry: Poetry::Figma::VERSION, mode: mode)
plan.collection(colors)
plan.collection(Poetry::Figma::Tokens.size_collection(compiler.sizes))
plan.text_styles(compiler.text_styles)
plan.icons(compiler.icons)
plan.warnings(compiler.warnings.uniq)
plan.screen(id: "screen/#{name}@#{width}", name: "#{tree["name"]} · #{width}", width: width, tree: tree)
File.write(File.join(dir, "plan.json"), plan.to_json)
old = File.exist?(File.join(dir, "report.json")) ? JSON.parse(File.read(File.join(dir, "report.json"))) : {}
report = { "path" => old["path"], "placed" => compiler.placed.tally, "layers" => compiler.misses.tally,
           "warnings" => compiler.warnings.uniq }
File.write(File.join(dir, "report.json"), JSON.pretty_generate(report))
puts "#{name}: #{compiler.placed.length} instances, #{compiler.misses.length} kept as layers"

if (index = ARGV.index("--debug"))
  wanted = ARGV[index + 1]
  show = lambda do |node, depth|
    return if depth > 7

    puts "#{"  " * depth}#{node["type"]} #{node["name"]} #{node["component"]} #{node["sizing"].to_json} " \
         "w=#{node["w"]&.round} h=#{node["h"]&.round} abs=#{node["absolute"]} " \
         "#{node.dig("layout", "mode")} gap=#{node.dig("layout", "gap", "value")} #{node.dig("layout", "primary")}"
    Array(node["children"]).each { |child| show.call(child, depth + 1) }
  end
  find = ->(node) { node["name"] == wanted ? node : Array(node["children"]).lazy.map(&find).find(&:itself) }
  show.call(find.call(tree) || tree, 0)
  puts compiler.warnings.uniq.first(12)
end
