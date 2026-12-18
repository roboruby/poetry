# frozen_string_literal: true

require "test_helper"
require "rails/generators"
require "generators/poetry/agents/agents_generator"

module Poetry
  module Ui
    # The skills money tests: the usage skill's family partition
    # covers the roster exactly, every component and block has one file of
    # its own that its family's index names, the generated files carry the
    # load-bearing content, and the curated design skill cannot drift from
    # the surfaces it teaches (theme roster, design-lint rule set).
    class SkillTest < ActiveSupport::TestCase
      DESIGN_DIR = Poetry::Ui.root.join("lib/generators/poetry/skill/templates/poetry-design")
      COMPONENT_DIR = Poetry::Ui.root.join("lib/generators/poetry/skill/templates/poetry-component")

      def skill_files
        @skill_files ||= Poetry::Ui.skill_files
      end

      # The runtime map serves the SAME files the generator installs -
      # boot-free, from the COMMITTED registries.
      test "agent_skills serves every installed skill from committed sources" do
        skills = Poetry::Ui.agent_skills
        usage = skills.fetch("poetry").call
        design = skills.fetch("poetry-design").call
        component = skills.fetch("poetry-component").call

        assert_includes usage.fetch("SKILL.md"), "# poetry - component usage"
        assert usage.key?("references/deciding.md")
        assert usage.key?("references/blocks.md")
        assert usage.key?("references/forms/button.md")
        assert usage.key?("references/blocks/pricing.md")
        assert_equal Poetry::Ui.skill_files.keys.sort, usage.keys.sort,
                     "runtime delivery and the generator must install the same file set"
        assert_includes design.fetch("SKILL.md"), "poetry-design"
        assert_equal Dir.glob(DESIGN_DIR.join("**/*.md").to_s).length, design.length
        assert_includes component.fetch("SKILL.md"), "poetry-component"
        assert_equal Dir.glob(COMPONENT_DIR.join("**/*.md").to_s).length, component.length
        assert component.key?("references/anatomy.md")
        assert component.key?("references/documentation.md")
        assert component.key?("references/checklist.md")
        assert component.key?("references/behaviors.md")
      end

      # The authoring skill's anatomy is the canonical section order -
      # the audit checklist and the skeleton must state the same order.
      test "component skill anatomy and checklist agree on the section order" do
        anatomy = COMPONENT_DIR.join("references/anatomy.md").read
        checklist = COMPONENT_DIR.join("references/checklist.md").read

        %w[Includes Constants Slots Stimulus Styles Validations Parts Lifecycle].each do |section|
          assert_includes anatomy, section
        end
        canonical = "includes & class config → constants → slots → stimulus → " \
                    "styles & options → validations → parts → lifecycle → " \
                    "public methods → private methods → nested classes"

        assert_includes checklist.squish, canonical,
                        "the checklist restates the anatomy's canonical order verbatim"
        assert_includes anatomy, "Never reorder declarations within a section"
        assert_includes checklist, "reordered *within* its section"
      end

      test "every registry component lives in exactly one skill family" do
        mapped = SKILL_FAMILIES.values.flatten
        roster = Poetry::Ui.registry.entries.keys.map { |path| path.split("/").drop(2).join("_") }

        assert_equal roster.sort, mapped.sort,
                     "SKILL_FAMILIES must partition the registry exactly - map new components"
        assert_equal mapped.uniq, mapped, "no component may appear in two families"
      end

      # The file a component's contract is in, by the path rule the menu states.
      def member_path(family, name) = "references/#{family}/#{name}.md"

      test "the usage skill is a menu over an index and a file a member for each family and the blocks" do
        families = SKILL_FAMILIES.flat_map do |family, members|
          builder = family == "forms" ? [member_path(family, "form_builder")] : []
          ["references/#{family}.md"] + members.sort.map { |name| member_path(family, name) } + builder
        end
        blocks = Poetry::Ui.registry.blocks.keys.map { |name| member_path("blocks", name) }
        expected = ["SKILL.md"] + families + ["references/blocks.md"] + blocks + ["references/deciding.md"]

        assert_equal expected, skill_files.keys,
                     "charts joins only in charts-installed hosts; this env has none"
      end

      test "every component and every block has exactly one file" do
        roster = Poetry::Ui.registry.entries.keys.map { |path| path.split("/").drop(2).join("_") }
        owned = SKILL_FAMILIES.flat_map { |family, members| members.map { |name| member_path(family, name) } }
        blocks = Poetry::Ui.registry.blocks.keys.map { |name| member_path("blocks", name) }
        folders = skill_files.keys.grep(%r{\Areferences/[^/]+/})

        assert_equal roster.size, owned.size
        assert_equal (owned + blocks + [member_path("forms", "form_builder")]).sort, folders.sort,
                     "a file a component, a file a block, the form builder's rules, and nothing else"
        refute_includes roster, "form_builder", "a component of that name would take the form builder's file"
        assert_equal roster.size + blocks.size + 1 + SKILL_FAMILIES.size + 3, skill_files.size,
                     "the files, an index a family, the blocks' index, the decision tree and the menu"
      end

      test "every index line names a file that exists and every file has its line" do
        indexes = skill_files.keys.grep(%r{\Areferences/[a-z_]+\.md\z}) - ["references/deciding.md"]

        assert_equal SKILL_FAMILIES.size + 1, indexes.size
        indexes.each do |index|
          folder = index.delete_suffix(".md")
          lines = skill_files.fetch(index).lines.grep(/\A- /)
          named = lines.map { |line| "#{folder}/#{line[/\A- ([a-z0-9_-]+)/, 1]}.md" }

          assert_equal skill_files.keys.select { |path| path.start_with?("#{folder}/") }.sort, named.sort,
                       "#{index} and the folder beside it name the same files"
        end
      end

      # The cut loses nothing and doubles nothing: a component's section, as
      # the registry writes it, stands whole in its own file and in no other.
      test "every component's contract is whole in its own file and in no other" do
        text = Poetry::Core::SkillText.new(registry: Poetry::Ui.registry, families: SKILL_FAMILIES)
        homes = SKILL_FAMILIES.flat_map do |family, members|
          members.map { |name| [name, member_path(family, name)] }
        end.to_h

        Poetry::Ui.registry.entries.each_key do |path|
          section = text.sections([path])
          holders = skill_files.select { |_file, content| content.include?(section) }.keys

          assert_equal [homes.fetch(path.split("/").drop(2).join("_"))], holders, "#{path}'s section"
        end
      end

      test "a file read alone carries the words its family opens with" do
        opening = skill_files.fetch("references/forms.md").split("\n\n")[1]

        assert_equal Poetry::Core::SkillText::OPENING, opening
        SKILL_FAMILIES.each do |family, members|
          members.each do |name|
            assert skill_files.fetch(member_path(family, name))
                              .start_with?("# #{name} - poetry #{family} components\n\n#{opening}\n\n## #{name} (`"),
                   "#{member_path(family, name)} opens with its heading and the family's words"
          end
        end
      end

      # The menu stays a menu (the Agent Skills guidance: SKILL.md under 500
      # lines), and no file an agent can open is a family any more.
      test "the menu is under 500 lines and the largest file is one component" do
        largest = skill_files.max_by { |_path, content| content.size }

        assert_operator skill_files.fetch("SKILL.md").lines.size, :<, 500
        assert_match(%r{\Areferences/[a-z_]+/[a-z0-9_-]+\.md\z}, largest.first)
        assert_operator largest.last.size, :<, 20_000, "#{largest.first} is #{largest.last.size} characters"
      end

      test "the menu carries the census, the family index, the path rule, and the taste pointer" do
        menu = skill_files.fetch("SKILL.md")
        registry = Poetry::Ui.registry

        assert_includes menu, "#{registry.entries.size} components + #{registry.blocks.size} blocks"
        SKILL_FAMILIES.each do |family, members|
          builder = family == "forms" ? ", form_builder (the form builder's rules)" : ""

          assert_includes menu, "- **#{family}** (`references/#{family}.md`): #{members.join(", ")}#{builder}\n"
        end
        assert_includes menu, "`references/<family>/<name>.md` (autocomplete: `references/forms/autocomplete.md`)."
        assert_includes menu, "- **blocks** (`references/blocks.md`): #{registry.blocks.keys.join(", ")}\n"
        assert_includes menu, "`poetry-design` skill"
        assert_includes menu, "kebab-case symbols"
        assert_includes menu, "bin/rails g poetry:block --list"
      end

      test "a component's file carries its full contract including agent rules" do
        button = skill_files.fetch("references/forms/button.md")
        badge = skill_files.fetch("references/data/badge.md")

        assert_includes button, "## button (`poetry_button`)"
        assert_includes badge, "## badge (`poetry_badge`)"
        assert_includes badge, "success|warning|info",
                        "the status vocabulary ships in the badge contract"
        assert_includes badge, "- RULE:", "agent rules ship in the references"
        assert_includes badge, "- PART `badge`", "the styling contract stays in the component's file"
        refute_includes skill_files.fetch("references/data.md"), "- RULE:", "the index is one line a component"
      end

      test "the form builder's rules have a file of their own and a line in the forms index" do
        builder = skill_files.fetch("references/forms/form_builder.md")

        assert_includes builder, "## Form builder (model-bound forms)"
        assert_includes builder, "- RULE: Model-bound forms use form_with(model:, builder: Poetry::Ui::FormBuilder)"
        assert_includes builder, "`f.input` `as:` values: "
        assert_match(/^- form_builder: the form builder's rules/, skill_files.fetch("references/forms.md"))
      end

      test "each block's file holds its source and the index one line a block" do
        index = skill_files.fetch("references/blocks.md")

        Poetry::Ui.registry.blocks.each do |name, entry|
          block = skill_files.fetch("references/blocks/#{name}.md")

          assert block.start_with?("# #{entry["title"]} (`#{name}`)\n#{entry["description"]}\n")
          assert_includes block, "`bin/rails g poetry:block #{name}`"
          refute_includes block, "poetry:block title=", "metadata headers are stripped"
          assert_includes index, "- #{name}: #{entry["title"]} - #{entry["description"]} [composes: "
        end
        assert_includes skill_files.fetch("references/blocks/data-index.md"), "poetry_pagination",
                        "block source is in the block's file, not summarized"
        refute_includes index, "<%", "the index holds no source"
      end

      test "the design skill's theme reference lists exactly the shipped themes" do
        theme_reference = DESIGN_DIR.join("references/theme.md").read
        shipped = Dir.glob(Poetry::Ui.root.join("themes/*.css").to_s)
                     .map { |file| File.basename(file, ".css") }.sort

        shipped.each do |theme|
          assert_includes theme_reference, "| `#{theme}` |",
                          "theme.md must describe every shipped theme"
        end
        listed = theme_reference.scan(/^\| `([a-z]+)` \|/).flatten.sort

        assert_equal shipped, listed, "theme.md must not describe themes that do not ship"
      end

      test "the design skill's audit reference names every design-lint rule" do
        audit_reference = DESIGN_DIR.join("references/audit.md").read

        Poetry::Core::DesignLint::RULES.each_key do |rule|
          assert_includes audit_reference, "`#{rule}`",
                          "audit.md must cover every design-lint rule - update it when rules land"
        end
      end

      test "both skill manifests carry valid names and descriptions" do
        usage = skill_files.fetch("SKILL.md")
        design = DESIGN_DIR.join("SKILL.md").read

        assert_match(/\A---\nname: poetry\n/, usage)
        assert_match(/\A---\nname: poetry-design\n/, design)
        [usage, design].each { |manifest| assert_match(/^description: >-\n/, manifest) }
      end

      # The triggering + finishing doctrine: the
      # design skill's description must relevance-match BUILD tasks (it fired
      # zero times in 31 brief-shaped arms when scoped to "design" asks), the
      # usage skill must hand off to it before page composition, and both
      # finishing surfaces must state check-LAST, not check-sometime.
      test "the design skill triggers on build tasks and the usage skill hands off" do
        usage = skill_files.fetch("SKILL.md")
        design_description = DESIGN_DIR.join("SKILL.md").read[/\A---\n.*?\n---\n/m]

        assert_includes design_description, "WHENEVER building",
                        "the description must match brief-shaped build tasks"
        refute_match(/not which\s+component to call/, design_description,
                     "the self-scoping-out clause must never return")
        assert_includes usage, "## Composing a page? Load poetry-design"
        assert_includes usage, "BEFORE composing"
      end

      test "the finishing doctrine is check-LAST on every surface" do
        usage = skill_files.fetch("SKILL.md")
        audit_reference = DESIGN_DIR.join("references/audit.md").read

        assert_includes usage, "Check comes LAST"
        assert_includes usage, "after\n  your last edit",
                        "the guardrail must order check after the final edit"
        assert_includes audit_reference, "AFTER the final edit"
      end

      # The default-path doctrine: compose is the
      # UNCONDITIONAL first move on every surface - an earlier run measured the
      # conditional form ("starting a new SCREEN?") at 3/31 blocks-surface
      # adoption while the unconditional check-LAST doctrine hit 26/31.
      test "compose is the unconditional first move on every text surface" do
        usage = skill_files.fetch("SKILL.md")
        compose_reference = DESIGN_DIR.join("references/compose.md").read
        agents = Class.new { include Poetry::Generators::AgentsSection }.new.agents_section

        assert_match(/## Guardrails\s+- FIRST MOVE, for every brief/, usage,
                     "the compose first-move rule must LEAD the guardrails")
        refute_includes usage, "Starting a new SCREEN?",
                        "the conditional trigger that never fired is retired"
        assert_includes agents, "FIRST MOVE on any UI brief"
        assert_includes agents, "required slots"
        assert_includes compose_reference, "## Step 1 is a tool call, not a decision"
        assert_includes compose_reference, "START FROM THAT SOURCE"
      end

      test "block headers carry the compose routing keywords" do
        Poetry::Ui.registry.blocks.each do |name, entry|
          assert_kind_of Array, entry["keywords"],
                         "#{name} needs keywords= in its poetry:block header - compose routes by them"
          assert_operator entry["keywords"].size, :>=, 2,
                          "#{name} keywords are the routing surface, not decoration"
        end
      end
    end
  end
end
