# frozen_string_literal: true

require "test_helper"

module Poetry
  module Core
    # poetry check: the consumer-markup linter. Component/option/
    # variant rules run against an inline catalog (self-contained); the
    # Stimulus wiring rules run against the REAL controllers manifest (a
    # dialog controller genuinely exists in this repo).
    class CheckTest < Minitest::Test
      ICON_ENTRY = {
        "options" => [
          { "name" => "label", "type" => "string" },
          { "name" => "name", "type" => "symbol", "required" => true, "format" => "icon-name" }
        ]
      }.freeze

      CATALOG = Check::Catalog.new(
        {
          "poetry/ui/button" => {
            "options" => [{ "name" => "loading" }, { "name" => "type" }, { "name" => "label" }],
            "styles" => [
              { "name" => "variant", "variants" => %w[default destructive outline ghost] },
              { "name" => "size", "variants" => %w[default sm lg] }
            ],
            "requires_any" => [
              { "hint" => "nothing visible renders without one", "content" => true,
                "slots" => %w[leading trailing], "options" => %w[loading] }
            ]
          },
          "poetry/ui/command" => {
            "options" => [{ "name" => "placeholder" }], "styles" => [],
            "requires_any" => [
              { "hint" => "the input's accessible name",
                "options" => %w[id aria-label aria-labelledby aria] }
            ]
          },
          "poetry/ui/select" => { "options" => [{ "name" => "name" },
                                                { "name" => "placeholder" }] },
          "poetry/ui/tabs" => {
            "options" => [{ "name" => "label" }],
            "tools" => [{ "name" => "set_value", "description" => "Activate the tab whose value matches.",
                          "executes" => "poetry--core--tabs#setValue" }]
          },
          "poetry/ui/icon" => ICON_ENTRY,
          "poetry/ui/alert" => {
            "styles" => [{ "name" => "variant", "variants" => %w[default destructive],
                           "default" => "default", "required" => true }],
            "slots" => [
              { "name" => "icon", "many" => false, "component" => "poetry/ui/icon" },
              { "name" => "title", "many" => false },
              { "name" => "actions", "many" => true },
              { "name" => "rows", "many" => true, "types" => %w[row divider],
                "setter_args" => { "row" => 1, "divider" => 0 } },
              { "name" => "badge", "many" => false, "component" => "poetry/ui/badge" },
              { "name" => "confirm", "many" => false, "component" => "poetry/ui/button" }
            ],
            "slot_extras" => ["link"]
          },
          "poetry/ui/kbd" => {
            "styles" => [], "options" => [],
            "requires_any" => [{ "hint" => "a key", "slots" => %w[key] }]
          },
          "poetry/ui/toolbar" => {
            "styles" => [], "options" => [],
            "slots" => [{ "name" => "shortcut", "many" => false, "component" => "poetry/ui/kbd" }]
          },
          "poetry/ui/avatar" => {
            "options" => [{ "name" => "src" }, { "name" => "label" }],
            "requires_content" => "the initials fallback"
          },
          "poetry/ui/badge" => {
            "styles" => [{ "name" => "variant", "variants" => %w[default success] }],
            "requires_content" => "the visible status text",
            "identity" => false
          },
          "poetry/ui/carousel" => {
            "options" => [{ "name" => "label" }],
            "slots" => [
              { "name" => "items", "many" => true,
                "setter_kwargs" => { "item" => ["classes"] },
                "yieldless" => ["item"],
                "required_content" => { "item" => "the slide" } }
            ]
          },
          "poetry/ui/menubar" => {
            "styles" => [], "options" => [],
            "required_slots" => { "menu" => "at least one menu" },
            "slots" => [
              { "name" => "menus", "many" => true, "setter_args" => { "menu" => 0 },
                "builders" => {
                  "menu" => {
                    "required_slots" => { "trigger" => "the top-level menu button",
                                          "item" => "at least one item" },
                    "slots" => [
                      { "name" => "trigger", "many" => false, "setter_args" => { "trigger" => 0 } },
                      { "name" => "items", "many" => true, "types" => %w[item separator checkbox_item],
                        "setter_args" => { "item" => 0, "separator" => 0, "checkbox_item" => 0 } }
                    ]
                  }
                } }
            ]
          }
        },
        helper_entries: {
          "poetry_input_group_addon" => {
            "options" => [{ "name" => "align", "type" => "symbol", "default" => "inline-start",
                            "variants" => %w[inline-start inline-end block-start block-end] }]
          },
          "poetry_sidebar_group" => {},
          "poetry_table_cell" => { "identity" => false },
          "poetry_webmcp_form" => { "yields" => "the form builder" },

          "poetry_chart" => { "yields" => "the dispatched chart component" }
        },
        icon_names: %w[circle-alert folder-plus triangle-alert],
        helper_args: { "poetry_button" => 0, "poetry_sidebar_group" => 0, "poetry_chart" => 1,
                       "poetry_webmcp_form" => 0 }
      ).freeze

      def lint(source) = Check.lint(source, catalog: CATALOG)

      # --- the catalog of an app that is never booted ---

      def committed_app
        Dir.mktmpdir do |dir|
          shipped = Pathname(dir).join("gem")
          app = Pathname(dir).join("app")
          shipped.join("config").mkpath
          shipped.join(Registry::RELATIVE_PATH).write(<<~YAML)
            components:
              poetry/ui/button:
                styles:
                - name: variant
                  variants: [default, ghost]
            helpers:
              poetry_button_group: {}
            internals:
            - Poetry::Ui::Hidden
          YAML
          app.join("app/components").mkpath
          app.join("app/components/pill_component.rb").write("class PillComponent\n  helper :status_pill\nend\n")
          app.join("app/helpers").mkpath
          app.join("app/helpers/pager_helper.rb").write("module PagerHelper\n  def poetry_pager(page) = page\nend\n")
          yield app, shipped
        end
      end

      def test_the_committed_catalog_is_the_gems_registries_and_the_apps_own_files
        committed_app do |app, shipped|
          catalog = Check::Catalog.committed(app_root: app, roots: [shipped])
          lint = ->(source) { Check.lint(source, catalog: catalog).map(&:message) }

          %w[poetry_button poetry_button_group status_pill poetry_pager].each do |helper|
            assert catalog.helper?(helper), "#{helper} is a helper of the app"
          end
          assert catalog.host_helper?("poetry_pager")
          assert_includes catalog.internals, "Poetry::Ui::Hidden"
          assert_includes lint.call(%(<%= poetry_button(variant: :nope) %>)).first, "is not a poetry_button variant"
          assert_empty lint.call(%(<%= status_pill(tone: :anything) %>)), "declared in source: valid, contract unknown"
        end
      end

      # Once the app committed its registry, the file is the truth: its
      # contracts are checked, and the source is not read for names.
      def test_the_committed_catalog_reads_an_apps_committed_registry_in_place_of_its_source
        committed_app do |app, shipped|
          app.join("config").mkpath
          app.join(Registry::RELATIVE_PATH).write(<<~YAML)
            components:
              demo/chip:
                helper: chip
                styles:
                - name: tone
                  variants: [calm, loud]
          YAML
          catalog = Check::Catalog.committed(app_root: app, roots: [shipped, app])

          assert catalog.helper?("chip")
          refute catalog.helper?("status_pill"), "the source scan is for an app that committed nothing"
          assert_includes Check.lint(%(<%= chip(tone: :shouting) %>), catalog: catalog).first.message,
                          "is not a chip tone (calm, loud)"
        end
      end

      def test_the_committed_catalog_needs_a_registry_to_read
        assert_raises(ArgumentError) { Check::Catalog.committed(roots: []) }
      end

      # An app component's entry: the declared helper maps it, so the
      # catalog, the collector, and every message use that name.
      HOST_CATALOG = Check::Catalog.new(
        {
          "poetry/ui/button" => { "options" => [{ "name" => "label" }], "styles" => [] },
          "demo/badge" => {
            "helper" => "demo_badge",
            "options" => [],
            "styles" => [{ "name" => "tone", "variants" => %w[neutral loud] }]
          }
        },
        helper_args: { "demo_badge" => 0 }
      )

      def test_an_app_entry_without_a_helper_maps_to_no_helper
        catalog = Check::Catalog.new({ "demo/pill" => { "class_name" => "Demo::Pill::Component", "styles" => [],
                                                        "options" => [], "slots" => [] } })

        refute catalog.helper?("poetry_demo_pill"), "no phantom helper"
        assert_nil catalog.helper_for("demo/pill")
      end

      def test_a_declared_helper_maps_its_entry_both_ways
        assert HOST_CATALOG.helper?("demo_badge")
        assert_equal "demo/badge", HOST_CATALOG.path_for("demo_badge")
        assert_equal "demo_badge", HOST_CATALOG.helper_for("demo/badge")
        assert_equal "poetry_button", HOST_CATALOG.helper_for("poetry/ui/button"), "gem entries keep the convention"
      end

      def test_a_declared_helper_is_linted_under_its_own_name
        findings = Check.lint(<<~ERB, catalog: HOST_CATALOG)
          <%= demo_badge(tone: :nope) { "x" } %>
          <%= demo_badge "positional" %>
          <%= poetry_bogus { "x" } %>
        ERB

        assert_equal %w[unknown-variant helper-arity unknown-component], findings.map(&:rule)
        assert_match(/is not a demo_badge tone/, findings[0].message)
        assert_match(/demo_badge/, findings[1].message)
      end

      def test_from_registries_merges_the_app_registry
        host = Data.define(:entries, :helper_args).new(
          entries: { "demo/badge" => { "helper" => "demo_badge", "options" => [], "styles" => [] } },
          helper_args: { "demo_badge" => 0 }
        )
        catalog = Check::Catalog.from_registries([Poetry::Core.root], host_registry: host)

        assert catalog.helper?("demo_badge")
        assert_equal 0, catalog.helper_args("demo_badge")
      end

      def rules(source) = lint(source).map(&:rule)
      def first(source, rule) = lint(source).find { |finding| finding.rule == rule }

      # A merged multi-gem catalog (the docs host shape): poetry/charts/*
      # components must map to their poetry_* helpers exactly like
      # poetry/ui/* ones (before this, pathless chart helpers read as
      # yielding wrappers and every `do |chart|` block was a
      # yieldless-block error).
      MERGED_CATALOG = Check::Catalog.new(
        {
          "poetry/ui/badge" => { "options" => [{ "name" => "variant" }] },
          "poetry/charts/area_chart" => {
            "options" => [{ "name" => "data", "required" => true }, { "name" => "config", "required" => true }],
            "slots" => [{ "name" => "areas", "many" => true }, { "name" => "grid", "many" => false }]
          }
        }
      ).freeze

      # --- WebMCP rules ---

      def test_webmcp_on_a_component_with_tools_is_clean
        assert_empty rules(%(<%= poetry_tabs(label: "Sections", webmcp: "sections") do |tabs| %><% end %>))
      end

      def test_webmcp_on_a_component_without_tools_is_an_error
        finding = first(%(<%= poetry_select(name: "plan", webmcp: "plan") %>), "webmcp-without-tools")

        assert_equal :error, finding.severity
        assert_match(/poetry_select declares no agent tools/, finding.message)
      end

      def test_webmcp_names_follow_the_grammar_and_never_repeat
        assert_includes rules(%(<%= poetry_tabs(webmcp: "Bad Name") do |t| %><% end %>)), "webmcp-name"

        source = <<~ERB
          <%= poetry_tabs(webmcp: "sections") do |t| %><% end %>
          <%= poetry_tabs(webmcp: "sections") do |t| %><% end %>
        ERB
        duplicate = first(source, "webmcp-duplicate-name")

        assert_equal :warning, duplicate.severity
        assert_equal 2, duplicate.line
        assert_match(/already names the instance on line 1/, duplicate.message)
      end

      def test_webmcp_composed_names_get_a_length_warning_past_chromes_guidance
        assert_empty rules(%(<%= poetry_tabs(webmcp: "sections") do |t| %><% end %>))
        finding = first(%(<%= poetry_tabs(webmcp: "the_settings_of_the_account_page") do |t| %><% end %>),
                        "webmcp-name-budget")

        assert_equal :warning, finding.severity
        assert_match(/poetry\.the_settings_of_the_account_page\.set_value \(\d+ chars\)/, finding.message)
      end

      def test_webmcp_form_autosubmit_is_get_only
        tool = %(tool: { name: "a", description: "b", autosubmit: true })
        mutating = "<%= poetry_webmcp_form(url: \"/x\", #{tool}) do |f| %><% end %>"

        assert_includes rules(mutating), "webmcp-autosubmit"
        assert_empty rules(mutating.sub("url:", "method: :get, url:"))
        plain = %(<%= poetry_webmcp_form(url: "/x", tool: { name: "a", description: "b" }) do |f| %><% end %>)

        assert_empty rules(plain)
      end

      def test_toolautosubmit_markup_is_get_only
        assert_includes rules(%(<form toolname="x" tooldescription="y" toolautosubmit method="post"></form>)),
                        "webmcp-autosubmit"
        assert_empty rules(%(<form toolname="x" tooldescription="y" toolautosubmit method="get"></form>))
        assert_empty rules(%(<form toolname="x" tooldescription="y" toolautosubmit></form>))
      end

      def test_the_catalog_exposes_the_element_level_stimulus_wiring
        catalog = Poetry::Core::Check::Catalog.from_registry(Poetry::Core.root)

        assert_equal [], catalog.stimulus_wiring("poetry/core/nope")
        assert_kind_of Array, catalog.stimulus_wiring("poetry/core/box")
      end

      def test_a_charts_component_helper_maps_to_its_path_in_a_merged_catalog
        findings = Check.lint(<<~ERB, catalog: MERGED_CATALOG)
          <%= poetry_area_chart(data: data, config: config) do |chart| %>
            <% chart.with_grid %>
          <% end %>
        ERB

        assert_empty findings.select { |f| f.rule == "yieldless-block" },
                     "a slot-yielding chart block is not a yieldless wrapper block"
      end

      def test_a_charts_helper_still_checks_its_option_contract
        findings = Check.lint(%(<%= poetry_area_chart(data: d, config: c, variant: :x) %>), catalog: MERGED_CATALOG)

        assert(findings.none? { |f| f.rule == "unknown-component" }, "poetry_area_chart resolves")
      end

      # --- ERB comments are prose, not Ruby ---

      def test_an_erb_comment_mentioning_helpers_is_never_parsed_as_ruby
        source = <<~ERB
          <%# The search pattern: the control inside must be
              poetry_input_group_addon (a plain poetry_button double-chromes it). %>
          <%= poetry_button(variant: "default") { "Go" } %>
        ERB

        assert_empty lint(source).reject { |f| f.rule == "requires-any" },
                     "comment prose must produce no helper findings"
      end

      # --- helper arity (the blocks-gate site_nav crash class) ---

      def test_positional_text_on_a_kwargs_only_helper_is_a_helper_arity_error
        finding = first(%(<%= poetry_button "Delete", variant: :destructive %>), "helper-arity")

        assert_equal :error, finding.severity
        assert_match(/options are keywords, content is the block/, finding.message)
      end

      def test_a_declared_positional_arity_allows_up_to_the_limit
        assert_empty rules(%(<%= poetry_chart :bar, data: rows %>)),
                     "poetry_chart declares args 1 - one positional is its real signature"
        finding = first(%(<%= poetry_chart :bar, :extra %>), "helper-arity")

        assert_match(/at most 1 positional argument/, finding.message)
      end

      def test_receivered_calls_own_their_signatures
        assert_empty rules(%(<%= form.poetry_button "Save" %>)),
                     "a form builder's poetry_* methods are not view-helper calls"
      end

      def test_helpers_without_a_declared_arity_stay_unchecked
        assert_empty rules(%(<%= poetry_select "country" %>)),
                     "no helper_args key means unknowable - legacy registries stay lint-identical"
      end

      # --- green: no false positives ---

      def test_a_valid_template_is_clean
        source = <<~ERB
          <%= poetry_button(variant: :destructive, size: :sm, type: "submit", class: "mt-4", data: { turbo: false }) { "Delete" } %>
          <%= poetry_select(name: "country", placeholder: "Pick one") %>
          <button class="bg-primary text-destructive-foreground"
                  data-controller="poetry--core--dialog" data-action="poetry--core--dialog#open">x</button>
        ERB

        assert_empty lint(source), -> { lint(source).join("\n") }
      end

      def test_passthrough_html_attributes_are_not_flagged
        # aria-*, an unknown attr with no close match => intentional passthrough.
        assert_empty rules(%(<%= poetry_button("aria-label": "Save", role: "menuitem") { "S" } %>))
      end

      def test_malformed_ruby_surfaces_as_a_parse_error
        assert_includes rules(%(<%= poetry_button(data-testid: "b") { "x" } %>)), "parse-error"
      end

      # --- unknown component ---

      def test_unknown_component_errors_with_did_you_mean
        finding = first(%(<%= poetry_buton { "x" } %>), "unknown-component")

        assert_equal :error, finding.severity
        assert_equal "poetry_button", finding.suggestion
        assert_equal 1, finding.line
      end

      def test_a_far_off_helper_still_errors_without_a_suggestion
        finding = first(%(<%= poetry_zzzzzzzzzzzzzz { "x" } %>), "unknown-component")

        assert_equal :error, finding.severity
        assert_nil finding.suggestion
      end

      # A mounted engine's route proxy is named after the engine, so an
      # engine called poetry_docs is reached as poetry_docs.root_path: a
      # bare name a method is called on is an object the template holds.
      def test_a_bare_name_a_method_is_called_on_is_not_a_component
        assert_empty lint(%(<%= link_to "Home", poetry_docs.root_path, class: "underline" %>))
        assert_empty lint(%(<%= poetry_button(type: "button") { poetry_docs.item_path(item) } %>))
        assert_empty lint(%(<% paths = { poetry_docs.llms_path => "AI", poetry_docs.mcp_path => "AI" } %>))
      end

      # What stays an error: the name alone, the name given options or a
      # block (a render, whatever is then called on its markup), the name
      # an operator joins, and an unknown helper handed to a held object.
      def test_an_unknown_helper_is_still_an_error_wherever_it_is_a_render
        {
          %(<%= poetry_buton %>) => "poetry_buton",
          %(<%= poetry_buton(variant: :ghost).html_safe %>) => "poetry_buton",
          %(<%= poetry_buton { "x" }.html_safe %>) => "poetry_buton",
          %(<%= poetry_buton + tag.br %>) => "poetry_buton",
          %(<%= poetry_docs.item_path(poetry_buton) %>) => "poetry_buton",
          %(<%= safe_join([poetry_docs.root_path, poetry_docs]) %>) => "poetry_docs"
        }.each do |source, helper|
          assert_equal ["unknown-component: no poetry component #{helper}"],
                       lint(source).map { |finding| "#{finding.rule}: #{finding.message}" }, source
        end
      end

      # A helper the catalog knows is a render with or without arguments,
      # so a method called on its markup does not take it out of the check.
      def test_a_known_helper_a_method_is_called_on_is_still_checked
        findings = lint(%(<%= poetry_avatar.html_safe %>))

        assert_equal ["missing-content-block"], findings.map(&:rule)
        assert_equal "poetry_avatar requires a content block (the initials fallback)", findings.first.message
      end

      # --- unknown option (typo) vs passthrough ---

      def test_a_near_miss_option_is_an_error_with_did_you_mean
        finding = first(%(<%= poetry_button(loding: true) { "x" } %>), "unknown-option")

        # The render raises in development and test - the error tier.
        assert_equal :error, finding.severity
        assert_equal "loading", finding.suggestion
      end

      def test_data_component_is_a_reserved_attribute_in_both_spellings
        finding = first(%(<%= poetry_button("data-component" => "hijack") { "x" } %>), "reserved-attribute")

        assert_equal :error, finding.severity
        assert_match(/data-component is poetry_button's own identity attribute/, finding.message)

        nested = first(%(<%= poetry_button(data: { component: "hijack" }) { "x" } %>), "reserved-attribute")

        assert_match(/data: \{ component: \}/, nested.message)
      end

      def test_identity_is_a_passthrough_keyword
        refute_includes rules(%(<%= poetry_button(identity: "outer") { "x" } %>)), "unknown-option"
      end

      def test_data_slot_is_not_reserved
        refute_includes rules(%(<%= poetry_button(data: { slot: "icon" }) { "x" } %>)), "reserved-attribute"
      end

      def test_an_unrelated_keyword_is_treated_as_passthrough_not_flagged
        refute_includes rules(%(<%= poetry_button(colspan: 2) { "x" } %>)), "unknown-option"
      end

      # The render raises on an inline script in development and test - the error tier.
      def test_an_inline_handler_is_an_error_with_the_stimulus_spelling
        finding = first(%(<%= poetry_button(onclick: "steal()") { "x" } %>), "inline-script")

        assert_equal :error, finding.severity
        assert_equal "onclick: is an inline script - wire the behaviour with a Stimulus action " \
                     "(data: { action: \"click->controller#method\" }), or pass it in trusted_attributes: " \
                     "when the script is the app's own", finding.message
      end

      def test_a_javascript_address_is_an_error_wherever_an_address_is_read
        finding = first(%(<%= poetry_button(href: " JavaScript:steal()") { "x" } %>), "inline-script")

        assert_includes finding.message, "href: is a javascript: address"
        assert_includes rules(%(<%= poetry_button(formaction: "javascript:x") { "x" } %>)), "inline-script"
        refute_includes rules(%(<%= poetry_button(href: "/home", title: "javascript:x") { "x" } %>)), "inline-script"
      end

      def test_a_handler_s_name_declared_as_an_option_or_given_no_string_is_no_script
        catalog = Check::Catalog.new({ "poetry/ui/tracker" => { "options" => [{ "name" => "onboarding" }] } })

        refute_includes Check.lint(%(<%= poetry_tracker(onboarding: "steps") %>), catalog: catalog).map(&:rule),
                        "inline-script"
        refute_includes rules(%(<%= poetry_button(onclick: handler) { "x" } %>)), "inline-script"
      end

      def test_trusted_attributes_is_a_passthrough_keyword_whose_scripts_are_the_app_s
        source = %(<%= poetry_button(trusted_attributes: { onclick: "track()" }) { "x" } %>)

        refute_includes rules(source), "unknown-option"
        refute_includes rules(source), "inline-script"
      end

      # --- unknown variant ---

      def test_unknown_variant_errors_with_the_valid_set_and_a_suggestion
        finding = first(%(<%= poetry_button(variant: :destrctive) { "x" } %>), "unknown-variant")

        assert_equal :error, finding.severity
        assert_equal "destructive", finding.suggestion
        assert_includes finding.message, "default, destructive, outline, ghost"
      end

      def test_a_valid_variant_passes
        refute_includes rules(%(<%= poetry_button(variant: :ghost, size: :lg) { "x" } %>)), "unknown-variant"
      end

      def test_a_dynamic_variant_value_is_left_alone
        refute_includes rules(%(<%= poetry_button(variant: some_variant) { "x" } %>)), "unknown-variant"
      end

      # --- value contracts (the argument-shape crash classes) ---

      def test_a_typed_slot_called_as_a_block_errors_with_the_prop_form
        source = <<~ERB
          <%= poetry_alert(variant: :destructive) do |alert| %>
            <% alert.with_icon do %>
              <%= poetry_icon(name: :"triangle-alert") %>
            <% end %>
          <% end %>
        ERB
        finding = first(source, "missing-option")

        assert_equal :error, finding.severity
        assert_equal 2, finding.line
        assert_includes finding.message, "with_icon(name: ...)"
        assert_includes finding.message, "not a block"
      end

      def test_a_typed_slot_with_props_is_clean
        source = <<~ERB
          <%= poetry_alert do |alert| %>
            <% alert.with_icon(name: :"circle-alert", label: "Careful") %>
            <% alert.with_title { "Heads up" } %>
          <% end %>
        ERB

        assert_empty lint(source), -> { lint(source).join("\n") }
      end

      def test_an_unknown_slot_errors_with_did_you_mean
        source = <<~ERB
          <%= poetry_alert do |alert| %>
            <% alert.with_ttle { "x" } %>
          <% end %>
        ERB
        finding = first(source, "unknown-slot")

        assert_equal :error, finding.severity
        assert_equal "title", finding.suggestion
      end

      def test_a_many_slot_accepts_the_singular_setter
        source = <<~ERB
          <%= poetry_alert do |alert| %>
            <% alert.with_action { "Retry" } %>
          <% end %>
        ERB

        refute_includes rules(source), "unknown-slot"
      end

      def test_unbound_with_calls_are_not_poetrys_to_validate
        refute_includes rules(%(<% form.with_hint { "x" } %>)), "unknown-slot"
      end

      def test_polymorphic_type_setters_and_hand_rolled_conveniences_are_valid
        source = <<~ERB
          <%= poetry_alert do |alert| %>
            <% alert.with_divider %>
            <% alert.with_link("Docs", href: "/docs") %>
          <% end %>
        ERB

        refute_includes rules(source), "unknown-slot"
      end

      def test_a_near_miss_on_a_hand_rolled_convenience_still_suggests
        source = <<~ERB
          <%= poetry_alert do |alert| %>
            <% alert.with_lnk("Docs", href: "/docs") %>
          <% end %>
        ERB
        finding = first(source, "unknown-slot")

        assert_equal "link", finding.suggestion
      end

      def test_an_underscored_icon_name_errors_with_the_kebab_fix
        finding = first(%(<%= poetry_icon(name: :folder_plus) %>), "unknown-icon")

        assert_equal :error, finding.severity
        assert_equal "folder-plus", finding.suggestion
        assert_includes finding.message, "kebab-case"
      end

      def test_an_unknown_kebab_icon_errors_with_a_spellcheck_suggestion
        finding = first(%(<%= poetry_icon(name: :"cirle-alert") %>), "unknown-icon")

        assert_equal "circle-alert", finding.suggestion
      end

      def test_a_nil_icon_name_errors_as_missing
        finding = first(%(<%= poetry_icon(name: nil) %>), "missing-option")

        assert_includes finding.message, "cannot be nil"
      end

      def test_omitting_a_required_option_errors
        finding = first(%(<%= poetry_icon(label: "Plus") %>), "missing-option")

        assert_includes finding.message, "name: is required on poetry_icon"
      end

      def test_a_positional_argument_stands_down_on_required_options
        refute_includes rules(%(<%= poetry_icon("plus", label: "Plus") %>)), "missing-option"
      end

      def test_a_splatted_call_stands_down_on_required_options
        refute_includes rules(%(<%= poetry_icon(**icon_attrs) %>)), "missing-option"
      end

      def test_a_dynamic_icon_name_is_left_alone
        refute_includes rules(%(<%= poetry_icon(name: item.icon) %>)), "unknown-icon"
      end

      def test_without_a_known_icon_set_the_shape_still_checks
        catalog = Check::Catalog.new({ "poetry/ui/icon" => ICON_ENTRY })

        assert_includes Check.lint(%(<%= poetry_icon(name: :folder_plus) %>), catalog: catalog).map(&:rule),
                        "unknown-icon"
        refute_includes Check.lint(%(<%= poetry_icon(name: :"any-kebab-name") %>), catalog: catalog).map(&:rule),
                        "unknown-icon"
      end

      def test_a_named_library_checks_the_name_against_that_set
        entry = { "options" => ICON_ENTRY["options"] + [{ "name" => "library", "type" => "symbol" }] }
        catalog = Check::Catalog.new({ "poetry/ui/icon" => entry }, icon_names: %w[circle-alert],
                                                                    icon_libraries: { lucide: %w[circle-alert],
                                                                                      tabler: %w[brand-github] })
        lint = ->(source) { Check.lint(source, catalog: catalog) }

        assert_empty lint.call(%(<%= poetry_icon(name: :"brand-github", library: :tabler) %>))
        assert_equal ["unknown-icon"], lint.call(%(<%= poetry_icon(name: :"brand-github") %>)).map(&:rule)

        missing = lint.call(%(<%= poetry_icon(name: :"brand-githb", library: :tabler) %>)).first

        assert_equal "brand-github", missing.suggestion
        assert_includes missing.message, "the tabler icon set"

        unknown = lint.call(%(<%= poetry_icon(name: :home, library: :tabeler) %>)).first

        assert_equal "unknown-icon-library", unknown.rule
        assert_equal "tabler", unknown.suggestion
      end

      def test_a_reversed_compound_icon_gets_the_rename_suggestion
        # Lucide v1 swapped modifier and noun (alert-circle -> circle-alert);
        # edit distance never bridges the reversal.
        finding = first(%(<%= poetry_icon(name: :"alert-circle") %>), "unknown-icon")

        assert_equal "circle-alert", finding.suggestion
      end

      # --- the declaration tier (icon names living in app Ruby) ---

      def declaration_findings(ruby)
        Check::IconDeclarations.new(CATALOG).lint(ruby)
      end

      def test_an_unknown_name_in_an_icon_keyed_pair_warns_with_a_suggestion
        finding = declaration_findings(%(FLASH = { success: { icon: "cirle-alert" } })).first

        assert_equal "icon-declaration", finding.rule
        assert_equal :warning, finding.severity
        assert_equal "circle-alert", finding.suggestion
        assert_includes finding.message, "icon"
      end

      def test_a_style_variant_axis_named_icon_is_a_size_not_an_icon
        style = <<~STYLE
          class Style < Poetry::Core::Style
            variant :size, { default: "h-9 px-4", icon: "size-9", "icon-sm": "size-8" }
          end
        STYLE

        assert_empty declaration_findings(style)
        assert_equal ["icon-declaration"], declaration_findings(%(ACTIONS = [{ icon: "size-9" }])).map(&:rule)
        assert_equal ["icon-declaration"], declaration_findings(%(record.variant(icon: "cirle-alert"))).map(&:rule),
                     "a variant call on a receiver is the app's own, not a style's axis"
      end

      def test_a_reversed_compound_declaration_gets_the_rename_suggestion
        finding = declaration_findings(%(icon_for(icon: :"alert-circle"))).first

        assert_equal "circle-alert", finding.suggestion
      end

      def test_a_frozen_icon_constant_hash_harvests_its_values
        findings = declaration_findings(<<~RUBY)
          STATUS_ICONS = { ok: :"circle-alert", bad: :"triangl-alert" }.freeze
        RUBY

        assert_equal 1, findings.length
        assert_includes findings.first.message, "triangl-alert"
        assert_equal "triangle-alert", findings.first.suggestion
      end

      def test_an_icon_name_array_constant_harvests_each_element
        findings = declaration_findings(%(ICON_NAMES = %w[circle-alert cirle-alert]))

        assert_equal 1, findings.length
        assert_equal "circle-alert", findings.first.suggestion
      end

      def test_a_snake_case_declaration_of_a_real_icon_warns_with_the_kebab_fix
        finding = declaration_findings(%(tile = { icon: :circle_alert })).first

        assert_equal "circle-alert", finding.suggestion
        assert_includes finding.message, "kebab-case"
      end

      RETIRING = Check::Catalog.new(
        { "demo/pill" => { "class_name" => "Demo::Pill::Component", "helper" => "demo_pill", "styles" => [],
                           "slots" => [],
                           "options" => [
                             { "name" => "variant", "type" => "symbol" },
                             { "name" => "kind", "type" => "symbol",
                               "deprecated" => { "use" => "variant", "since" => "0.2.0" } },
                             { "name" => "glyph", "type" => "symbol",
                               "deprecated" => { "note" => "use the icon slot" } }
                           ] } }
      )

      def test_a_run_is_an_event_that_counts_what_it_found
        events = []
        subscriber = ActiveSupport::Notifications.subscribe("check.poetry") { |event| events << event.payload }
        Dir.mktmpdir do |dir|
          path = File.join(dir, "show.html.erb")
          File.write(path, %(<%= demo_pill(kind: :soft) %>\n<%= demo_pill(variant: :soft) %>\n))
          Check::Runner.new(RETIRING).run([path])
        end

        assert_equal [{ files: 1, errors: 0, warnings: 1 }], events
      ensure
        ActiveSupport::Notifications.unsubscribe(subscriber)
      end

      def test_a_deprecated_option_warns_with_the_option_to_write_instead
        finding = Check.lint(%(<%= demo_pill(kind: :soft) %>), catalog: RETIRING).sole

        assert_equal %w[deprecated-option warning], [finding.rule, finding.severity.to_s]
        assert_equal "kind: is deprecated on demo_pill since 0.2.0 - use variant:", finding.message
        assert_equal %w[variant kind], [finding.suggestion, finding.subject]
        refute finding.to_h.key?(:subject), "the subject is for the rename, not for the report"
      end

      def test_a_deprecation_with_no_replacement_warns_with_its_note_and_the_current_option_is_quiet
        finding = Check.lint(%(<%= demo_pill(glyph: :star) %>), catalog: RETIRING).sole

        assert_equal "glyph: is deprecated on demo_pill - use the icon slot", finding.message
        assert_nil finding.suggestion
        assert_empty Check.lint(%(<%= demo_pill(variant: :soft) %>), catalog: RETIRING)
      end

      def test_the_warnings_that_carry_a_rename_fix_the_template_they_point_at
        Dir.mktmpdir do |dir|
          path = File.join(dir, "show.html.erb")
          File.write(path, %(<%= demo_pill(kind: :soft) %>\n<%= demo_pill(glyph: :star) %>\n))
          findings = Check::Runner.new(RETIRING).run([path])
          changes = Check::Renames.new(findings).apply

          assert_equal [true], changes.map(&:applied), "the renamed option is rewritten; a note is left to a person"
          assert_equal %(<%= demo_pill(variant: :soft) %>\n<%= demo_pill(glyph: :star) %>\n), File.read(path)
          assert_equal ["deprecated-option"], Check::Runner.new(RETIRING).run([path]).map(&:rule)
        end
      end

      ICONS = Check::Catalog.new(
        { "poetry/ui/icon" => ICON_ENTRY }, icon_names: %w[trash layout-dashboard plug],
                                            icon_aliases: { "trash-2" => "trash" },
                                            icon_finder: Icons::Finder.new(
                                              names: %w[trash layout-dashboard plug],
                                              tags: { "layout-dashboard" => %w[dashboard] }, hint: "No brands here"
                                            )
      )

      def test_an_unknown_icon_nothing_is_close_to_says_what_is_filed_under_it_or_what_the_set_lacks
        filed = Check.lint(%(<%= poetry_icon(name: :dashboard) %>), catalog: ICONS).sole
        brand = Check.lint(%(<%= poetry_icon(name: :github) %>), catalog: ICONS).sole
        typo = Check.lint(%(<%= poetry_icon(name: :trsh) %>), catalog: ICONS).sole

        assert_equal "name: \"dashboard\" is not in the icon set - try :\"layout-dashboard\"", filed.message
        assert_equal "name: \"github\" is not in the icon set - No brands here", brand.message
        assert_equal ["name: \"trsh\" is not in the icon set", "trash"], [typo.message, typo.suggestion]
      end

      def test_icon_names_in_a_templates_own_data_are_read_as_a_ruby_files_are
        Dir.mktmpdir do |dir|
          path = File.join(dir, "integrations.html.erb")
          File.write(path, <<~ERB)
            <% services = [
                 { name: "GitHub", icon: :github },
                 { name: "Bin", icon: :"trash-2" },
                 { name: "Plug", icon: :plug }
               ] %>
            <% services.each do |service| %>
              <%= poetry_icon(name: service[:icon]) %>
            <% end %>
            <%= poetry_icon(name: :github) %>
          ERB
          found = Check::Runner.new(ICONS).run([path])
          findings = found.select { |finding| finding.rule.include?("icon") }.sort_by(&:line)

          assert_equal([["icon-declaration", 2], ["renamed-icon", 3], ["unknown-icon", 9]],
                       findings.map { |finding| [finding.rule, finding.line] })
          assert_includes findings.first.message, "icon: \"github\" looks like an icon name but is not in the icon set"
          assert_includes findings.first.message, "No brands here"
          assert_equal [true], Check::Renames.new(findings).apply.map(&:applied)
          assert_includes File.read(path), %({ name: "Bin", icon: :trash })
        end
      end

      def test_template_data_is_read_through_block_helpers_and_uncompilable_ruby_is_an_error
        Dir.mktmpdir do |dir|
          path = File.join(dir, "team.html.erb")
          File.write(path, <<~ERB)
            <% Member = Struct.new(:name, :icon) %>
            <% members = [{ name: "Ada", icon: :github }] %>
            <%= content_tag(:ul) do %>
              <% members.each do |member| %>
                <li><%= poetry_icon(name: member[:icon]) %></li>
              <% end %>
            <% end %>
          ERB
          findings = Check::Runner.new(ICONS).run([path]).select { |finding| finding.rule.match?(/icon|parse/) }

          assert_equal([["parse-error", 1, :error], ["icon-declaration", 2, :warning]],
                       findings.sort_by(&:line).map { |finding| [finding.rule, finding.line, finding.severity] })
          refused = findings.find { |finding| finding.rule == "parse-error" }

          assert_includes refused.message, "dynamic constant assignment"
        end
      end

      def test_a_name_a_helper_call_already_answered_for_is_not_reported_twice
        Dir.mktmpdir do |dir|
          path = File.join(dir, "one.html.erb")
          File.write(path, %(<%= render Thing.new(icon: :github) %>\n) +
                           %(<%= poetry_icon(name: :github, data: { icon: :github }) %>\n))
          findings = Check::Runner.new(ICONS).run([path]).sort_by(&:line)

          assert_equal([["icon-declaration", 1], ["unknown-icon", 2]],
                       findings.map { |finding| [finding.rule, finding.line] })
        end
      end

      def test_a_required_option_written_empty_is_missing
        catalog = Check::Catalog.new({ "poetry/ui/icon" => ICON_ENTRY }, icon_names: %w[trash])
        empty = Check.lint(%(<%= poetry_icon(name: "") %>), catalog: catalog).sole

        assert_equal %w[missing-option error], [empty.rule, empty.severity.to_s]
        assert_equal "name: is required on poetry_icon and cannot be empty", empty.message
        assert_empty Check.lint(%(<%= poetry_icon(name: :trash, label: "") %>), catalog: catalog),
                     "an option that is not required may be empty"
      end

      # A card and an accordion as the registry describes them: a title
      # slot and an option that sets the heading it is drawn as.
      HEADING_CATALOG = Check::Catalog.new(
        {
          "poetry/ui/card" => {
            "slots" => [{ "name" => "title" }],
            "options" => [{ "name" => "title_tag", "type" => "symbol", "default" => "h3" }]
          },
          "poetry/ui/accordion" => {
            "slots" => [{ "name" => "item" }],
            "options" => [{ "name" => "heading_level", "type" => "symbol", "default" => "h3" }]
          },
          "poetry/ui/badge" => {}
        }
      )

      def test_a_component_title_left_at_its_default_level_under_the_page_title_skips_a_level
        found = Check.lint(<<~ERB, catalog: HEADING_CATALOG)
          <h1>Billing</h1>
          <%= poetry_card do |card| %>
            <% card.with_title { "Plan" } %>
          <% end %>
          <%= poetry_card do |card| %>
            <% card.with_title { "Usage" } %>
          <% end %>
          <%= poetry_accordion do |accordion| %>
            <% accordion.with_item(value: "a", title: "Can I change plans?") { "Yes." } %>
          <% end %>
        ERB

        assert_equal [["heading-skip", :warning, 2], ["heading-skip", :warning, 5], ["heading-skip", :warning, 8]],
                     found.map { |finding|
                       [finding.rule, finding.severity, finding.line]
                     }, "each one, so siblings are fixed together"
        assert_equal "poetry_card draws its title as an h3 unless title_tag: says otherwise, and the heading above " \
                     "it is an h1 - pass title_tag: :h2 so the outline does not skip a level", found.first.message
        assert_includes found.last.message, "poetry_accordion draws each item's heading as an h3 unless heading_level:"
      end

      def test_a_heading_the_author_chose_or_a_fragment_with_none_is_left_alone
        chosen = <<~ERB
          <h1>Billing</h1>
          <%= poetry_card(title_tag: :h2) do |card| %>
            <% card.with_title { "Plan" } %>
          <% end %>
          <%= poetry_card do |card| %>
            <% card.with_title { "Usage this month" } %>
          <% end %>
          <%= poetry_card(title_tag: level) do |card| %>
            <% card.with_title { "Computed" } %>
          <% end %>
        ERB
        fragment = %(<%= poetry_card do |card| %>\n  <% card.with_title { "Plan" } %>\n<% end %>\n)
        untitled = %(<h1>Billing</h1>\n<%= poetry_card do |card| %>\n  <p>No title, no heading.</p>\n<% end %>\n)

        [chosen, fragment, untitled].each do |source|
          assert_empty(Check.lint(source, catalog: HEADING_CATALOG).select { |finding| finding.rule == "heading-skip" })
        end
      end

      def test_a_heading_the_author_wrote_that_skips_a_level_is_reported_and_a_step_down_is_not
        found = Check.lint(<<~ERB, catalog: HEADING_CATALOG)
          <h1>Welcome</h1>
          <h3>Connect a repository</h3>
          <h3>Invite your team</h3>
          <h2>Later</h2>
          <h3>Create a project</h3>
          <%= poetry_card(title_tag: :h5) do |card| %>
            <% card.with_title { "Details" } %>
          <% end %>
        ERB

        assert_equal [["heading-skip", :warning, 2], ["heading-skip", :warning, 6]],
                     found.map { |finding| [finding.rule, finding.severity, finding.line] },
                     "the second h3 sits beside the first, and h2 then h3 is one step"
        assert_equal "this h3 follows an h1 - heading levels go one step at a time: make it an h2 (how large a " \
                     "heading looks is its classes, not its level)", found.first.message
        assert_includes found.last.message, "poetry_card's title_tag: :h5 follows an h3"
        assert_empty Check.lint("<h3>A fragment's own heading</h3>\n<h4>Under it</h4>\n", catalog: HEADING_CATALOG)
      end

      # A dialog as the registry describes it: its trigger slot renders a Button.
      TRIGGER_CATALOG = Check::Catalog.new(
        {
          "poetry/ui/dialog" => { "slots" => [{ "name" => "trigger", "component" => "poetry/ui/button" },
                                              { "name" => "title" }] },
          "poetry/ui/button" => {},
          "poetry/ui/badge" => {}
        }
      )

      def test_a_control_inside_a_trigger_that_is_already_a_button_is_an_error_in_every_way_it_is_written
        across_tags = <<~ERB
          <%= poetry_dialog do |dialog| %>
            <% dialog.with_trigger do %>
              <%= poetry_button { "Settings" } %>
            <% end %>
          <% end %>
        ERB
        one_tag = <<~ERB
          <%= poetry_dialog do |dialog| %>
            <% dialog.with_trigger { poetry_button { "Settings" } } %>
          <% end %>
        ERB
        element = <<~ERB
          <%= poetry_dialog do |dialog| %>
            <% dialog.with_trigger do %>
              <button type="button">Settings</button>
            <% end %>
          <% end %>
        ERB

        { across_tags => 3, one_tag => 2, element => 3 }.each do |source, line|
          finding = Check.lint(source, catalog: TRIGGER_CATALOG).find { |found| found.rule == "nested-control" }

          assert_equal [:error, line], [finding&.severity, finding&.line], source
        end
        message = Check.lint(across_tags, catalog: TRIGGER_CATALOG).find do |found|
          found.rule == "nested-control"
        end.message

        assert_includes message, "poetry_dialog's with_trigger already renders a Button, so the poetry_button inside it"
        assert_includes message, %(with_trigger(variant: :outline) { "Open" })
      end

      def test_a_label_a_composed_trigger_and_a_control_in_another_slot_are_left_alone
        fine = <<~ERB
          <%= poetry_dialog do |dialog| %>
            <% dialog.with_trigger(variant: :outline) { "Settings" } %>
            <% dialog.with_trigger do %>
              <%= poetry_badge { "3" } %> Settings
            <% end %>
            <% dialog.with_trigger(compose: true) do |wiring| %>
              <%= poetry_button(**wiring) { "Settings" } %>
            <% end %>
            <% dialog.with_title do %>
              <%= poetry_button { "Not a trigger" } %>
            <% end %>
          <% end %>
          <%= poetry_button { "Outside any slot" } %>
        ERB

        assert_empty(Check.lint(fine, catalog: TRIGGER_CATALOG).select { |found| found.rule == "nested-control" })
      end

      def test_an_entity_or_a_tag_in_a_blocks_string_is_reported_with_what_to_write
        found = Check.lint(<<~ERB, catalog: HEADING_CATALOG)
          <%= poetry_card do |card| %>
            <% card.with_title { "We couldn&rsquo;t find anyone" } %>
            <%= poetry_badge { "New <mark>deployment</mark>" } %>
            <%= poetry_badge { "Costs &#8364;\#{amount}" } %>
          <% end %>
        ERB

        assert_equal([["escaped-markup", :error, 2], ["escaped-markup", :error, 3], ["escaped-markup", :error, 4]],
                     found.map { |finding| [finding.rule, finding.severity, finding.line] })
        assert_equal "&rsquo; will show as text: a block's string is escaped - write the character itself (’)",
                     found.first.message
        assert_includes found[1].message, "<mark> will show as text"
        assert_includes found[1].message, "write the markup in the template"
      end

      def test_text_that_only_looks_like_markup_and_text_made_safe_are_left_alone
        clean = <<~ERB
          <%= poetry_badge { "R&D < 3 > 2" } %>
          <%= poetry_badge { "Tom & Jerry" } %>
          <%= poetry_badge { "New <mark>deployment</mark>".html_safe } %>
          <%= poetry_badge { raw("We couldn&rsquo;t") } %>
          <%= poetry_badge do %>We couldn&rsquo;t find <mark>anyone</mark><% end %>
          <% caption = "Not a helper's block: &rsquo;" %>
        ERB

        assert_empty Check.lint(clean, catalog: HEADING_CATALOG)
      end

      def test_a_renamed_icon_warns_with_its_current_name
        catalog = Check::Catalog.new({ "poetry/ui/icon" => ICON_ENTRY }, icon_names: %w[trash],
                                                                         icon_aliases: { "trash-2" => "trash" })
        call = Check.lint(%(<%= poetry_icon(name: :"trash-2") %>), catalog: catalog).first
        declared = Check::IconDeclarations.new(catalog).lint(%(ACTION_ICONS = { delete: :"trash-2" }.freeze)).first

        [call, declared].each do |finding|
          assert_equal "renamed-icon", finding.rule
          assert_equal :warning, finding.severity
          assert_equal "trash", finding.suggestion
          assert_includes finding.message, "renamed :trash"
        end
        assert_empty Check.lint(%(<%= poetry_icon(name: :trash) %>), catalog: catalog)
      end

      def test_valid_declarations_and_non_name_values_stay_silent
        assert_empty declaration_findings(<<~RUBY)
          FLASH_ICONS = { success: :"circle-alert", notice: :"triangle-alert" }.freeze
          legacy = { icon: "fa fa-home" }
          layout(icon_position: :left)
        RUBY
      end

      def test_declarations_stand_down_without_a_known_icon_set
        catalog = Check::Catalog.new({ "poetry/ui/icon" => ICON_ENTRY })

        assert_empty Check::IconDeclarations.new(catalog).lint(%(ICON = :"not-a-real-icon"))
      end

      def test_unparseable_ruby_is_not_a_declaration_finding
        assert_empty declaration_findings("def broken(; end")
      end

      def test_the_runner_routes_ruby_to_the_declaration_tier_and_erb_to_the_linter
        Dir.mktmpdir("check-declarations") do |dir|
          ruby = File.join(dir, "flash_helper.rb")
          erb = File.join(dir, "show.html.erb")
          File.write(ruby, %(ICONS = { bad: :"cirle-alert" }))
          File.write(erb, %(<%= poetry_icon(name: :"cirle-alert") %>))

          findings = Check::Runner.new(CATALOG).run([ruby, erb])

          assert_equal %w[icon-declaration unknown-icon], findings.map(&:rule)
          assert_equal [ruby, erb], findings.map(&:file)
        end
      end

      # --- composition contracts (the block-seam crash classes) ---

      def test_a_composed_slot_block_param_is_not_yieldless
        composed = <<~ERB
          <%= poetry_carousel(label: "x") do |carousel| %>
            <% carousel.with_item(compose: true) do |wiring| %><span <%= wiring %>>x</span><% end %>
          <% end %>
        ERB

        refute_includes rules(composed), "yieldless-block", "compose: true yields the wiring by contract"
        plain = composed.sub("(compose: true)", "")

        assert_includes rules(plain), "yieldless-block", "without compose the setter yields nothing"
        assert_includes rules(composed.sub("compose: true", "compose: false")), "yieldless-block"
      end

      def test_the_app_s_own_prefixed_helper_method_is_a_valid_name_with_its_own_contract
        source = %(<%= poetry_pagy_nav(@pagy, edges: :icons) do |nav| %>x<% end %>)

        assert_includes rules(source), "unknown-component", "unknown to every registry"
        catalog = Check::Catalog.new(CATALOG.instance_variable_get(:@components), host_helpers: ["poetry_pagy_nav"])
        findings = Check.lint(source, catalog: catalog)

        assert_empty findings.map(&:rule) & %w[unknown-component yieldless-block helper-arity],
                     "a host helper method is valid by name; its options and block are its own"
        assert catalog.host_helper?("poetry_pagy_nav")
        shadowing = Check::Catalog.new({ "poetry/ui/button" => {} }, host_helpers: ["poetry_button"])

        refute shadowing.host_helper?("poetry_button"),
               "a registry entry of the same name keeps the registry's contract"
      end

      def test_a_declared_yielding_dispatcher_block_param_is_not_yieldless
        refute_includes rules(%(<%= poetry_chart :line, data: rows do |chart| %>x<% end %>)),
                        "yieldless-block",
                        "a helpers-section yields declaration exempts the dispatcher"
      end

      def test_a_wrapper_block_param_errors_as_yieldless
        finding = first(%(<%= poetry_sidebar_group do |group| %>x<% end %>), "yieldless-block")

        assert_equal :error, finding.severity
        assert_includes finding.message, "poetry_sidebar_group yields nothing"
      end

      def test_a_wrapper_plain_block_is_fine
        refute_includes rules(%(<%= poetry_sidebar_group do %>x<% end %>)), "yieldless-block"
        refute_includes rules(%(<%= poetry_input_group_addon { "@" } %>)), "yieldless-block"
      end

      def test_a_component_block_param_is_not_yieldless
        refute_includes rules(%(<%= poetry_alert do |alert| %>x<% end %>)), "yieldless-block"
      end

      # --- the tier gaps: setter block seams, setter keywords, required content ---

      def test_a_block_param_on_a_yieldless_setter_errors
        source = <<~ERB
          <%= poetry_carousel(label: "Art") do |carousel| %>
            <% carousel.with_item do |item| %>
              <% item.with_leading { "x" } %>
            <% end %>
          <% end %>
        ERB
        finding = first(source, "yieldless-block")

        assert_equal :error, finding.severity
        assert_includes finding.message, "with_item yields nothing to its block"
        assert_includes finding.message, "the param will be nil"
      end

      def test_a_plain_block_on_a_yieldless_setter_is_fine
        source = %(<%= poetry_carousel(label: "Art") do |carousel| %><% carousel.with_item { "x" } %><% end %>)

        refute_includes rules(source), "yieldless-block"
      end

      def test_a_builder_setter_block_param_is_not_yieldless
        source = %(<%= poetry_menubar do |menubar| %><% menubar.with_menu do |menu| %>x<% end %><% end %>)

        refute_includes rules(source), "yieldless-block"
      end

      def test_an_unknown_keyword_on_a_closed_setter_errors_with_did_you_mean
        source = %(<%= poetry_carousel(label: "Art") do |carousel| %>
          <% carousel.with_item(class: "basis-full") { "x" } %>
        <% end %>)
        finding = first(source, "slot-keyword")

        assert_equal :error, finding.severity
        assert_includes finding.message, "with_item does not take class:"
        assert_includes finding.message, "takes classes:"
        assert_equal "classes", finding.suggestion
      end

      def test_a_declared_keyword_on_a_closed_setter_passes
        source = %(<%= poetry_carousel(label: "Art") do |carousel| %>
          <% carousel.with_item(classes: "basis-full") { "x" } %>
        <% end %>)

        refute_includes rules(source), "slot-keyword"
      end

      def test_setters_without_a_keyword_contract_stay_unchecked
        source = %(<%= poetry_alert do |alert| %><% alert.with_actions(anything: "goes") { "x" } %><% end %>)

        refute_includes rules(source), "slot-keyword"
      end

      def test_a_blockless_call_on_a_requires_content_component_errors
        finding = first(%(<%= poetry_avatar(src: "x.png", label: "Nadia") %>), "missing-content-block")

        assert_equal :error, finding.severity
        assert_equal "poetry_avatar requires a content block (the initials fallback)", finding.message
      end

      def test_a_block_satisfies_requires_content
        refute_includes rules(%(<%= poetry_avatar(label: "Nadia") do %>NA<% end %>)), "missing-content-block"
      end

      def test_chained_with_content_satisfies_requires_content
        refute_includes rules(%(<%= poetry_avatar(label: "Nadia").with_content("NA") %>)),
                        "missing-content-block"
      end

      def test_positional_arguments_stand_down_requires_content
        refute_includes rules(%(<%= poetry_avatar("NA") %>)), "missing-content-block"
      end

      def test_a_setter_that_requires_content_errors_without_a_block
        source = %(<%= poetry_carousel(label: "Art") do |carousel| %><% carousel.with_item(classes: "b") %><% end %>)
        finding = first(source, "missing-content-block")

        assert_equal "with_item requires a content block (the slide)", finding.message
      end

      def test_a_typed_slot_rendering_a_requires_content_component_errors_without_a_block
        source = %(<%= poetry_alert do |alert| %><% alert.with_badge(variant: :success) %><% end %>)
        finding = first(source, "missing-content-block")

        assert_includes finding.message, "with_badge renders poetry_badge"
        assert_includes finding.message, "the visible status text"
        refute_includes rules(%(<%= poetry_alert do |alert| %><% alert.with_badge { "Active" } %><% end %>)),
                        "missing-content-block"
      end

      # --- the any-of contract tier (the empty-render crash classes) ---

      def test_a_button_satisfying_no_alternative_errors
        finding = first(%(<%= poetry_button(variant: :destructive, label: "Delete account") %>),
                        "requires-any")

        assert_equal :error, finding.severity
        assert_equal "poetry_button requires one of a content block / with_leading / " \
                     "with_trailing / loading: (nothing visible renders without one)", finding.message
      end

      def test_any_alternative_satisfies_the_button_contract
        assert_empty rules(%(<%= poetry_button(variant: :outline) { "Save" } %>))
        refute_includes rules(%(<%= poetry_button(loading: true) %>)), "requires-any"
        refute_includes rules(%(<%= poetry_button(loading: false) %>)), "requires-any",
                        "presence counts statically - a literal-false loading is the runtime's to catch"
        refute_includes rules(%(<%= poetry_button do |button| %>x<% end %>)), "requires-any",
                        "a block param may feed with_leading inside - the block stands the rule down"
      end

      def test_an_options_only_group_is_not_satisfied_by_a_block
        source = %(<%= poetry_command do |command| %><% end %>)
        finding = first(source, "requires-any")

        assert_includes finding.message, "poetry_command requires one of id: / aria-label: / " \
                                         "aria-labelledby: / aria: (the input's accessible name)"
        refute_includes rules(%(<%= poetry_command("aria-label": "Commands") do |c| %><% end %>)),
                        "requires-any"
        refute_includes rules(%(<%= poetry_command(id: "palette") do |c| %><% end %>)), "requires-any"
        refute_includes rules(%(<%= poetry_command(aria: { label: "Commands" }) do |c| %><% end %>)),
                        "requires-any"
      end

      def test_requires_any_stand_downs
        refute_includes rules(%(<%= form.poetry_button %>)), "requires-any"
        refute_includes rules(%(<%= poetry_button(**options) %>)), "requires-any"
        refute_includes rules(%(<%= poetry_button "Save" %>)), "requires-any",
                        "positionals are an unknowable content path (helper-arity owns that call)"
      end

      def test_a_typed_slot_rendering_an_any_of_component_errors_without_content
        source = %(<%= poetry_alert do |alert| %><% alert.with_confirm(label: "Retry") %><% end %>)
        finding = first(source, "requires-any")

        assert_includes finding.message, "with_confirm renders poetry_button"
        assert_includes finding.message, "one of a content block / loading:"
        refute_includes finding.message, "with_leading",
                        "sub-slot alternatives are unreachable through a slot call"
        refute_includes rules(%(<%= poetry_alert do |alert| %><% alert.with_confirm { "Retry" } %><% end %>)),
                        "requires-any"
        refute_includes rules(%(<%= poetry_alert do |alert| %><% alert.with_confirm(loading: true) %><% end %>)),
                        "requires-any"
      end

      def test_a_typed_slot_call_with_a_splat_stands_down
        source = %(<%= poetry_alert do |alert| %><% alert.with_confirm(**options) %><% end %>)

        refute_includes rules(source), "requires-any", "a splat may carry any of the keys"
        refute_includes rules(source), "missing-option"
      end

      def test_a_typed_slot_names_the_whole_group_when_only_sub_slots_satisfy_it
        source = %(<%= poetry_toolbar do |bar| %><% bar.with_shortcut { "K" } %><% end %>)
        finding = first(source, "requires-any")

        assert_includes finding.message, "with_shortcut renders poetry_kbd"
        assert_includes finding.message, "one of with_key (a key)"
      end

      # --- the required-slot tier (the menu crash class - required slots the contract kept silent) ---

      def test_a_bound_block_that_never_sets_a_required_slot_errors
        source = <<~ERB
          <%= poetry_menubar do |menubar| %>
            <% menubar.with_menu do |menu| %>
              <% menu.with_item { "New Tab" } %>
            <% end %>
          <% end %>
        ERB
        finding = first(source, "missing-slot")

        assert_equal :error, finding.severity
        assert_equal "with_menu requires with_trigger (the top-level menu button)", finding.message
      end

      def test_a_component_block_that_never_opens_the_required_collection_errors
        source = %(<%= poetry_menubar do |menubar| %>static<% end %>)
        finding = first(source, "missing-slot")

        assert_equal "poetry_menubar requires with_menu (at least one menu)", finding.message
      end

      def test_any_type_of_a_polymorphic_slot_satisfies_the_requirement
        source = <<~ERB
          <%= poetry_menubar do |menubar| %>
            <% menubar.with_menu do |menu| %>
              <% menu.with_trigger { "File" } %>
              <% menu.with_checkbox_item { "Show sidebar" } %>
            <% end %>
          <% end %>
        ERB

        refute_includes rules(source), "missing-slot"
      end

      def test_a_satisfied_requirement_across_erb_chunks_is_clean
        source = <<~ERB
          <%= poetry_menubar do |menubar| %>
            <% menubar.with_menu do |menu| %>
              <div class="px-2">
                <% menu.with_trigger { "File" } %>
              </div>
              <% menu.with_item { "New" } %>
            <% end %>
          <% end %>
        ERB

        refute_includes rules(source), "missing-slot"
      end

      def test_a_blockless_call_on_a_required_slot_component_errors
        finding = first(%(<%= poetry_menubar %>), "missing-slot")

        assert_includes finding.message, "poetry_menubar requires with_menu (at least one menu)"
        assert_includes finding.message, "open a block"
      end

      def test_blockless_stand_downs_for_required_slots
        assert_empty rules(%(<%= poetry_menubar(menu: prebuilt) %>)),
                     "a same-named keyword may carry the requirement invisibly"
        assert_empty rules(%(<%= poetry_menubar("File") %>)),
                     "positional arguments are an unknowable content path"
        assert_empty rules(%(<%= poetry_menubar(**options) %>)),
                     "a splat may set anything statically invisible"
        assert_empty rules(%(<%= form.poetry_menubar %>)),
                     "a receiver'd call owns its own contract"
      end

      def test_an_escaped_block_param_stands_down_the_accounting
        source = <<~ERB
          <%= poetry_menubar do |menubar| %>
            <%= render "shared/menus", bar: menubar %>
          <% end %>
        ERB

        refute_includes rules(source), "missing-slot"
      end

      def test_rebinding_a_param_name_accounts_each_instance_separately
        source = <<~ERB
          <%= poetry_menubar do |bar| %>
            <% bar.with_menu do |menu| %>
              <% menu.with_item { "Orphan" } %>
            <% end %>
          <% end %>
          <%= poetry_menubar do |bar| %>
            <% bar.with_menu do |menu| %>
              <% menu.with_trigger { "File" } %>
              <% menu.with_item { "New" } %>
            <% end %>
          <% end %>
        ERB
        findings = lint(source).select { |finding| finding.rule == "missing-slot" }

        assert_equal 1, findings.size, -> { findings.join("\n") }
        assert_equal 2, findings.first.line
      end

      def test_a_type_symbol_passed_positionally_suggests_the_sibling_setter
        source = <<~ERB
          <%= poetry_menubar do |menubar| %>
            <% menubar.with_menu do |menu| %>
              <% menu.with_item(:separator) %>
            <% end %>
          <% end %>
        ERB
        finding = first(source, "slot-arity")

        assert_equal :error, finding.severity
        assert_equal "with_separator", finding.suggestion
        assert_includes finding.message, "keyword options only"
      end

      def test_the_type_as_argument_convention_is_named_in_the_message
        source = <<~ERB
          <%= poetry_menubar do |menubar| %>
            <% menubar.with_menu do |menu| %>
              <% menu.with_item(:item, shortcut: "⌘T") { "New Tab" } %>
            <% end %>
          <% end %>
        ERB
        finding = first(source, "slot-arity")

        assert_nil finding.suggestion
        assert_includes finding.message, "the type is the setter"
        assert_includes finding.message, "with_separator"
      end

      def test_nested_builder_slots_validate_through_the_binding
        source = <<~ERB
          <%= poetry_menubar do |menubar| %>
            <% menubar.with_menu do |menu| %>
              <% menu.with_itm { "x" } %>
            <% end %>
          <% end %>
        ERB
        finding = first(source, "unknown-slot")

        assert_includes finding.message, "with_menu has no slot itm"
        assert_equal "item", finding.suggestion
      end

      def test_kwargs_only_setters_stay_clean_within_the_builder
        source = <<~ERB
          <%= poetry_menubar do |menubar| %>
            <% menubar.with_menu do |menu| %>
              <% menu.with_trigger { "File" } %>
              <% menu.with_item(shortcut: "⌘T") { "New Tab" } %>
              <% menu.with_separator %>
            <% end %>
          <% end %>
        ERB

        assert_empty lint(source), -> { lint(source).join("\n") }
      end

      def test_a_positional_within_declared_arity_passes_and_excess_errors
        clean = <<~ERB
          <%= poetry_alert do |alert| %>
            <% alert.with_row("only") %>
          <% end %>
        ERB
        over = <<~ERB
          <%= poetry_alert do |alert| %>
            <% alert.with_row("one", "two") %>
          <% end %>
        ERB

        refute_includes rules(clean), "slot-arity"
        assert_includes first(over, "slot-arity").message, "at most 1 positional argument"
      end

      def test_a_splatted_setter_call_stands_down_on_arity
        source = <<~ERB
          <%= poetry_alert do |alert| %>
            <% alert.with_divider(*args) %>
          <% end %>
        ERB

        refute_includes rules(source), "slot-arity"
      end

      def test_a_wrapper_helper_enum_violation_errors_with_the_valid_set
        finding = first(%(<%= poetry_input_group_addon(align: :leading) { "@" } %>), "unknown-variant")

        assert_equal :error, finding.severity
        assert_includes finding.message, "poetry_input_group_addon"
        assert_includes finding.message, "inline-start"
      end

      def test_a_wrapper_helper_with_a_valid_enum_is_clean
        assert_empty rules(%(<%= poetry_input_group_addon(align: :"inline-end") { "@" } %>))
      end

      # --- Stimulus wiring (real manifest) ---

      def test_unknown_controller_errors
        finding = first(%(<div data-controller="poetry--core--dialogg"></div>), "unknown-controller")

        assert_equal :error, finding.severity
      end

      def test_unknown_action_errors_with_did_you_mean
        finding = first(%(<button data-action="poetry--core--dialog#opn">x</button>), "unknown-action")

        assert_equal "open", finding.suggestion
      end

      def test_unknown_target_errors_with_did_you_mean
        finding = first(%(<div data-poetry--core--dialog-target="dialg"></div>), "unknown-target")

        assert_equal "dialog", finding.suggestion
      end

      # --- Stimulus wiring through helper kwargs (the same rules) ---

      def test_a_data_action_kwarg_on_a_helper_checks_like_the_attribute
        finding = first(%(<%= poetry_button(data: { action: "click->poetry--core--dialog#opn" }) do %>x<% end %>),
                        "unknown-action")

        assert_equal "open", finding.suggestion
        assert_equal 1, finding.line
      end

      def test_a_data_controller_kwarg_on_a_helper_checks_like_the_attribute
        finding = first(%(<%= poetry_button(data: { controller: "poetry--core--dialogg" }) do %>x<% end %>),
                        "unknown-controller")

        assert_equal :error, finding.severity
      end

      def test_a_namespaced_target_kwarg_checks_in_both_spellings
        finding = first(%(<%= poetry_button(data: { "poetry--core--dialog-target": "dialg" }) do %>x<% end %>),
                        "unknown-target")

        assert_equal "dialog", finding.suggestion
        # Rails dasherizes every underscore, so the symbol form renders the same attribute
        symbol_form = %(<%= poetry_button(data: { poetry__core__dialog_target: "dialg" }) do %>x<% end %>)

        assert_equal "dialog", first(symbol_form, "unknown-target").suggestion
      end

      def test_data_kwargs_on_a_slot_setter_check_too
        finding = first(<<~ERB, "unknown-action")
          <%= poetry_alert(variant: :default) do |alert| %>
            <% alert.with_confirm(data: { action: "click->poetry--core--dialog#clos" }) { "ok" } %>
          <% end %>
        ERB

        assert_equal "close", finding.suggestion
        assert_equal 2, finding.line
      end

      def test_data_kwargs_naming_host_controllers_or_dynamic_values_are_left_alone
        host = %(<%= poetry_button(data: { action: "click->cart#add", controller: "cart" }) do %>x<% end %>)
        dynamic = %(<%= poetry_button(data: { action: "click->poetry--core--dialog#\#{verb}" }) do %>x<% end %>)

        assert_empty rules(host)
        assert_empty rules(dynamic)
      end

      # --- host controllers: the wiring rules with a registered manifest ---

      HOST_CONTROLLERS = {
        "foo" => { "targets" => ["label"],
                   "values" => { "bar" => { "type" => "String" }, "count" => { "type" => "Number" } },
                   "classes" => [], "methods" => %w[connect save] },
        "foo-bar" => { "targets" => [], "values" => { "baz" => { "type" => "String" } }, "classes" => [],
                       "methods" => ["go"] }
      }.freeze

      def with_host_controllers
        Stimulus::Manifest.catalog.merge!(HOST_CONTROLLERS)
        yield
      ensure
        HOST_CONTROLLERS.each_key { |identifier| Stimulus::Manifest.forget(identifier) }
      end

      def test_every_action_descriptor_is_validated_not_only_the_last
        two = %(<div data-action="click->poetry--core--dialog#nope keydown->poetry--core--dialog#close"></div>)
        findings = lint(two)

        assert_equal ["poetry--core--dialog has no action #nope"], findings.map(&:message)

        three = %(<div data-action="click->poetry--core--dialog#open keydown->poetry--core--dialog#bogus ) +
                %(keyup->poetry--core--dialog#bogus2"></div>)

        assert_equal(["#bogus", "#bogus2"], lint(three).map { |f| f.message[/#\w+/] })
        with_host_controllers do
          assert_equal ["foo has no action #nope"],
                       lint(%(<%= poetry_button(data: { action: "click->foo#nope keydown->foo#save" }) do %>x<% end %>))
                         .map(&:message)
        end
      end

      def test_a_value_attribute_resolves_to_the_controller_the_element_declares
        with_host_controllers do
          assert_empty rules(%(<div data-controller="foo" data-foo-bar-value="x"></div>)),
                       "foo's bar value, not foo-bar's"
          assert_empty rules(%(<div data-controller="foo-bar" data-foo-bar-baz-value="x"></div>))
          assert_equal ["unknown-value"], rules(%(<div data-controller="foo" data-foo-nope-value="x"></div>))
          assert_empty rules(%(<div data-controller="foo" data-foo-value="x"></div>)), "data-foo-value names no value"
          assert_empty rules(%(<%= poetry_button(data: { controller: "foo", foo_bar_value: "x" }) do %>x<% end %>))
        end
      end

      def test_an_interpolated_attribute_value_is_not_type_checked_on_its_fragments
        with_host_controllers do
          assert_empty rules(%(<div data-controller="foo" data-foo-count-value="<%= n %>px"></div>))
          assert_empty rules(%(<div data-action="click-><%= ns %>foo#nope"></div>))
          assert_equal ["value-type"], rules(%(<div data-controller="foo" data-foo-count-value="3px"></div>)),
                       "a literal still is"
        end
      end

      def test_a_host_controller_s_targets_are_validated_like_poetry_s
        with_host_controllers do
          assert_equal ["unknown-target"], rules(%(<div data-controller="foo" data-foo-target="nope"></div>))
          assert_empty rules(%(<div data-controller="foo" data-foo-target="label"></div>))
          assert_empty rules(%(<div data-unregistered-target="nope"></div>))
        end
      end

      def test_a_declared_helper_matches_bare_calls_only
        assert_equal ["unknown-variant"],
                     Check.lint(%(<%= demo_badge(tone: :nope) %>), catalog: HOST_CATALOG).map(&:rule)
        assert_empty Check.lint(%(<%= u.demo_badge(tone: :nope) %>), catalog: HOST_CATALOG)
        assert_empty Check.lint(%(<% demo_badge = fetch %><%= demo_badge %>), catalog: HOST_CATALOG)
      end

      def test_mail_template_is_judged_inside_the_app_root
        assert Check.mail_template?("app/views/user_mailer/welcome.html.erb")
        assert Check.mail_template?("app/views/devise/mailer/confirmation_instructions.html.erb")
        refute Check.mail_template?("/srv/acme_mailer/app/views/home/index.html.erb", root: "/srv/acme_mailer")
        assert Check.mail_template?("/srv/acme_mailer/app/views/user_mailer/hi.html.erb", root: "/srv/acme_mailer")
        assert Check.mail_template?("/srv/acme_mailer/app/views/home/index.html.erb"), "no root: the old answer"
      end

      def test_the_runner_reports_an_unreadable_file_and_keeps_going
        Dir.mktmpdir("check-unreadable") do |dir|
          bad = File.join(dir, "bad.html.erb")
          File.binwrite(bad, "<div class=\"bg-red-500\">caf\xE9</div>")
          good = File.join(dir, "good.html.erb")
          File.write(good, %(<div class="bg-red-500"></div>))
          findings = Check::Runner.new(CATALOG).run([bad, good])

          assert_equal ["unreadable"], findings.select { |f| f.file == bad }.map(&:rule)
          assert_equal :warning, findings.find { |f| f.file == bad }.severity
          assert_equal ["raw-color"], findings.select { |f| f.file == good }.map(&:rule)
        end
      end

      # --- Stimulus values (typed, from the manifest) ---

      def test_unknown_value_errors_with_did_you_mean
        typo = %(<div data-controller="poetry--core--dialog" data-poetry--core--dialog-hotkeyy-value="k"></div>)
        finding = first(typo, "unknown-value")

        assert_equal "hotkey", finding.suggestion
      end

      def test_value_names_are_stimulus_dasherized_js_names
        assert_empty rules(%(<div data-poetry--core--calendar-week-start-value="1"></div>))
        assert_equal "week-start",
                     first(%(<div data-poetry--core--calendar-weekstart-value="1"></div>), "unknown-value").suggestion
      end

      def test_value_literals_must_parse_as_their_declared_type
        boolean = first(%(<div data-poetry--core--dialog-dismissible-value="yes"></div>), "value-type")

        assert_includes boolean.message, "Boolean"
        assert_includes first(%(<div data-poetry--core--calendar-week-start-value="soon"></div>), "value-type").message,
                        "not a number"
        array = first(%(<div data-poetry--core--calendar-month-names-value="Jan,Feb"></div>), "value-type")

        assert_includes array.message, "JSON array"
        assert_includes first(%(<div data-poetry--core--date-field-labels-value="x"></div>), "value-type").message,
                        "JSON object"
        valid = <<~ERB
          <div data-poetry--core--dialog-dismissible-value="false" data-poetry--core--dialog-hotkey-value="k"
               data-poetry--core--calendar-month-names-value='["J","F"]'></div>
        ERB

        assert_empty rules(valid)
      end

      def test_value_rules_run_on_data_kwargs_and_leave_dynamic_values_alone
        kwarg = %(<%= poetry_button(data: { poetry__core__dialog_dismissible_value: "maybe" }) do %>x<% end %>)
        finding = first(kwarg, "value-type")

        assert_equal 1, finding.line
        dynamic = %(<div data-poetry--core--calendar-week-start-value="<%= start %>"></div>)

        assert_empty rules(dynamic)
      end

      def test_host_controllers_are_not_poetrys_to_validate
        assert_empty rules(%(<div data-controller="my-app--widget" data-action="my-app--widget#go"></div>))
      end

      # --- raw color ---

      def test_raw_color_classes_warn
        finding = first(%(<div class="bg-red-500 p-4 text-primary"></div>), "raw-color")

        assert_equal :warning, finding.severity
        assert_includes finding.message, "bg-red-500"
      end

      # A palette class is read for the token it stands in for: the role
      # its family most often plays, on the same utility.
      def test_a_raw_color_names_the_token_it_most_likely_stands_for
        named = { "bg-red-500" => "bg-destructive", "text-green-600" => "text-success",
                  "border-amber-300" => "border-warning", "text-blue-700" => "text-info",
                  "ring-rose-500" => "ring-destructive", "from-emerald-400" => "from-success",
                  "text-gray-500" => "text-muted-foreground", "text-slate-900" => "text-foreground",
                  "bg-zinc-100" => "bg-muted", "border-gray-200" => "border-border",
                  "divide-neutral-200" => "divide-border", "ring-stone-300" => "ring-ring",
                  "fill-gray-400" => "fill-muted-foreground" }

        named.each do |written, token|
          finding = first(%(<div class="#{written}"></div>), "raw-color")

          assert_equal token, finding.suggestion, written
          assert_includes finding.to_s, "(did you mean #{token}?)"
        end
      end

      def test_a_pale_status_background_is_a_tint_and_a_filled_blue_may_be_the_primary
        tint = first(%(<div class="bg-green-100"></div>), "raw-color")
        filled = first(%(<button class="bg-blue-600"></button>), "raw-color")

        assert_equal "bg-success/10", tint.suggestion
        assert_equal "bg-primary or bg-info", filled.suggestion
      end

      def test_the_token_keeps_the_classes_variants_and_its_opacity
        hover = first(%(<a class="hover:bg-red-600"></a>), "raw-color")
        dark = first(%(<p class="dark:md:text-gray-400"></p>), "raw-color")
        faded = first(%(<div class="bg-red-500/50"></div>), "raw-color")
        pale = first(%(<div class="bg-amber-50/80"></div>), "raw-color")
        blue = first(%(<a class="hover:bg-sky-500"></a>), "raw-color")

        assert_equal "hover:bg-destructive", hover.suggestion
        assert_equal "dark:md:text-muted-foreground", dark.suggestion
        assert_equal "bg-destructive/50", faded.suggestion
        assert_equal "bg-warning/80", pale.suggestion, "an opacity that was written is kept, not replaced by the tint's"
        assert_equal "hover:bg-primary or hover:bg-info", blue.suggestion
      end

      # A family with no role, a grey where no token is the plain reading,
      # and a literal typed into the class are left to the reader.
      def test_no_token_is_named_where_none_is_the_plain_reading
        ["bg-purple-500", "text-pink-600", "bg-gray-700", "from-slate-200", "bg-[#6366f1]",
         "text-[oklch(0.7_0.1_250)]"].each do |written|
          finding = first(%(<div class="#{written}"></div>), "raw-color")

          assert_nil finding.suggestion, written
          refute_includes finding.to_s, "did you mean"
        end
      end

      def test_a_mailer_template_keeps_its_inline_colors_and_every_other_rule
        source = %(<td style="color:#18181b"><span class="text-[#6366f1]">hi</span></td>\n<%= poetry_nope %>)

        assert_includes rules(source), "raw-color"
        mail = Check.lint(source, catalog: CATALOG, mail: true).map(&:rule)

        refute_includes mail, "raw-color"
        assert_includes mail, "unknown-component"
      end

      def test_the_runner_recognises_mailer_templates_by_convention
        Dir.mktmpdir("check-mail") do |dir|
          source = %(<td style="color:#18181b">hi</td>)
          mailer = File.join(dir, "app/views/welcome_mailer/hello.html.erb")
          layout = File.join(dir, "app/views/layouts/mailer.html.erb")
          page = File.join(dir, "app/views/welcome/show.html.erb")
          [mailer, layout, page].each do |path|
            FileUtils.mkdir_p(File.dirname(path))
            File.write(path, source)
          end

          by_file = Check::Runner.new(CATALOG).run([mailer, layout, page]).group_by(&:file)

          assert_nil by_file[mailer]
          assert_nil by_file[layout]
          assert_equal ["raw-color"], by_file.fetch(page).map(&:rule)
        end
      end

      # The element rule is a component template's: a view that hands a
      # tag helper a splat is valid Rails, and is left alone.
      def test_the_runner_holds_component_templates_to_the_element_rule
        Dir.mktmpdir("check-elements") do |dir|
          source = %(<%= tag.div(**attrs) do %>x<% end %>)
          sidecar = File.join(dir, "app/components/acme/pill/component.html.erb")
          view = File.join(dir, "app/views/pills/show.html.erb")
          [sidecar, view].each do |path|
            FileUtils.mkdir_p(File.dirname(path))
            File.write(path, source)
          end

          by_file = Check::Runner.new(CATALOG).run([sidecar, view]).group_by(&:file)

          assert_equal ["element-tag"], by_file.fetch(sidecar).map(&:rule)
          assert_equal [:warning], by_file.fetch(sidecar).map(&:severity)
          assert_nil by_file[view]
        end
      end

      # The compile tier rides a component's HTML template when the runner
      # is handed one: a view is Rails' to check, and a runner without the
      # tier compiles nothing.
      def test_the_runner_compiles_component_templates_when_handed_the_tier
        Dir.mktmpdir("check-compile") do |dir|
          source = %(<span data-<%= state %>="" aria-hidden="true"></span>\n)
          sidecar = File.join(dir, "app/components/acme/pill/component.html.erb")
          view = File.join(dir, "app/views/pills/show.html.erb")
          [sidecar, view].each do |path|
            FileUtils.mkdir_p(File.dirname(path))
            File.write(path, source)
          end

          by_file = Check::Runner.new(CATALOG, compile: Check::Compile.new).run([sidecar, view]).group_by(&:file)

          assert_equal ["herb-compile"], by_file.fetch(sidecar).map(&:rule)
          assert_equal [1], by_file.fetch(sidecar).map(&:line)
          refute_includes by_file.fetch(sidecar).first.message, dir
          assert_nil by_file[view]
          assert_empty Check::Runner.new(CATALOG).run([sidecar, view])
        end
      end

      # The renderable rule rides every Ruby file, at the severity the runner
      # was handed: a host on Rails 8.2 passes an error.
      def test_the_runner_holds_ruby_files_to_the_renderable_rule
        Dir.mktmpdir("check-renderable") do |dir|
          path = File.join(dir, "app/components/price/component.rb")
          FileUtils.mkdir_p(File.dirname(path))
          File.write(path, "class Price::Component < Poetry::Core::Component\n  option :format, :string\nend\n")

          findings = Check::Runner.new(CATALOG).run([path])
          strict = Check::Runner.new(CATALOG, renderable: Check::RenderableReaders.new(severity: :error)).run([path])

          assert_equal ["renderable-reader"], findings.map(&:rule)
          assert_equal [:warning], findings.map(&:severity)
          assert_equal [path], findings.map(&:file)
          assert_equal [:error], strict.map(&:severity)
        end
      end

      def test_component_template_convention
        assert Check.component_template?("app/components/acme/pill/component.html.erb")
        assert Check.component_template?("/srv/app/app/components/badge_component.html.erb")
        refute Check.component_template?("app/views/examples/components/tooltip/_default.html.erb")
        refute Check.component_template?("app/components/acme/pill/component.rb")
        refute Check.component_template?("app/views/pills/show.html.erb")
      end

      def test_mail_template_convention
        assert Check.mail_template?("app/views/user_mailer/welcome.html.erb")
        assert Check.mail_template?("app/views/layouts/mailer.text.erb")
        assert Check.mail_template?("/srv/app/app/views/layouts/mailer/index.html.erb")
        refute Check.mail_template?("app/views/mailer_settings/show.html.erb")
        refute Check.mail_template?("app/views/layouts/mailers.html.erb")
      end

      def test_semantic_tokens_are_clean
        refute_includes rules(%(<div class="bg-primary text-muted-foreground border-input"></div>)), "raw-color"
      end

      def test_cn_theme_classes_are_sanctioned
        # The theme layer: cn-* names are the sanctioned restyle
        # surface and must never read as off-system classes.
        refute_includes rules(%(<div class="cn-button cn-button-variant-destructive cn-rtl-flip"></div>)),
                        "raw-color"
      end

      def test_arbitrary_color_values_warn
        findings = lint(%(<div class="hover:bg-[#6366f1] text-[oklch(0.7_0.1_250)] ring-[rgb(99,102,241)]"></div>))
                   .select { |finding| finding.rule == "raw-color" }

        assert_equal 3, findings.size
        assert_includes findings.first.message, "hover:bg-[#6366f1]"
      end

      def test_token_references_and_shadows_are_not_raw_colors
        clean = %(<div class="bg-[var(--brand)] text-(--fg) fill-[url(#grad)] shadow-[0_1px_0_rgba(0,0,0,.1)]"></div>)

        refute_includes rules(clean), "raw-color"
      end

      def test_class_keyword_on_a_component_call_is_scanned
        findings = lint(%(<%= poetry_button(class: "bg-red-500 hover:bg-[#dc2626]") { "Delete" } %>))
                   .select { |finding| finding.rule == "raw-color" }

        assert_equal(%w[bg-red-500 hover:bg-[#dc2626]], findings.map { |finding| finding.message[/"([^"]+)"/, 1] })
        assert_equal [1, 1], findings.map(&:line)
      end

      def test_class_keyword_on_wrapper_helpers_and_slot_calls_is_scanned
        wrapper = %(<%= poetry_sidebar_group(class: "bg-[#fff]") do %>x<% end %>)
        slot = <<~ERB
          <%= poetry_alert(variant: :default) do |alert| %>
            <% alert.with_icon(name: "circle-alert", class: "text-[#f00]") %>
            <% alert.with_title(class: "text-rose-500") { "Heads up" } %>
          <% end %>
        ERB

        assert_includes rules(wrapper), "raw-color"
        assert_equal 2, rules(slot).count("raw-color")
      end

      def test_important_modifier_warns_in_both_spellings
        findings = lint(%(<div class="pl-0.5! !mt-0 hover:flex! p-4"></div>))
                   .select { |finding| finding.rule == "important-modifier" }

        assert_equal(%w[pl-0.5! !mt-0 hover:flex!], findings.map { |finding| finding.message[/"([^"]+)"/, 1] })
        assert_equal :warning, findings.first.severity
      end

      def test_important_modifier_leaves_out_a_reach_into_another_librarys_markup
        flagged = lint(<<~ERB).select { |finding| finding.rule == "important-modifier" }
          <div class="[&_.maplibregl-canvas]:cursor-default! [&>.ql-editor]:hover:p-0!
                      [&_.cn-button]:px-2! [&_[data-slot=button]]:px-2! [.dark_&]:bg-muted! [&_svg]:size-4!"></div>
        ERB

        assert_equal(%w{[&_.cn-button]:px-2! [&_[data-slot=button]]:px-2! [.dark_&]:bg-muted! [&_svg]:size-4!},
                     flagged.map { |finding| finding.message[/"([^"]+)"/, 1] })
      end

      def test_important_modifier_reads_class_keywords_too
        assert_includes rules(%(<%= poetry_button(class: "px-2!") { "Go" } %>)), "important-modifier"
      end

      def test_a_bang_inside_an_arbitrary_value_is_not_the_modifier
        refute_includes rules(%(<div class="before:content-['!'] not-first:mt-2 [&:not(:last-child)]:mb-1"></div>)),
                        "important-modifier"
      end

      def test_inline_style_colors_warn
        attribute = lint(%(<div style="color: #333; background: rgb(1, 2, 3)"></div>))
                    .select { |finding| finding.rule == "raw-color" }
        keyword = lint(%(<%= poetry_button(style: "background: oklch(0.5 0.2 30)") { "Go" } %>))

        assert_equal(["#333", "rgb(1, 2, 3)"], attribute.map { |finding| finding.message[/"([^"]+)"/, 1] })
        assert_includes attribute.first.message, "inline style"
        assert_includes keyword.map(&:rule), "raw-color"
      end

      def test_inline_style_tokens_and_fragments_are_clean
        clean = %(<div style="--chart-1: var(--primary); background: var(--muted); mask: url(#abc)"></div>)

        assert_empty rules(clean)
      end

      def test_dynamic_class_and_style_are_left_alone
        assert_empty rules(%(<div class="<%= classes %>" style="<%= styles %>"></div>))
        assert_empty rules(%(<%= poetry_button(class: "bg-red-500 \#{extra}") { "Go" } %>))
      end

      # --- fake buttons ---

      def test_a_div_with_onclick_or_role_button_is_a_fake_button
        onclick = first(%(<div class="cursor-pointer" onclick="save()">Save</div>), "fake-button")
        role = first(%(<span role="button" tabindex="0">Print</span>), "fake-button")

        assert_equal :warning, onclick.severity
        assert_includes onclick.message, "<div> with onclick"
        assert_includes role.message, %(<span> with role="button")
        assert_includes role.message, "poetry_button"
      end

      def test_real_controls_and_inert_roles_are_not_fake_buttons
        clean = <<~ERB
          <button type="button" onclick="save()">Save</button><a role="button" href="#">Go</a>
          <div role="presentation" class="p-4">x</div><div data-action="click->modal#open">x</div>
        ERB

        refute_includes rules(clean), "fake-button"
      end

      def test_an_attribute_named_by_erb_is_read_as_no_name_not_a_crash
        refute_includes rules(%(<div <%= "hidden" if flag %> class="p-4">x</div>)), "fake-button"
      end

      def test_a_dynamic_role_is_left_alone_but_a_dynamic_onclick_still_counts
        refute_includes rules(%(<div role="<%= role %>">x</div>)), "fake-button"
        assert_includes rules(%(<div onclick="<%= handler %>">x</div>)), "fake-button"
      end

      # --- rows reordered only by dragging ---

      def test_rows_reordered_only_by_dragging_are_flagged
        sortable = first(%(<ul data-controller="list sortable"><li><span>::</span> One</li></ul>), "drag-only-reorder")
        draggable = first(%(<ol>\n<li draggable="true">One</li><li draggable="true">Two</li></ol>), "drag-only-reorder")
        attribute = first(%(<tbody data-sortable-url="/rows"><tr><td>One</td></tr></tbody>), "drag-only-reorder")

        assert_equal :warning, sortable.severity
        assert_includes sortable.message, %(data-controller="sortable")
        assert_includes sortable.message, "WCAG 2.5.7"
        assert_includes sortable.message, "poetry_reorderable_list"
        assert_equal 2, draggable.line
        assert_includes draggable.message, %(<li draggable="true">)
        assert_includes attribute.message, "data-sortable"
      end

      def test_one_finding_for_a_template_however_many_rows_it_marks
        many = %(<ul data-controller="sortable"><li draggable="true">A</li><li draggable="true">B</li></ul>)

        assert_equal 1, rules(many).count("drag-only-reorder")
      end

      def test_a_button_that_moves_a_row_is_the_other_way
        {
          "text" => %(<button type="submit" name="position" value="first">To the top</button>),
          "label" => %(<button aria-label="Move Intro down"><svg></svg></button>),
          "value" => %(<input type="submit" value="Move up">),
          "button_to" => %(<%= button_to "Move up", move_path(row) %>),
          "poetry_button" => %(<%= poetry_button(type: :submit) { "Move down" } %>)
        }.each do |kind, control|
          source = %(<ul data-controller="sortable"><li>One #{control}</li></ul>)

          refute_includes rules(source), "drag-only-reorder", kind
        end
      end

      def test_poetry_reorderable_list_and_other_drags_are_left_alone
        list = %(<%= poetry_reorderable_list(label: "Slides") { |list| } %>)

        refute_includes rules(list), "drag-only-reorder"
        card = %(<div draggable="true" class="p-4">A card to drop on a column</div>)

        refute_includes rules(card), "drag-only-reorder"
        refute_includes rules(%(<div data-controller="tabs"><button>Save</button></div>)), "drag-only-reorder"
      end

      # --- output ---

      def test_json_output_is_structured
        parsed = JSON.parse(Check.to_json(lint(%(<%= poetry_buton { "x" } %>))))

        assert_equal "unknown-component", parsed.first.fetch("rule")
        assert_equal "poetry_button", parsed.first.fetch("suggestion")
      end

      def test_text_output_summarizes_counts
        text = Check.to_text(lint(%(<%= poetry_button(variant: :nope) { "x" } %>)))

        assert_includes text, "1 error(s), 0 warning(s)"
      end

      def test_clean_text_output
        assert_equal "poetry check: no issues found", Check.to_text([])
      end

      # --- StableId heuristics: warnings only, never exit-flipping ---

      def stable_identity_findings(erb)
        Check::StableIdentity.new(CATALOG).lint(erb)
      end

      def test_stable_identity_ignores_a_helper_name_behind_a_receiver
        erb = %(<% users.each do |u| %><%= u.poetry_button(label: u.name) %><% end %>)

        assert_empty Check::StableIdentity.new(CATALOG).lint(erb)
        assert_equal ["stable-identity/collection"],
                     stable_identity_findings(%(<% users.each do |u| %><%= poetry_button(label: u.name) %><% end %>))
                       .map(&:rule)
      end

      def test_cache_block_component_without_identity_warns
        findings = stable_identity_findings(<<~ERB)
          <% cache ["sidebar", current_user] do %>
            <%= poetry_button(label: "Save") %>
          <% end %>
        ERB

        assert_equal ["stable-identity/cache"], findings.map(&:rule)
        assert_equal [:warning], findings.map(&:severity)
      end

      def test_cache_block_component_with_key_or_id_is_clean
        findings = stable_identity_findings(<<~ERB)
          <% cache @project do %>
            <%= poetry_button(key: "save-action", label: "Save") %>
            <%= poetry_select(id: "project-picker", name: "p") %>
          <% end %>
        ERB

        assert_empty findings
      end

      def test_collection_loop_component_without_identity_warns
        findings = stable_identity_findings(<<~ERB)
          <% @messages.each do |message| %>
            <%= poetry_button(label: message.subject) %>
          <% end %>
        ERB

        assert_equal ["stable-identity/collection"], findings.map(&:rule)
      end

      def test_keyed_collection_and_outside_blocks_are_clean
        findings = stable_identity_findings(<<~ERB)
          <%= poetry_button(label: "Standalone") %>
          <% @messages.each do |message| %>
            <%= poetry_button(key: message, label: message.subject) %>
          <% end %>
          <% if admin? %>
            <%= poetry_button(label: "Admin") %>
          <% end %>
        ERB

        assert_empty findings, "standalone, keyed-in-loop, and plain-conditional calls are all fine"
      end

      def test_nested_blocks_resolve_extents
        findings = stable_identity_findings(<<~ERB)
          <% cache @page do %>
            <% if @page.hero? %>
              <%= poetry_button(label: "Hero") %>
            <% end %>
          <% end %>
          <%= poetry_button(label: "After") %>
        ERB

        assert_equal 1, findings.size, "the if-block end must not close the cache frame"
        assert_equal "stable-identity/cache", findings.first.rule
      end

      def test_identity_free_component_is_skipped_while_a_minting_neighbor_warns
        findings = stable_identity_findings(<<~ERB)
          <% cache @project do %>
            <%= poetry_badge %>
            <%= poetry_button(label: "Save") %>
          <% end %>
          <% @rows.each do |row| %>
            <%= poetry_badge %>
          <% end %>
        ERB

        assert_equal ["stable-identity/cache"], findings.map(&:rule)
        assert_includes findings.first.message, "poetry_button",
                        "only the minting neighbor warns - badge's entry declares identity false"
      end

      def test_identity_free_reads_the_registry_declaration
        assert CATALOG.identity_free?("poetry_badge")
        assert CATALOG.identity_free?("poetry_table_cell"), "a helpers-section entry declares identity false"
        refute CATALOG.identity_free?("poetry_button"), "no identity key = minting (legacy registries keep warning)"
        refute CATALOG.identity_free?("poetry_sidebar_group"), "a pathless helper without the key reads as minting"
        refute CATALOG.identity_free?("poetry_nonexistent")
      end

      def test_identity_free_part_helper_in_a_loop_is_clean
        findings = stable_identity_findings(<<~ERB)
          <% @rows.each do |row| %>
            <%= poetry_table_cell { row.name } %>
            <%= poetry_sidebar_group { row.name } %>
          <% end %>
        ERB

        assert_equal ["stable-identity/collection"], findings.map(&:rule)
        assert_includes findings.first.message, "poetry_sidebar_group",
                        "only the pathless helper without the declaration warns"
      end

      def test_an_id_bearing_splat_counts_as_identity
        findings = stable_identity_findings(<<~ERB)
          <% @fields.each do |field| %>
            <%= poetry_select(**field.control_attributes, name: "p") %>
            <%= poetry_select(**attrs, name: "q") %>
            <%= poetry_select(**@attributes, name: "r") %>
            <%= poetry_select(name: "bare") %>
          <% end %>
        ERB

        assert_equal 1, findings.size, "the splats carry the Field id; only the bare call warns"
        assert_includes findings.first.message, "poetry_select"
      end

      def test_key_is_passthrough_not_an_unknown_option
        # The linter must never flag the identity API its own
        # stable-identity rules recommend.
        findings = Check::Linter.new(CATALOG).lint(<<~ERB)
          <%= poetry_button(key: "save-action", label: "Save") %>
        ERB

        assert_empty(findings.select { |f| f.rule == "unknown-option" })
      end

      # --- motion rules (poetry-motion's effects) ---

      MOTION_CATALOG = Check::Catalog.new({
                                            "poetry/motion/marquee" => { "options" => [{ "name" => "pausable" }],
                                                                         "slots" => [] },
                                            "poetry/motion/tilt_card" => { "options" => [], "slots" => [] },
                                            "poetry/ui/popover" => { "options" => [], "slots" => [],
                                                                     "behaviors" => [{ "name" => "popper" }] },
                                            "poetry/ui/badge" => { "options" => [], "slots" => [] }
                                          })

      def test_a_marquee_without_its_pause_control_is_a_warning
        findings = Check.lint(<<~ERB, catalog: MOTION_CATALOG)
          <%= poetry_marquee { "a" } %>
          <%= poetry_marquee(pausable: true) { "b" } %>
          <%= poetry_marquee(label: "Logos",
                             pausable: false) { "c" } %>
        ERB

        assert_equal([["motion-autoplay-pause", 4]], findings.map { |f| [f.rule, f.line] })
        assert_equal :warning, findings.first.severity
      end

      def test_an_anchored_panel_inside_a_tilt_card_is_a_warning
        findings = Check.lint(<<~ERB, catalog: MOTION_CATALOG)
          <%= poetry_popover { "outside" } %>
          <%= poetry_tilt_card do %>
            <div>
              <%= poetry_badge { "fine" } %>
              <%= poetry_popover { "inside" } %>
            </div>
          <% end %>
          <%= poetry_popover { "after" } %>
        ERB

        assert_equal([["motion-overlay-in-transform", 5]], findings.map { |f| [f.rule, f.line] })
        assert_includes findings.first.message, "poetry_popover sits inside poetry_tilt_card"
      end

      # --- upload rules (FileInput's direct uploads) ---

      UPLOAD_CATALOG = Check::Catalog.new({
                                            "poetry/ui/file_input" => {
                                              "options" => [{ "name" => "name" }, { "name" => "upload" },
                                                            { "name" => "direct_upload" },
                                                            { "name" => "direct_upload_url" }],
                                              "slots" => []
                                            }
                                          })

      def test_immediate_uploads_need_an_endpoint
        findings = Check.lint(<<~ERB, catalog: UPLOAD_CATALOG)
          <%= poetry_file_input(name: "a", upload: :immediate) %>
          <%= poetry_file_input(name: "b", upload: :immediate, direct_upload: true) %>
          <%= poetry_file_input(name: "c", upload: :immediate, direct_upload_url: "/uploads") %>
          <%= poetry_file_input(name: "d", upload: :on_submit) %>
        ERB

        assert_equal([["upload-immediate-without-direct-upload", 1]], findings.map { |f| [f.rule, f.line] })
        assert_equal :error, findings.first.severity
        assert_includes findings.first.message, "direct_upload: true"
      end

      def test_direct_uploads_warn_when_the_importmap_lacks_the_pin
        source = <<~ERB
          <%= poetry_file_input(name: "a", direct_upload: true) %>
          <%= poetry_file_input(name: "b", direct_upload_url: "/uploads", upload: :immediate) %>
          <%= poetry_file_input(name: "c") %>
        ERB
        unpinned = Check.lint(source, catalog: UPLOAD_CATALOG, importmap_pins: %w[application @hotwired/turbo-rails])

        assert_equal([["direct-upload-unpinned", 1], ["direct-upload-unpinned", 2]], unpinned.map do |f|
          [f.rule, f.line]
        end)
        assert_equal :warning, unpinned.first.severity
        assert_includes unpinned.first.message, %(pin "@rails/activestorage")
        assert_empty Check.lint(source, catalog: UPLOAD_CATALOG, importmap_pins: %w[application @rails/activestorage])
        assert_empty Check.lint(source, catalog: UPLOAD_CATALOG), "no importmap known: the pin rule stands down"
      end

      ISLAND_CATALOG = Check::Catalog.new({
                                            "poetry/island/island" => {
                                              "options" => [{ "name" => "import" }, { "name" => "mode" },
                                                            { "name" => "props" }],
                                              "slots" => []
                                            }
                                          })

      def test_an_island_warns_when_the_importmap_does_not_pin_its_module
        source = <<~ERB
          <%= poetry_island(import: "islands/map") { "shell" } %>
          <%= poetry_island(import: "community/islands/editor", mode: :flow) { "shell" } %>
          <%= poetry_island(import: "@acme/scene", props: { tone: 1 }) { "shell" } %>
          <%= poetry_island(import: island_module) { "shell" } %>
        ERB
        unpinned = Check.lint(source, catalog: ISLAND_CATALOG, importmap_pins: %w[application islands])

        assert_equal([["island-import-unpinned", 2], ["island-import-unpinned", 3]],
                     unpinned.map { |f| [f.rule, f.line] })
        assert_equal :warning, unpinned.first.severity
        assert_includes unpinned.first.message, %(pin "community/islands/editor")
        assert_empty Check.lint(source, catalog: ISLAND_CATALOG, importmap_pins: %w[islands community @acme/scene])
        assert_empty Check.lint(source, catalog: ISLAND_CATALOG), "no importmap known: the pin rule stands down"
      end

      # An island built directly, as a port's component builds it, is held
      # to the same pin as the helper's: in a template, with the class
      # written either way, and only for a literal import given as import:
      # among the call's own keywords.
      def test_an_island_built_in_a_template_warns_when_the_importmap_does_not_pin_its_module
        source = <<~ERB
          <%= render Poetry::Island::Island::Component.new(import: "community/islands/weather") do %>shell<% end %>
          <%= render ::Poetry::Island::Island::Component.new(import: "islands/map", mode: :fill) { "shell" } %>
          <%= render Poetry::Island::Island::Component.new(import: island_module) %>
          <%= render Acme::Island::Island::Component.new(import: "acme/scene") %>
          <%= render Poetry::Island::Island::Component.new(import: "") %>
          <%= render Poetry::Island::Island::Component.new(mode: :flow, "import" => "acme/editor") %>
          <%= poetry_island(import: "") { "shell" } %>
          <%= render ::Poetry::Island::Island::Component.new(import: "@acme/scene") %>
          <%= render Poetry::Island::Island::Component.new %>
          <%= render Poetry::Island::Island::Component.new(island_options) %>
          <%= render Poetry::Island::Island::Component.new(mode: :flow) %>
          <%= render Poetry::Island::Island::Component.new(class: "h-40", import: "islands/map") %>
          <%= render Poetry::Island::Island::Component.new(**island_options, import: "islands/map") %>
          <%= render Poetry::Island::Island::Component.new(data: { import: "acme/inner" }, import: "islands/map") %>
          <%= render Poetry::Island::Island::Component.new(shell(import: "acme/inner"), import: "islands/map") %>
          <%= render Poetry::Island::Island::Component.new(places, import: "acme/places") %>
          <%= Poetry::Island::Island::Component.defaults(import: "acme/scene") %>
          <%= render Poetry::Island::Island::Component.new(data: { import: "acme/inner" }) %>
        ERB
        unpinned = Check.lint(source, catalog: ISLAND_CATALOG, importmap_pins: %w[application islands])

        assert_equal([["island-import-unpinned", 1], ["island-import-unpinned", 8], ["island-import-unpinned", 16]],
                     unpinned.map { |f| [f.rule, f.line] })
        helper = Check.lint(%(<%= poetry_island(import: "community/islands/weather") { "shell" } %>),
                            catalog: ISLAND_CATALOG, importmap_pins: %w[islands]).first

        assert_equal helper.message, unpinned.first.message, "the same message as the helper's"
        assert_equal :warning, unpinned.first.severity
        assert_empty Check.lint(source, catalog: ISLAND_CATALOG,
                                        importmap_pins: %w[islands community @acme/scene acme/places])
        assert_empty Check.lint(source, catalog: ISLAND_CATALOG), "no importmap known: the pin rule stands down"
      end

      # A component's Ruby builds its island with the import in a
      # constant (a port's MODULE): the runner reads the constant the file
      # assigns, against the importmap of the app the file sits in, and
      # reports it beside the findings of the other Ruby rules.
      def test_an_island_built_in_a_components_ruby_warns_when_the_importmap_does_not_pin_its_module
        Dir.mktmpdir("check-island") do |root|
          FileUtils.mkdir_p(File.join(root, "config"))
          FileUtils.mkdir_p(File.join(root, "app/components"))
          importmap = File.join(root, "config/importmap.rb")
          File.write(importmap, %(pin_all_from "app/javascript/islands", under: "islands", preload: false\n))
          ruby = File.join(root, "app/components/weather_island.rb")
          File.write(ruby, <<~RUBY)
            class WeatherIsland < Poetry::Core::Component
              MODULE = "community/islands/weather"
              SIZE = 3

              def island
                Poetry::Island::Island::Component.new(import: MODULE, mode: :fill)
              end

              def map = Poetry::Island::Island::Component.new(import: "islands/map")
              def other = Poetry::Island::Island::Component.new(import: self.class::MODULE)
              def unknown = Poetry::Island::Island::Component.new(import: ELSEWHERE)
              def sized = Poetry::Island::Island::Component.new(import: SIZE)
              def self.build = new(import: "community/islands/weather")
              def self.hosts = Poetry::Core::HostComponents.discover(root: ".")
            end
          RUBY
          unpinned = lambda do |runner, **root|
            runner.run([ruby], **root).select { |finding| finding.rule == "island-import-unpinned" }
          end
          runner = Check::Runner.new(ISLAND_CATALOG)
          found = unpinned.call(runner, root: root)

          assert_equal([[ruby, 6]], found.map { |finding| [finding.file, finding.line] })
          assert_equal([["internal-constant", 14], ["island-import-unpinned", 6]],
                       Check::Runner.new(INTERNALS_CATALOG).run([ruby], root: root).map { |f| [f.rule, f.line] })
          assert_includes found.first.message, %(loads "community/islands/weather" through the importmap)
          assert_empty unpinned.call(runner), "no app root, no importmap: the rule stands down"

          File.write(importmap, %(pin_all_from "app/javascript/community", under: "community", preload: false\n),
                     mode: "a")

          assert_empty unpinned.call(Check::Runner.new(ISLAND_CATALOG), root: root)
        end
      end

      def test_importmap_pins_read_pin_and_pin_all_from
        Dir.mktmpdir do |root|
          FileUtils.mkdir_p(File.join(root, "config"))
          File.write(File.join(root, "config/importmap.rb"), <<~RUBY)
            pin "application"
            pin "@rails/activestorage", to: "activestorage.esm.js"
            pin_all_from "app/javascript/controllers", under: "controllers"
            pin_all_from Engine.root.join("app/javascript/islands"),
                         under: "poetry_docs/islands", to: "poetry_docs/islands", preload: false
            pin_all_from "app/javascript/kernels"
            pin "@poetry/island"
          RUBY

          assert_equal %w[application @rails/activestorage @poetry/island controllers poetry_docs/islands],
                       Check.importmap_pins(root)

          # An engine's importmap joins the host's; an interpolated name is
          # unknowable and dropped.
          Dir.mktmpdir do |engine|
            FileUtils.mkdir_p(File.join(engine, "config"))
            File.write(File.join(engine, "config/importmap.rb"), <<~RUBY)
              pin "@poetry/motion", to: "poetry/motion/index.js"
              pin "@poetry/motion/\#{file.delete_suffix(".js")}", to: "x", preload: false
              pin_all_from File.join(motion, "behaviors"), under: "@poetry/motion/behaviors", to: "y",
                                                           preload: false
            RUBY
            pins = Check.importmap_pins(root, engine_roots: [engine, File.join(engine, "nowhere")])

            assert_includes pins, "@poetry/motion"
            assert_includes pins, "@poetry/motion/behaviors"
            assert_includes pins, "controllers"
            refute(pins.any? { |pin| pin.include?("delete_suffix") })
          end
        end

        Dir.mktmpdir do |root|
          assert_nil Check.importmap_pins(root)
        end
      end

      # --- internal constants (the family's @api private namespaces) ---

      INTERNALS_CATALOG = Check::Catalog.new({}, internals: %w[Poetry::Core::Check Poetry::Core::HostComponents])

      def test_naming_an_internal_namespace_is_a_warning_with_its_line
        source = <<~RUBY
          class Report
            def run
              Poetry::Core::HostComponents.discover(root: ".")
            end
          end
        RUBY
        findings = Check::InternalConstants.new(INTERNALS_CATALOG).lint(source)

        assert_equal ["internal-constant"], findings.map(&:rule)
        assert_equal [:warning], findings.map(&:severity)
        assert_equal [3], findings.map(&:line)
        assert_match(/Poetry::Core::HostComponents is internal to Poetry/, findings.first.message)
      end

      def test_a_constant_under_an_internal_namespace_counts_once
        findings = Check::InternalConstants.new(INTERNALS_CATALOG).lint("x = Poetry::Core::Check::Finding.new\n")

        assert_equal 1, findings.size
        assert_match(/Poetry::Core::Check::Finding/, findings.first.message)
      end

      def test_the_documented_surface_is_never_flagged
        source = "Poetry::Core::Registry.committed(root)\nPoetry::Core::Config.current\n"

        assert_empty Check::InternalConstants.new(INTERNALS_CATALOG).lint(source)
      end

      def test_a_catalog_without_internals_flags_nothing
        assert_empty Check::InternalConstants.new(CATALOG).lint("Poetry::Core::Check.run\n")
      end

      def test_an_internal_constant_in_a_template_is_found_at_its_template_line
        source = "<div>\n<%= Poetry::Core::HostComponents.discover(root: root).size %>\n</div>\n"
        findings = Check::Linter.new(INTERNALS_CATALOG).lint(source)

        assert_equal ["internal-constant"], findings.map(&:rule)
        assert_equal [2], findings.map(&:line)
      end

      def test_from_registries_carries_the_internals_of_the_roots_and_core
        catalog = Check::Catalog.from_registries([Poetry::Core.root])

        assert_includes catalog.internals, "Poetry::Core::Check"
        assert catalog.internal?("Poetry::Core::Check::Finding")
        refute catalog.internal?("Poetry::Core::Registry")
      end
    end
  end
end
