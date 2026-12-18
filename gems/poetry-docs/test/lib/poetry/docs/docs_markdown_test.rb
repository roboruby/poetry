require "test_helper"

# The Markdown mirrors (Poetry::Docs::DocsMarkdown), read directly: a
# gallery page with its install note and examples, the guides that read
# the gems (themes, recipes, skills, motion effects, prompts, evals), and a
# community item's page. agent_surface_test.rb fetches every mirror over
# HTTP; this says what each one holds, in a fraction of the time.
class DocsMarkdownTest < ActiveSupport::TestCase
  Markdown = Poetry::Docs::DocsMarkdown
  Catalog = Poetry::Docs::DocsCatalog
  Item = Poetry::Docs::CommunityRegistry::Item

  test "a gallery page is its header, its install note, then each example as fenced ERB, the default first" do
    entry = Catalog.find("components", "radio-group")
    examples = Poetry::Docs.root.join("app/views/examples/components/radio-group")
    page = Markdown.example_page(entry)

    assert page.start_with?("# Radio Group\n\n#{entry.description}\n\nIncluded in poetry-ui as `poetry_radio_group` with no per-component step. " \
                            "To own and edit the source: `bin/rails g poetry:add radio-group`.\n\n## Default\n\n```erb\n" \
                            "#{examples.join("_default.html.erb").read.strip}\n```\n\n## Cards\n\n")
    assert_equal [ "Default", "Cards", "Disabled", "Fieldset", "Horizontal layout", "In a field", "Invalid", "With description" ], page.scan(/^## (.+)$/).flatten
    assert page.end_with?("#{examples.join("_with_description.html.erb").read.strip}\n```\n")
  end

  test "a page with no examples and no install note is its header alone, and a header without a description its title" do
    assert_equal "# Nowhere\n\nNothing here.\n", Markdown.example_page(entry("Nowhere", "Nothing here."))
    assert_equal "# Untold\n", Markdown.example_page(entry("Untold", nil))
  end

  test "a chart's and a motion effect's pages say which optional gem ships them" do
    assert_includes Markdown.example_page(Catalog.find("charts", "line")), "\n\nShips in the separate, optional poetry-charts gem.\n\n## Default\n\n"
    assert_includes Markdown.example_page(Catalog.find("motion", "animated-list")),
                    "\n\nShips in the separate, optional poetry-motion gem: `bundle add poetry-motion` and `bin/rails g poetry:install --motion`."
  end

  test "a block's source is its gem template without the banner the generator reads" do
    meta = Catalog.block_meta("page-header")
    template = Poetry::Ui.root.join(meta.fetch("template")).read

    assert_match(/\A<%#\s*poetry:block/, template)
    assert_equal template.sub(/\A<%#[^%]*%>\n?/, "").strip, Markdown.block_source(meta)
    assert_includes Markdown.block(Catalog.find("blocks", "page-header")), "```erb\n#{Markdown.block_source(meta)}\n```"
  end

  test "a block's page names the recipes built on it, and a block no recipe builds on names none" do
    titled = ->(name) { "`#{name}` (#{Poetry::Ui.recipe_items.summaries.find { |recipe| recipe["name"] == name }.fetch("title")})" }

    assert_includes Markdown.block(Catalog.find("blocks", "chat")),
                    " Recipes built on it, each a working slice with its controller and tests (`bin/rails g poetry:add <name>`, " \
                    "see /recipes): #{titled.call("screen-chat")}, #{titled.call("screen-chat-ruby-llm")}.\n"
    refute_includes Markdown.block(Catalog.find("blocks", "pricing")), "Recipes built on it"
  end

  test "the UI library page names every block by its slug" do
    slugs = Catalog.blocks.map(&:slug)

    assert_includes slugs, "page-header"
    assert_includes Markdown.library_ui(listed("libraries", "ui")), "#{slugs.size} blocks (#{slugs.join(", ")}) and multi-file recipes"
  end

  # The design tier's rules read from a template; the others read the
  # rendered page (contrast-adjacent among them), which bin/poetry check
  # never renders.
  test "the command line page names the design rules a template is read for, and no others" do
    read = Poetry::Core::DesignLint::RULES.filter_map { |rule, (tier, _)| "`#{rule}`" if tier == :ast }
    page = Markdown.cli(listed("docs", "cli"))

    assert_includes page, "each read from a template (#{read.join(", ")})"
    refute_includes page, "`contrast-adjacent`"
  end

  test "the theming guide lists the themes the gem ships, by name" do
    assert_includes Markdown.theming(listed("docs", "theming")),
                    "\n\nAvailable themes: default, luma, lyra, maia, mira, nova, rhea, sera, vega.\n\n"
  end

  test "the installation guide hands each prompt to try in a fenced block under its title" do
    prompt = Poetry::Docs::Prompts::TO_TRY.first

    assert_includes Markdown.installation, "### Prompts to try\n\n"
    assert_includes Markdown.installation, "**#{prompt.title}**\n\n```text\n#{prompt.text}\n```"
  end

  test "the motion library page names every motion effect in lowercase" do
    names = Catalog.motion.map { |effect| effect.title.downcase }

    assert_includes Markdown.library_motion(listed("libraries", "motion")), "on top of Poetry: #{names.join(", ")}. The server renders"
    assert_includes names, "animated list"
  end

  test "the recipes guide gives each recipe its install line, its files and the blocks it pulls" do
    page = Markdown.recipes(listed("docs", "recipes"))
    chat = Poetry::Ui.recipe_items.summaries.find { |recipe| recipe["name"] == "screen-chat" }

    assert page.start_with?("# Recipes\n\n")
    assert_includes page, "## agent-embed\n\n"
    assert_includes page, "Install: `bin/rails g poetry:add screen-chat` (or `npx shadcn@latest add @poetry/screen-chat`). " \
                          "Files: #{chat["files"].map { |file| "`#{file["target"]}`" }.join(", ")}. Pulls blocks: #{chat["registryDependencies"].join(", ")}.\n"
    assert_match(/`npx shadcn@latest add @poetry\/agent-embed`\)\. Files: `[^`]+`\.\n/, page)
  end

  test "the skills guide lists each skill's files by folder, and its install command" do
    page = Markdown.agent_skills(listed("docs", "agent-skills"), base_url: "https://d.test")
    sets = Poetry::Docs::SkillCatalog.sets
    forms = sets.fetch("poetry").keys.count { |file| file.start_with?("references/forms/") }

    assert_includes page, "Files: `SKILL.md`, `references/blocks.md`, `references/blocks/` ("
    assert_includes page, ", `references/forms.md`, `references/forms/` (#{forms} files), "
    assert_includes page, "is the index.\n\nInstall: `npx skills add https://d.test/agent-skills --skill poetry` "
    refute_includes page, "references/forms/button.md"
    assert_includes page, "Files: #{sets.fetch("poetry-design").keys.sort.map { |file| "`#{file}`" }.join(", ")}.\n\nInstall:"
    assert_includes page, "Dependency-free: `mkdir -p ~/.claude/skills/poetry && curl -fsSL https://d.test/agent-skills/poetry.tar.gz"
  end

  test "a skill's files are one sentence, and a folder is explained only where one is listed" do
    cut = { "references/forms/input.md" => "", "SKILL.md" => "", "references/forms.md" => "", "references/forms/button.md" => "",
            "references/blocks.md" => "", "references/blocks/pricing.md" => "" }

    assert_equal "Files: `SKILL.md`, `references/blocks.md`, `references/blocks/` (1 file), `references/forms.md`, " \
                 "`references/forms/` (2 files). A folder holds one file for each component of a family, or for " \
                 "each block; the file of its name beside it is the index.", Markdown.skill_files(cut)
    assert_equal "Files: `SKILL.md`, `references/a.md`.", Markdown.skill_files({ "references/a.md" => "", "SKILL.md" => "" })
  end

  test "a lone SKILL.md installs by curl, and a skill with references by curl into tar" do
    assert_equal "curl -fsSL https://d.test/agent-skills/solo/SKILL.md --create-dirs -o ~/.claude/skills/solo/SKILL.md",
                 Markdown.curl_command("solo", { "SKILL.md" => "x" }, "https://d.test")
    assert_equal "mkdir -p ~/.claude/skills/kit && curl -fsSL https://d.test/agent-skills/kit.tar.gz | tar -xz -C ~/.claude/skills/kit",
                 Markdown.curl_command("kit", { "SKILL.md" => "x", "references/a.md" => "y" }, "https://d.test")
  end

  test "the evals page tells the longer conversation when the ledger holds one" do
    page = Markdown.evals(entry("Evals", nil))
    long = Poetry::Docs::EvalLedger.read.fetch("degradation")

    assert_includes page, "In a longer conversation (`#{long["id"]}`, #{long["briefs"]} briefs, each edited over eight messages)"
    with_stub(Poetry::Docs::EvalLedger, :read, -> { { "runs" => [] } }) do
      refute_includes Markdown.evals(entry("Evals", nil)), "In a longer conversation"
    end
  end

  test "the llms.txt index lists every page under its section, linked, with its one-liner" do
    index = Markdown.site_index
    guides = Catalog.docs.map { |page| "- [#{page.title}](#{page.path}): #{page.description}" }

    assert_includes index, "\n\n## Guides\n\n#{guides.join("\n")}\n\n## Libraries\n\n- [Poetry](/libraries/poetry): "
    assert guides.first.start_with?("- [Installation](/installation): ")
  end

  test "a page without a one-liner is listed in the llms.txt index by its link alone" do
    bare = Catalog::Entry.new(slug: "bare", title: "Bare", section: "docs", description: "")

    with_stub(Catalog, :listing, -> { { "Guides" => [ bare ] } }) do
      assert_includes Markdown.site_index, "\n\n## Guides\n\n- [Bare](/bare)\n\n## Machine-readable resources"
    end
  end

  test "a share reads as a whole percentage, and no share as a dash" do
    assert_equal [ "46%", "0%", "-" ], [ Markdown.percent(0.456), Markdown.percent(0), Markdown.percent(nil) ]
  end

  test "a community item's page holds every fact its entry gives, in its order" do
    expected = [
      "# Pricing card", "A plan's price.", "A community block, version `1.2.0`: reviewed and checked, not audited.",
      "## Install\n\n`bin/rails g poetry:add @poetry/pricing-card`",
      "Writes: `app/components/pricing_card.rb`, `app/views/pricing.html.erb`.\n\nBuilds on: card, badge.\n\n" \
      "Needs gems (reported, never installed for you): money.\n\nRestyles Poetry's card: the app's views keep calling its helper.\n\n" \
      "Brings a Stimulus controller.\n\nLooks: high contrast, rounded.\n\nSet the currency first.",
      "## Example\n\nRender it with `poetry_pricing_card`.\n\n```erb\n<%= poetry_pricing_card %>\n```",
      "The demo runs at https://pilot.test/demos/pricing-card",
      "## Options\n\n| Option | Type | Default | Description |\n| --- | --- | --- | --- |\n| `price:` | any | required | In cents |\n| `label:` | any |  | Shown |\n" \
      "| `note:` | any | `\"a\\|b\"` |  |\n| `plan:` | symbol | `:team` | Which plan |",
      "## Style axes\n\n| Axis | Values | Default |\n| --- | --- | --- |\n| `tone:` | `:quiet`, `:loud` | `:quiet` |\n| `size:` | `:sm` |  |",
      "## Slots\n\n| Writer | Description |\n| --- | --- |\n| `with_footer` | Below the price |",
      "## Usage rules\n\n- One per plan.\n- Never nest.",
      "## Origin and license\n\n- Adapted from @acme/price (https://acme.test/price), acme/ui. License: MIT. Copyright Acme"
    ]

    assert_equal "#{expected.join("\n\n")}\n", Markdown.community_item(full_item, demo_url: "https://pilot.test/demos/pricing-card")
  end

  test "a community item's page says only what its entry gives" do
    bare = Item.new({ "name" => "bare-thing", "description" => "Plain." })
    demo = Item.new({ "name" => "shown", "meta" => { "demo" => "<%= poetry_shown %>" } })
    writer = Item.new({ "name" => "writer", "files" => [ { "target" => "x.rb" } ] })

    assert_equal "# Bare thing\n\nPlain.\n\nA community component: reviewed and checked, not audited.\n\n## Install\n\n" \
                 "`bin/rails g poetry:add @poetry/bare-thing`\n\n## Origin and license\n\n" \
                 "An original community item: nothing in it was adapted from another library.\n", Markdown.community_item(bare)
    assert_includes Markdown.community_item(demo), "\n\n## Example\n\n```erb\n<%= poetry_shown %>\n```\n\n"
    assert_includes Markdown.community_item(writer), "\n\nWrites: `x.rb`.\n\n## Origin and license\n\n"
  end

  private

  # A guide or a library page: DocsCatalog.find reads only the gallery sections.
  def listed(section, slug) = Catalog.all.find { |page| page.section == section && page.slug == slug }

  def entry(title, description)
    Catalog::Entry.new(slug: title.downcase, title: title, section: "docs", description: description)
  end

  def full_item
    component = { "helper" => "poetry_pricing_card",
                  "options" => [ { "name" => "plan", "type" => "symbol", "default" => "team", "description" => "Which plan" },
                                 { "name" => "price", "required" => true, "description" => "In cents" }, { "name" => "note", "default" => "a|b" },
                                 { "name" => "label", "description" => "Shown" } ],
                  "styles" => [ { "name" => "tone", "variants" => %w[quiet loud], "default" => "quiet" }, { "name" => "size", "variants" => %w[sm] } ],
                  "slots" => [ { "name" => "footer", "description" => "Below the price" } ], "agent_rules" => [ "One per plan.", "Never nest." ] }
    source = { "registry" => "@acme", "item" => "price", "url" => "https://acme.test/price", "repository" => "acme/ui",
               "license" => "MIT", "copyright" => "Copyright Acme" }
    Item.new({ "name" => "pricing-card", "title" => "Pricing card", "description" => "A plan's price.", "type" => "registry:block",
               "files" => [ { "target" => "app/components/pricing_card.rb" }, { "path" => "app/views/pricing.html.erb" } ],
               "registryDependencies" => %w[card badge], "dependencies" => %w[money], "docs" => "Set the currency first.",
               "meta" => { "version" => "1.2.0", "demo" => "<%= poetry_pricing_card %>", "restyles" => "card", "javascript" => "stimulus",
                           "traits" => %w[high-contrast rounded], "component" => component, "source" => source } })
  end

  # minitest 6 no longer bundles minitest/mock; swapping the singleton
  # method directly keeps the stub dependency-free.
  def with_stub(mod, name, replacement)
    original = mod.method(name)
    mod.define_singleton_method(name, replacement)
    yield
  ensure
    mod.define_singleton_method(name, original)
  end
end
