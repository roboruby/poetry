# frozen_string_literal: true

# Where a built variant's geometry leaves Chrome's: walks the Figma node tree
# (read through the bridge) beside the plan's tree (Chrome's boxes) and
# prints the deepest nodes whose height or vertical position differs by more
# than a pixel - the place to look for the cause.
#
#   ruby script/library/geometry.rb tmp/library/plan.json button--size-xs--variant-default bubble ...
#
# A name may be a png name from the parity report or a component's directory name (every variant).

require "json"
require "net/http"
require_relative "../../lib/poetry/figma/bridge"

plan_path, *names = ARGV
abort "geometry.rb <plan.json> <variant or component> ..." if plan_path.nil? || names.empty?
plan = JSON.parse(File.read(plan_path))

def png(dir, key)
  "#{dir}--#{key.gsub(", ", "--").tr("=", "-")}"
end

wanted = plan["components"].flat_map do |component|
  dir = component["id"].split("/").last
  component["variants"].select do |variant|
    names.any? { |name| name.delete_suffix(".png") == png(dir, variant["key"]) || name == dir }
  end.map { |variant| [png(dir, variant["key"]), variant] }
end
abort "nothing matched #{names.join(", ")}" if wanted.empty?

READ = <<~JS
  for (const p of figma.root.children) await p.loadAsync()
  const page = figma.root.children.find((p) => p.getSharedPluginData("poetry", "id") === "page/library")
  await page.loadAsync()
  const ids = IDS
  const box = (node, origin) => {
    const t = node.absoluteTransform
    const out = { name: node.name, type: node.type, x: Math.round((t[0][2] - origin[0]) * 100) / 100,
      y: Math.round((t[1][2] - origin[1]) * 100) / 100, w: Math.round(node.width * 100) / 100,
      h: Math.round(node.height * 100) / 100 }
    // Each child relative to its parent, as the plan's tree is.
    const here = [t[0][2], t[1][2]]
    if ("children" in node && node.type !== "INSTANCE") out.children = node.children.filter((c) => c.visible).map((c) => box(c, here))
    return out
  }
  const found = {}
  for (const node of page.findAll((n) => n.type === "COMPONENT" && ids.includes(n.getSharedPluginData("poetry", "variant")))) {
    const t = node.absoluteTransform
    found[node.getSharedPluginData("poetry", "variant")] = box(node, [t[0][2], t[1][2]])
  }
  return found
JS

http = Net::HTTP.new("127.0.0.1", Poetry::Figma::Bridge::PORT)
http.read_timeout = 120
code = READ.sub("IDS", JSON.generate(wanted.map { |_, variant| variant["id"] }))
reply = JSON.parse(http.post("/command", JSON.generate("op" => "eval", "payload" => { "code" => code }, "wait" => 110),
                             "Content-Type" => "application/json").body)
abort JSON.pretty_generate(reply) unless reply["ok"]
figma = reply["value"]

def compare(chrome, built, path, out)
  return unless chrome && built

  label = "#{path}/#{chrome["name"]}"
  dh = (built["h"] - chrome["h"].to_f).round(2)
  dy = (built["y"] - chrome["y"].to_f).round(2)
  kids = Array(chrome["children"])
  built_kids = Array(built["children"])
  deeper = out.length
  kids.each_with_index { |kid, index| compare(kid, built_kids[index], label, out) }
  # A text run's box in Chrome is its glyphs, in Figma its line: only frames tell layout apart.
  return if chrome["type"] == "TEXT"
  return unless out.length == deeper && (dh.abs > 1 || dy.abs > 1)

  out << format("  %-70s h %7.2f -> %7.2f (%+.2f)  y %7.2f -> %7.2f", label[-70..] || label, chrome["h"].to_f,
                built["h"], dh, chrome["y"].to_f, built["y"])
end

wanted.each do |name, variant|
  built = figma[variant["id"]]
  tree = variant["tree"].merge("x" => 0, "y" => 0)
  lines = []
  compare(tree, built, "", lines)
  puts "#{name}: Chrome #{tree["w"]}x#{tree["h"]}, Figma #{built && built["w"]}x#{built && built["h"]}"
  puts lines.first(8)
end
