# frozen_string_literal: true

# A designer's edits in the library's file, for the tests of the commands that read them (diff, pull, sync): the
# library as the last push left it, and the plugin that answers a review with primary turned orange and the
# default Badge's padding widened, or with nothing edited.
module CliDesignerEdits
  ORANGE = { "r" => 0.761, "g" => 0.255, "b" => 0.047, "a" => 1.0 }.freeze
  MARK = "shop·light"

  def tokens(edited: true)
    variables = [{ "id" => "color/primary", "name" => "primary", "collection" => "poetry/color", "derived" => false,
                   "values" => { "light" => ORANGE }, "aliases" => {},
                   "base" => { "light" => Poetry::Figma::Color.parse("oklch(0.205 0 0)") }, "css" => nil }]
    { "library" => MARK, "strays" => [], "variables" => edited ? variables : [] }
  end

  def tree(padding)
    { "type" => "FRAME", "name" => "badge", "x" => 0, "y" => 0, "w" => 40, "h" => 20,
      "layout" => { "mode" => "HORIZONTAL", "gap" => { "value" => 4 },
                    "padding" => { "t" => 2, "r" => padding, "b" => 2, "l" => padding } },
      "children" => [] }
  end

  # The library as the last push left it, with the sources each badge value came from.
  def pushed(app, sources: true)
    library = { "components" => [{ "id" => "poetry/ui/badge", "name" => "Badge", "variants" => [
      { "id" => "poetry/ui/badge#default", "key" => "default", "hash" => "h", "props" => {}, "tree" => tree(8) }
    ] }], "collections" => [], "textStyles" => [] }
    app.write("tmp/poetry-figma/shop-light.plan.json", JSON.generate(library))
    return unless sources

    padding = { "padding-left" => ".cn-badge", "padding-right" => ".cn-badge" }
    app.write("tmp/poetry-figma/shop-light.sources.json",
              JSON.generate("poetry/ui/badge" => { "default" => { "classes" => ["cn-badge"],
                                                                  "nodes" => { "" => padding } } }))
  end

  def edited_badge
    state = { "name" => "default", "type" => "COMPONENT", "layout" => "HORIZONTAL", "padding" => [2, 12, 2, 12],
              "gap" => 4, "radius" => [0, 0, 0, 0], "fills" => [], "strokes" => [], "opacity" => 1, "effects" => [],
              "children" => [] }
    [{ "id" => "poetry/ui/badge", "name" => "Badge",
       "edited" => [{ "variant" => "poetry/ui/badge#default", "key" => "default", "hash" => "h", "tree" => state }] }]
  end

  def summary(edited: true)
    token = { "name" => "primary", "mode" => "light", "from" => "#171717", "to" => "#c2410c" }
    badge = { "component" => "Badge", "variant" => "default", "changes" => ["padding 8 -> 12"] }
    { "tokens" => edited ? [token] : [], "components" => edited ? [badge] : [],
      "strays" => [], "restored" => 0,
      "contrast" => [{ "label" => "primary-foreground on primary", "ratio" => 3.1, "pass" => false },
                     { "label" => "foreground on background", "ratio" => 17.2, "pass" => true }] }
  end

  # The plugin in the library's file: it answers a review with the designer's edits (or none).
  def plugin(edited: true, tokens_edited: edited)
    review = { "format" => 1, "kind" => "poetry-figma-review", "library" => MARK, "at" => "2026-12-12T10:00:00Z",
               "tokens" => tokens(edited: tokens_edited), "components" => edited ? edited_badge : [] }
    lambda do |command|
      next { "ok" => false, "error" => "not a review" } unless command["op"] == "review"

      { "ok" => true, "summary" => summary(edited: edited), "file" => review }
    end
  end

  def library_open = [open_file(MARK)]

  def review_lines
    ["In shop·light: 1 token edit(s), 1 edited variant(s), 0 new variable(s); 1 text pair(s) fail AA.",
     "  token primary (light): #171717 -> #c2410c", "  Badge · default: padding 8 -> 12",
     "  fails AA: primary-foreground on primary 3.1:1"]
  end
end
