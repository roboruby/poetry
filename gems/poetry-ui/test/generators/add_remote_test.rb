# frozen_string_literal: true

require "test_helper"
require "rails/generators/test_case"
require "generators/poetry/add/add_generator"

module Poetry
  # The ecosystem address path of poetry:add, end-to-end over FILE
  # addresses - the same resolve/validate/write
  # pipeline url and @namespace addresses ride, with no network in the
  # suite (the client's remote conduct is covered in poetry-core).
  class AddRemoteGeneratorTest < Rails::Generators::TestCase
    tests Poetry::AddGenerator
    destination File.expand_path("../tmp/add-remote-dest", __dir__)
    setup :prepare_destination

    WIDGET = {
      "name" => "fancy-widget",
      "type" => "registry:component",
      "registryDependencies" => ["button", "@poetry/app-shell", "widget-helper"],
      "dependencies" => %w[rails acme_sdk],
      "files" => [
        { "path" => "app/components/acme/fancy_widget/component.rb",
          "content" => "class Acme::FancyWidget::Component < Poetry::Core::Component\nend\n" }
      ],
      "cssVars" => { "light" => { "widget-accent" => "oklch(0.6 0.1 250)" } },
      "css" => ".acme-widget { color: var(--widget-accent); }",
      "docs" => "Set config.acme_sdk_key before first render."
    }.freeze

    HELPER = {
      "name" => "widget-helper",
      "type" => "registry:lib",
      "files" => [
        { "path" => "app/helpers/acme/widget_helper.rb",
          "content" => "module Acme::WidgetHelper\nend\n" }
      ]
    }.freeze

    def write_fixture(name, payload)
      dir = File.join(destination_root, "items")
      FileUtils.mkdir_p(dir)
      File.write(File.join(dir, "#{name}.json"), JSON.generate(payload))
    end

    def prepare_remote_fixtures
      write_fixture("fancy-widget", WIDGET)
      write_fixture("widget-helper", HELPER)
      FileUtils.mkdir_p(File.join(destination_root, "app/assets/tailwind"))
      File.write(File.join(destination_root, "app/assets/tailwind/application.css"),
                 %(@import "tailwindcss";\n))
    end

    def test_a_file_address_installs_the_item_its_remote_deps_and_nothing_the_gems_provide
      prepare_remote_fixtures
      run_generator %w[./items/fancy-widget.json]

      # The item + its sibling-resolved remote dep land; the write set is
      # topo-ordered so the helper exists before the widget that needs it.
      assert_file "app/components/acme/fancy_widget/component.rb", /FancyWidget/
      assert_file "app/helpers/acme/widget_helper.rb", /WidgetHelper/
      # button is gem-satisfied: provided at runtime, never copied.
      assert_no_file "app/components/poetry/ui/button/component.rb"
      # @poetry/app-shell is a copy-in block: installed via its own generator.
      assert_file "app/views/blocks/_app_shell.html.erb", /this file is yours/
    end

    def test_css_merges_into_a_community_file_and_the_tailwind_entry
      prepare_remote_fixtures
      run_generator %w[./items/fancy-widget.json]

      assert_file "app/assets/tailwind/poetry/community/fancy-widget.css" do |css|
        assert_match(/--widget-accent: oklch\(0.6 0.1 250\);/, css)
        assert_match(/\.acme-widget \{ color: var\(--widget-accent\); \}/, css)
      end
      assert_file "app/assets/tailwind/application.css",
                  %r{@import "\./poetry/community/fancy-widget\.css";}
    end

    # Once, also where the entry file's last line has lost its newline.
    def test_a_rerun_imports_the_items_css_once
      prepare_remote_fixtures
      2.times { run_generator %w[./items/fancy-widget.json] }
      entry = File.join(destination_root, "app/assets/tailwind/application.css")
      File.write(entry, File.read(entry).chomp)
      run_generator %w[./items/fancy-widget.json]

      assert_equal 1, File.read(entry).scan('@import "./poetry/community/fancy-widget.css";').size
    end

    def test_provenance_lands_in_the_manifest_and_registries_config_survives
      prepare_remote_fixtures
      FileUtils.mkdir_p(File.join(destination_root, "config"))
      File.write(File.join(destination_root, "config/poetry_components.yml"),
                 YAML.dump({ "registries" => { "@acme" => "https://acme.dev/r/{name}.json" },
                             "components" => {} }))
      run_generator %w[./items/fancy-widget.json]

      assert_file "config/poetry_components.yml" do |manifest|
        parsed = YAML.safe_load(manifest)

        assert_equal "./items/fancy-widget.json", parsed.dig("components", "fancy-widget", "source")
        assert_equal "./items/widget-helper.json", parsed.dig("components", "widget-helper", "source")
        assert_equal "https://acme.dev/r/{name}.json", parsed.dig("registries", "@acme"),
                     "a manifest rewrite must never drop the registries config"
      end
    end

    def test_reruns_never_clobber_local_edits
      prepare_remote_fixtures
      run_generator %w[./items/fancy-widget.json]
      local = File.join(destination_root, "app/components/acme/fancy_widget/component.rb")
      File.write(local, "# customized\n")

      run_generator %w[./items/fancy-widget.json]

      assert_equal "# customized\n", File.read(local)
    end

    def test_a_traversal_target_aborts_before_any_write
      write_fixture("evil", { "name" => "evil", "type" => "registry:component",
                              "files" => [{ "path" => "x.rb", "content" => "boom",
                                            "target" => "config/initializers/evil.rb" }] })

      assert_raises(Poetry::Core::RegistryInstaller::Error) { run_generator %w[./items/evil.json] }
      assert_no_file "config/initializers/evil.rb"
    end

    def test_local_blocks_install_through_poetry_add_too
      run_generator %w[app-shell]

      assert_file "app/views/blocks/_app_shell.html.erb"
    end

    def test_local_component_copies_include_nested_subcomponents_and_subdirs
      run_generator %w[Command Tooltip]

      assert_file "app/components/poetry/ui/command/component.rb"
      # command/dialog rides along (the sibling-file nesting convention).
      assert_file "app/components/poetry/ui/command/dialog_component.rb"
      # tooltip has a real previews/ SUBDIRECTORY - the recursive copy fix
      # (the old flat glob EISDIR-crashed reading the directory entry).
      assert_file "app/components/poetry/ui/tooltip/previews/provider_row.html.erb"
    end

    def test_an_item_with_a_stimulus_controller_refreshes_the_controllers_manifest
      controller = <<~JS
        import { Controller } from "@hotwired/stimulus"

        export default class extends Controller {
          static targets = ["count"]
          static values = { step: Number }

          tick() {}
        }
      JS
      write_fixture("ticker", { "name" => "ticker", "type" => "registry:component",
                                "files" => [{ "path" => "app/javascript/controllers/acme/ticker_controller.js",
                                              "content" => controller }] })
      output = run_generator %w[./items/ticker.json]

      assert_match(%r{stimulus.*config/controllers_manifest.json \(1 controller\)}, output)
      assert_file "config/controllers_manifest.json" do |manifest|
        entry = JSON.parse(manifest).fetch("acme--ticker")

        assert_equal ["count"], entry["targets"]
        assert_includes entry["methods"], "tick"
      end
    end

    # A bundle credits every library inside it: several origins, each with
    # its own notice.
    BUNDLE_ITEM = {
      "name" => "editor-island", "type" => "registry:component",
      "meta" => {
        "community" => true,
        "source" => { "registry" => "@tiptap", "item" => "react", "url" => "https://www.npmjs.com/package/@tiptap/react",
                      "repository" => "https://github.com/ueberdosis/tiptap", "license" => "MIT",
                      "copyright" => "Copyright (c) 2025, Tiptap GmbH", "notice" => "MIT License (Tiptap)" },
        "sources" => [
          { "registry" => "@tiptap", "item" => "react", "url" => "https://www.npmjs.com/package/@tiptap/react",
            "repository" => "https://github.com/ueberdosis/tiptap", "license" => "MIT",
            "copyright" => "Copyright (c) 2025, Tiptap GmbH", "notice" => "MIT License (Tiptap)" },
          { "registry" => "@react", "item" => "react", "url" => "https://www.npmjs.com/package/react",
            "repository" => "https://github.com/facebook/react", "license" => "MIT",
            "copyright" => "Copyright (c) Meta Platforms, Inc. and affiliates.", "notice" => "MIT License (React)" }
        ]
      },
      "files" => [{ "path" => "app/javascript/community/islands/editor.js",
                    "content" => "export function mount() {}\n" }]
    }.freeze

    def test_a_bundle_credits_every_origin_in_the_notices_and_lists_them_in_the_manifest
      prepare_community
      write_fixture("editor-island", BUNDLE_ITEM)

      output = run_generator %w[@poetry/editor-island]

      assert_match(%r{adapted from @tiptap/react \(MIT\), @react/react \(MIT\)}, output)
      assert_file "THIRD_PARTY_NOTICES.md" do |notices|
        assert_equal 1, notices.scan("<!-- poetry:add editor-island -->").size
        assert_includes notices, "Adapted from @tiptap/react"
        assert_includes notices, "Adapted from @react/react"
        assert_includes notices, "MIT License (React)"
      end
      assert_file "config/poetry_components.yml" do |manifest|
        entry = YAML.safe_load(manifest, permitted_classes: [Date]).dig("components", "editor-island")

        assert_nil entry["origin"]
        assert_equal(%w[@tiptap @react], entry["origins"].map { |origin| origin["registry"] })
        assert(entry["origins"].none? { |origin| origin.key?("notice") })
      end
    end

    MODULE_ITEM = {
      "name" => "mesh-island", "type" => "registry:component", "meta" => { "community" => true },
      "files" => [{ "path" => "app/components/community/mesh_island/component.rb",
                    "content" => "class Community::MeshIsland::Component < Poetry::Core::Component\nend\n" },
                  { "path" => "app/javascript/community/islands/mesh.js",
                    "content" => "export function mount() {}\n" }]
    }.freeze

    COMMUNITY_PIN = %(pin_all_from "app/javascript/community", under: "community", preload: false)

    def importmap_with(content)
      importmap = File.join(destination_root, "config/importmap.rb")
      FileUtils.mkdir_p(File.dirname(importmap))
      File.write(importmap, content)
      importmap
    end

    # Once, and said once: also where the pin, the importmap's last line,
    # has lost its newline.
    def test_an_item_with_a_module_under_community_pins_the_directory_once
      write_fixture("mesh-island", MODULE_ITEM)
      importmap = importmap_with(%(pin "application"\n))

      first = run_generator %w[./items/mesh-island.json]
      File.write(importmap, File.read(importmap).chomp)
      again = run_generator %w[./items/mesh-island.json]

      assert_file "app/javascript/community/islands/mesh.js", /mount/
      assert_match(%r{importmap\s+pinned app/javascript/community as community/\* - the item's module loads by},
                   first)
      refute_match(/pinned/, again)
      assert_equal 1, File.read(importmap).scan(COMMUNITY_PIN).size
      assert_equal 1, File.read(importmap).scan("pin_all_from").size
      # poetry check reads the line as the community/ prefix.
      assert_includes Poetry::Core::Check.importmap_pins(destination_root), "community"
    end

    # A pin of the directory already there, the one 0.2.0 wrote (which
    # poetry:install rewrites) or the app's own, is the pin: none is added.
    def test_an_existing_pin_of_the_directory_is_not_repeated
      [%(pin_all_from "app/javascript/community", under: "community"\n),
       %(pin_all_from 'app/javascript/community', under: 'community', preload: true\n)].each do |line|
        prepare_destination
        write_fixture("mesh-island", MODULE_ITEM)
        importmap = importmap_with(line)

        output = run_generator %w[./items/mesh-island.json]

        assert_file "app/javascript/community/islands/mesh.js"
        assert_equal line, File.read(importmap)
        refute_match(/importmap/, output)
      end
    end

    # A destroy takes the item's module out and leaves the importmap to the
    # app: the pin serves every community module, so a destroy names none.
    def test_a_destroy_says_nothing_of_the_pin
      write_fixture("mesh-island", MODULE_ITEM)
      run_generator %w[./items/mesh-island.json]

      output = run_generator %w[./items/mesh-island.json], behavior: :revoke

      assert_no_file "app/javascript/community/islands/mesh.js"
      refute_match(/importmap/, output)
    end

    def test_a_community_module_in_an_app_without_an_importmap_is_named_for_its_bundler
      write_fixture("mesh-island", MODULE_ITEM)

      output = run_generator %w[./items/mesh-island.json]

      assert_match(%r{note\s+no config/importmap\.rb - serve app/javascript/community from your bundler as community/},
                   output)
      assert_no_file "config/importmap.rb"
    end

    def test_an_item_without_a_community_module_leaves_the_importmap_alone
      prepare_remote_fixtures
      importmap = File.join(destination_root, "config/importmap.rb")
      FileUtils.mkdir_p(File.dirname(importmap))
      File.write(importmap, %(pin "application"\n))

      run_generator %w[./items/fancy-widget.json]

      assert_equal %(pin "application"\n), File.read(importmap)
    end

    def test_an_item_without_a_controller_leaves_the_controllers_manifest_alone
      prepare_remote_fixtures
      run_generator %w[./items/fancy-widget.json]

      assert_no_file "config/controllers_manifest.json"
    end
    PORT = {
      "name" => "phone-mockup", "type" => "registry:component",
      "registryDependencies" => %w[button frame-helper],
      "meta" => { "community" => true,
                  "source" => { "registry" => "@acme", "item" => "iphone", "url" => "https://acme.dev/r/iphone",
                                "repository" => "https://github.com/acme/ui", "license" => "MIT",
                                "copyright" => "Copyright (c) 2025 Acme",
                                "notice" => "MIT License\n\nPermission is hereby granted" } },
      "files" => [{ "path" => "app/components/community/phone_mockup/component.rb",
                    "content" => "class Community::PhoneMockup::Component < Poetry::Core::Component\nend\n" }]
    }.freeze

    FRAME = { "name" => "frame-helper", "type" => "registry:lib", "meta" => { "community" => true },
              "files" => [{ "path" => "app/helpers/community/frame_helper.rb",
                            "content" => "module Community::FrameHelper\nend\n" }] }.freeze

    def prepare_community(manifest = {})
      write_fixture("phone-mockup", PORT)
      write_fixture("frame-helper", FRAME)
      FileUtils.mkdir_p(File.join(destination_root, "config"))
      File.write(File.join(destination_root, "config/poetry_components.yml"),
                 YAML.dump({ "community" => "./items/{name}.json" }.merge(manifest)))
    end

    def test_an_at_poetry_name_the_gems_do_not_ship_is_a_community_item
      prepare_community
      output = run_generator %w[@poetry/phone-mockup]

      assert_file "app/components/community/phone_mockup/component.rb"
      assert_file "app/helpers/community/frame_helper.rb", /FrameHelper/
      assert_no_file "app/components/poetry/ui/button/component.rb"
      assert_match(/phone-mockup: a community item, reviewed and checked in CI, not audited/, output)
      assert_match(%r{adapted from @acme/iphone \(MIT\)}, output)
      assert_match(/frame-helper: a community item, reviewed and checked in CI, not audited$/, output,
                   "an original community item names no origin")
    end

    def test_an_at_poetry_name_the_gems_ship_stays_local
      prepare_community
      run_generator %w[@poetry/badge]

      assert_file "app/components/poetry/ui/badge/component.rb"
    end

    def test_a_ports_origin_lands_in_the_manifest_and_the_notices_once
      prepare_community("registries" => { "@acme" => "https://acme.dev/r/{name}.json" })
      run_generator %w[@poetry/phone-mockup]
      run_generator %w[@poetry/phone-mockup]

      assert_file "config/poetry_components.yml" do |manifest|
        entry = YAML.safe_load(manifest).dig("components", "phone-mockup")

        assert_equal "@poetry/phone-mockup", entry["source"]
        assert entry["community"]
        assert_equal "https://github.com/acme/ui", entry.dig("origin", "repository")
        assert_nil entry.dig("origin", "notice"), "the license text lives in the notices, not the manifest"
      end
      assert_file "THIRD_PARTY_NOTICES.md" do |notices|
        assert_equal 1, notices.scan("## phone-mockup").size
        assert_match(%r{Adapted from @acme/iphone \(https://acme.dev/r/iphone\), https://github.com/acme/ui\.}, notices)
        assert_match(/License: MIT\. Copyright \(c\) 2025 Acme/, notices)
        assert_match(/Permission is hereby granted/, notices)
        refute_match(/frame-helper/, notices, "an original community item credits no origin")
      end
    end

    # -- the record: version and digests -------------------------------------

    CARD = "app/components/community/note_card/component.rb"
    STYLE = "app/components/community/note_card/style.rb"

    def note_card(version, body)
      { "name" => "note-card", "type" => "registry:component",
        "meta" => { "community" => true, "version" => version },
        "files" => [{ "path" => CARD, "content" => "# card #{body}\n" },
                    { "path" => STYLE, "content" => "# style #{body}\n" }] }
    end

    def digest(content)
      Poetry::Core::RegistryInstaller.digest(content)
    end

    def recorded(name)
      YAML.safe_load_file(File.join(destination_root, "config/poetry_components.yml"),
                          permitted_classes: [Date]).dig("components", name)
    end

    def test_the_manifest_records_the_items_version_and_a_digest_of_each_file_written
      prepare_community
      write_fixture("note-card", note_card("aaa111", "one"))
      prepare_remote_fixtures

      run_generator %w[@poetry/note-card ./items/fancy-widget.json]

      assert_equal "aaa111", recorded("note-card")["version"]
      assert_equal({ CARD => digest("# card one\n"), STYLE => digest("# style one\n") }, recorded("note-card")["files"])
      widget = recorded("fancy-widget")
      stylesheet = "app/assets/tailwind/poetry/community/fancy-widget.css"

      assert_nil widget["version"], "an item that states no version records none"
      assert_equal ["app/components/acme/fancy_widget/component.rb", stylesheet], widget["files"].keys
      assert_equal digest(File.binread(File.join(destination_root, stylesheet))), widget["files"][stylesheet]
    end

    def test_a_rerun_that_skips_an_edited_file_keeps_what_the_record_says_it_was_copied_from
      prepare_community
      write_fixture("note-card", note_card("aaa111", "one"))
      run_generator %w[@poetry/note-card]
      File.write(File.join(destination_root, CARD), "# customized\n")
      write_fixture("note-card", note_card("bbb222", "two"))

      run_generator %w[@poetry/note-card]

      assert_equal "# customized\n", File.read(File.join(destination_root, CARD))
      assert_equal "aaa111", recorded("note-card")["version"]
      assert_equal({ CARD => digest("# card one\n"), STYLE => digest("# style one\n") }, recorded("note-card")["files"])
    end

    def test_a_file_deleted_and_added_again_records_the_item_it_now_comes_from
      prepare_community
      write_fixture("note-card", note_card("aaa111", "one"))
      run_generator %w[@poetry/note-card]
      write_fixture("note-card", note_card("bbb222", "two"))
      FileUtils.rm(File.join(destination_root, STYLE))

      run_generator %w[@poetry/note-card]

      assert_equal "# style two\n", File.read(File.join(destination_root, STYLE))
      assert_equal({ CARD => digest("# card one\n"), STYLE => digest("# style two\n") }, recorded("note-card")["files"])
      assert_equal "aaa111", recorded("note-card")["version"], "the version moves once every file matches the item"

      FileUtils.rm(File.join(destination_root, CARD))
      run_generator %w[@poetry/note-card]

      assert_equal "bbb222", recorded("note-card")["version"]
      assert_equal({ CARD => digest("# card two\n"), STYLE => digest("# style two\n") }, recorded("note-card")["files"])
    end

    def test_force_takes_the_current_item_and_moves_the_record
      prepare_community
      write_fixture("note-card", note_card("aaa111", "one"))
      run_generator %w[@poetry/note-card]
      File.write(File.join(destination_root, CARD), "# customized\n")
      write_fixture("note-card", note_card("bbb222", "two"))

      run_generator %w[@poetry/note-card --force]

      assert_equal "# card two\n", File.read(File.join(destination_root, CARD))
      assert_equal "bbb222", recorded("note-card")["version"]
      assert_equal({ CARD => digest("# card two\n"), STYLE => digest("# style two\n") }, recorded("note-card")["files"])
    end

    def test_a_record_from_before_digests_gains_them_only_for_files_that_match_the_item
      prepare_community("components" => { "note-card" => { "source" => "@poetry/note-card", "community" => true } })
      write_fixture("note-card", note_card("bbb222", "two"))
      FileUtils.mkdir_p(File.join(destination_root, File.dirname(CARD)))
      File.write(File.join(destination_root, CARD), "# card one\n")

      run_generator %w[@poetry/note-card]

      assert_equal({ "source" => "@poetry/note-card", "community" => true,
                     "files" => { STYLE => digest("# style two\n") } }, recorded("note-card"))
    end

    def test_a_name_another_source_installed_keeps_its_record
      prepare_community("components" => { "note-card" => { "version" => "0.1.0" } })
      write_fixture("note-card", note_card("aaa111", "one"))

      run_generator %w[@poetry/note-card]

      assert_equal({ "version" => "0.1.0" }, recorded("note-card"))
    end

    def test_an_unknown_bare_name_points_at_the_community_address
      error = assert_raises(ArgumentError) { run_generator %w[phone-mockup] }

      assert_match(%r{add it as @poetry/phone-mockup}, error.message)
    end

    # -- which addresses the gems answer ---------------------------------------

    BADGE = { "name" => "badge", "type" => "registry:component",
              "files" => [{ "path" => "app/components/acme/badge/component.rb",
                            "content" => "class Acme::Badge::Component < Poetry::Core::Component\nend\n" }] }.freeze

    # A name the gems ship, asked for under another registry, is that
    # registry's item.
    def test_another_registrys_item_named_like_a_shipped_component_is_fetched
      prepare_community("registries" => { "@acme" => "./items/{name}.json" })
      write_fixture("badge", BADGE)

      run_generator %w[@acme/badge]

      assert_file "app/components/acme/badge/component.rb"
      assert_no_file "app/components/poetry/ui/badge/component.rb"
    end

    # A block or a recipe the gems ship, named under @poetry, installs from
    # the gems as a component does: the community template has neither.
    def test_an_at_poetry_block_or_recipe_the_gems_ship_stays_local
      prepare_community

      run_generator %w[@poetry/app-shell @poetry/agent-embed]

      assert_file "app/views/blocks/_app_shell.html.erb", /this file is yours/
      assert_file "app/javascript/controllers/agent_demo_controller.js"
    end

    # -- the record, first time and by hand --------------------------------------

    # A first install over files the app already has in another form: the
    # record names the source, and no version and no digest of the app's.
    def test_a_first_install_over_the_apps_own_files_records_the_source_alone
      prepare_community
      write_fixture("note-card", note_card("aaa111", "one"))
      [CARD, STYLE].each do |path|
        FileUtils.mkdir_p(File.join(destination_root, File.dirname(path)))
        File.write(File.join(destination_root, path), "# the app's own\n")
      end

      run_generator %w[@poetry/note-card]

      assert_equal "# the app's own\n", File.read(File.join(destination_root, CARD))
      assert_equal({ "source" => "@poetry/note-card", "community" => true }, recorded("note-card"))
    end

    # A record of another shape, written by hand, is the app's to keep.
    def test_a_record_that_is_not_a_mapping_is_kept_as_it_is
      prepare_community("components" => { "note-card" => ["written by hand"] })
      write_fixture("note-card", note_card("aaa111", "one"))

      run_generator %w[@poetry/note-card]

      assert_equal ["written by hand"], recorded("note-card")
    end

    # -- the notices ---------------------------------------------------------

    # A host's own notices file gains the port's credit after its own
    # lines, and the run does not call the file skipped.
    def test_a_hosts_own_notices_gain_the_ports_credit
      prepare_community
      own = "# Our notices\n\nlibfoo, MIT.\n"
      File.write(File.join(destination_root, "THIRD_PARTY_NOTICES.md"), own)

      output = run_generator %w[@poetry/phone-mockup]

      notices = File.read(File.join(destination_root, "THIRD_PARTY_NOTICES.md"))

      assert notices.start_with?(own), "the host's lines come first, as they were"
      assert_includes notices, "<!-- poetry:add phone-mockup -->"
      refute_match(/skip\s+THIRD_PARTY_NOTICES\.md/, output)
    end

    # Credited once per item, also when the port's origin reads otherwise
    # later.
    def test_a_port_is_credited_once_when_its_origin_reads_otherwise_later
      prepare_community
      run_generator %w[@poetry/phone-mockup]
      source = PORT.dig("meta", "source").merge("copyright" => "Copyright (c) 2026 Acme")
      write_fixture("phone-mockup", PORT.merge("meta" => PORT["meta"].merge("source" => source)))

      run_generator %w[@poetry/phone-mockup]

      assert_file "THIRD_PARTY_NOTICES.md" do |notices|
        assert_equal 1, notices.scan("## phone-mockup").size
      end
    end

    # An origin with no notice text is credited by its name, license and
    # copyright alone.
    def test_an_origin_without_a_notice_text_is_credited_without_one
      prepare_community
      source = PORT.dig("meta", "source").except("notice")
      write_fixture("phone-mockup", PORT.merge("meta" => PORT["meta"].merge("source" => source)))

      run_generator %w[@poetry/phone-mockup]

      assert_file "THIRD_PARTY_NOTICES.md" do |notices|
        assert_match(/License: MIT\. Copyright \(c\) 2025 Acme/, notices)
        refute_includes notices, "```"
      end
    end

    # -- the controllers manifest --------------------------------------------

    STIMULUS = <<~JS
      import { Controller } from "@hotwired/stimulus"

      export default class extends Controller {
        tick() {}
      }
    JS

    UNREADABLE = <<~JS
      import SomeLib from "some-lib"

      export default class extends SomeLib {}
    JS

    CONTROLLERS = "app/javascript/controllers/acme"

    # An item of these files, each path with its content.
    def item(name, files)
      { "name" => name, "type" => "registry:component",
        "files" => files.map { |path, content| { "path" => path, "content" => content } } }
    end

    # Controllers among an item's other files refresh the manifest too,
    # counted in the plural past one.
    def test_an_item_with_two_controllers_among_its_files_refreshes_the_manifest
      write_fixture("clock", item("clock", "app/components/acme/clock/component.rb" => "# clock\n",
                                           "#{CONTROLLERS}/clock_controller.js" => STIMULUS,
                                           "#{CONTROLLERS}/alarm_controller.js" => STIMULUS))

      output = run_generator %w[./items/clock.json]

      assert_match(%r{stimulus\s+wrote config/controllers_manifest\.json \(2 controllers\)}, output)
      assert_file "config/controllers_manifest.json" do |manifest|
        assert_equal %w[acme--alarm acme--clock], JSON.parse(manifest).keys.sort
      end
    end

    # A controller the manifest cannot read is named, with the reason.
    def test_a_controller_the_manifest_cannot_read_is_named_with_the_reason
      write_fixture("fancy", item("fancy", "#{CONTROLLERS}/fancy_controller.js" => UNREADABLE))

      output = run_generator %w[./items/fancy.json]

      assert_match(/stimulus\s+skipped acme--fancy: \S.* \(unvalidated until written by hand\)$/, output)
    end

    # A --pretend run writes no controllers manifest and pins nothing, and
    # says it did neither.
    def test_a_pretend_run_neither_writes_the_controllers_manifest_nor_pins
      write_fixture("clock", item("clock", "#{CONTROLLERS}/clock_controller.js" => STIMULUS))
      write_fixture("mesh-island", MODULE_ITEM)
      importmap = importmap_with(%(pin "application"\n))

      output = run_generator %w[./items/clock.json ./items/mesh-island.json --pretend]

      assert_no_file "config/controllers_manifest.json"
      assert_equal %(pin "application"\n), File.read(importmap)
      refute_match(/stimulus|importmap/, output)
    end

    # -- the stylesheets and the report ------------------------------------

    # An item's stylesheet in an app with no Tailwind entry is written, and
    # its import line named for the person to add.
    def test_an_items_css_without_a_tailwind_entry_is_written_and_its_import_named
      write_fixture("fancy-widget", WIDGET)
      write_fixture("widget-helper", HELPER)
      named = %(no app/assets/tailwind/application.css - add yourself: @import "./poetry/community/fancy-widget.css";)

      output = run_generator %w[./items/fancy-widget.json]

      assert_file "app/assets/tailwind/poetry/community/fancy-widget.css", /acme-widget/
      assert_match(/note\s+#{Regexp.escape(named)}$/, output)
      assert_no_file "app/assets/tailwind/application.css"
    end

    def test_an_item_without_css_says_nothing_of_the_tailwind_entry
      write_fixture("widget-helper", HELPER)

      output = run_generator %w[./items/widget-helper.json]

      assert_file "app/helpers/acme/widget_helper.rb"
      refute_match(/tailwind/, output)
    end

    # The report: what the gems provide, the gems to add, the docs, and no
    # word of a community item for an item that is none.
    def test_the_report_names_what_the_gems_provide_the_gems_to_add_and_the_docs
      prepare_remote_fixtures

      output = run_generator %w[./items/fancy-widget.json]

      assert_match(/^\s*runtime\s+button - provided by the installed poetry gems \(no copy needed\)$/, output)
      assert_match(/^\s*gemfile\s+this item needs gem "acme_sdk" - add it to your Gemfile \(never run for you\)$/,
                   output)
      assert_match(/^\s*docs\s+Set config\.acme_sdk_key before first render\.$/, output)
      refute_match(/a community item/, output)
    end

    # -- a destroy -------------------------------------------------------------

    # A destroy undoes the item: its files, its block, its stylesheet with
    # the import line, and its records. It prints none of the report.
    def test_a_destroy_undoes_the_item
      prepare_remote_fixtures
      entry = File.join(destination_root, "app/assets/tailwind/application.css")
      before = File.read(entry)
      run_generator %w[./items/fancy-widget.json]

      output = run_generator %w[./items/fancy-widget.json], behavior: :revoke

      assert_no_file "app/components/acme/fancy_widget/component.rb"
      assert_no_file "app/helpers/acme/widget_helper.rb"
      assert_no_file "app/views/blocks/_app_shell.html.erb"
      assert_no_file "app/assets/tailwind/poetry/community/fancy-widget.css"
      assert_equal before, File.read(entry)
      assert_equal({}, YAML.safe_load_file(File.join(destination_root, "config/poetry_components.yml"))["components"])
      refute_match(/^\s*(runtime|gemfile|docs|render)\s/, output)
    end

    # A record another source wrote, or the app wrote by hand, is not the
    # destroy's to take out; with none of its own, the destroy leaves the
    # manifest as the app wrote it.
    def test_a_destroy_keeps_the_records_it_did_not_write
      prepare_remote_fixtures
      others = { "widget-helper" => { "source" => "@other/widget-helper" }, "fancy-widget" => ["by hand"] }
      manifest = File.join(destination_root, "config/poetry_components.yml")
      FileUtils.mkdir_p(File.dirname(manifest))
      File.write(manifest, YAML.dump("components" => others))
      run_generator %w[./items/fancy-widget.json]
      written = "# kept as written\n#{File.read(manifest)}"
      File.write(manifest, written)

      run_generator %w[./items/fancy-widget.json], behavior: :revoke

      assert_equal written, File.read(manifest)
      assert_equal others, YAML.safe_load_file(manifest)["components"]
    end

    # An item's stylesheet in an app with no Tailwind entry: its destroy
    # names no import line to add.
    def test_a_destroy_without_a_tailwind_entry_names_no_import
      write_fixture("fancy-widget", WIDGET)
      write_fixture("widget-helper", HELPER)
      run_generator %w[./items/fancy-widget.json]

      output = run_generator %w[./items/fancy-widget.json], behavior: :revoke

      assert_no_file "app/assets/tailwind/poetry/community/fancy-widget.css"
      refute_match(/tailwind/, output.lines.grep_v(/^\s*remove\s/).join)
    end

    # A destroy rebuilds the controllers manifest from the controllers it
    # leaves.
    def test_a_destroy_takes_its_controllers_out_of_the_controllers_manifest
      write_fixture("clock", item("clock", "#{CONTROLLERS}/clock_controller.js" => STIMULUS))
      write_fixture("alarm", item("alarm", "#{CONTROLLERS}/alarm_controller.js" => STIMULUS))
      run_generator %w[./items/clock.json ./items/alarm.json]

      output = run_generator %w[./items/alarm.json], behavior: :revoke

      assert_match(%r{stimulus\s+wrote config/controllers_manifest\.json \(1 controller\)}, output)
      assert_file "config/controllers_manifest.json" do |manifest|
        assert_equal %w[acme--clock], JSON.parse(manifest).keys
      end
    end

    # A port's destroy keeps its credit, the host's file, and names no
    # community item.
    def test_a_ports_destroy_keeps_the_credit
      prepare_community
      run_generator %w[@poetry/phone-mockup]
      notices = File.join(destination_root, "THIRD_PARTY_NOTICES.md")
      credited = File.read(notices)

      output = run_generator %w[@poetry/phone-mockup], behavior: :revoke

      assert_equal credited, File.read(notices)
      refute_match(/^\s*community\s/, output)
    end

    # Where the host has taken its notices file away, a destroy leaves it so.
    def test_a_ports_destroy_writes_no_notices_where_the_host_has_none
      prepare_community
      run_generator %w[@poetry/phone-mockup]
      File.delete(File.join(destination_root, "THIRD_PARTY_NOTICES.md"))

      run_generator %w[@poetry/phone-mockup], behavior: :revoke

      assert_no_file "THIRD_PARTY_NOTICES.md"
    end
  end
end
