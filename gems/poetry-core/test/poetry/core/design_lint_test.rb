# frozen_string_literal: true

require "test_helper"
require "nokogiri"

module Poetry
  module Core
    # Every DesignLint rule proven both ways: the red source trips exactly
    # this rule, the green cousin stays silent (DoD: green+red per rule).
    class DesignLintTest < Minitest::Test
      def rules_hit(source)
        DesignLint.lint(source).map(&:rule).uniq.sort
      end

      def assert_red_green(rule, red:, green:)
        assert_includes rules_hit(red), rule, "red fixture must trip #{rule}"
        refute_includes rules_hit(green), rule, "green fixture must not trip #{rule}"
      end

      # --- AST tier ------------------------------------------------------

      def test_card_in_card_on_helper_calls
        assert_red_green("card-in-card",
                         red: "<%= poetry_card do %><%= poetry_card do %>inner<% end %><% end %>",
                         green: "<%= poetry_card do %>body<% end %><%= poetry_card do %>peer<% end %>")
      end

      def test_card_in_card_on_rendered_markup
        red = <<~HTML
          <div data-slot="card"><div class="border rounded-xl bg-card">inner</div></div>
        HTML
        green = %(<div data-slot="card"><div class="p-4">plain body</div></div>)

        assert_red_green("card-in-card", red: red, green: green)
      end

      def test_icon_tile_over_heading
        red = <<~HTML
          <div class="rounded-lg bg-primary/10 p-3"><svg viewBox="0 0 24 24"></svg></div>
          <h3 class="text-lg">Fast by default</h3>
        HTML
        green = <<~HTML
          <h3 class="text-lg"><svg viewBox="0 0 24 24"></svg> Fast by default</h3>
        HTML

        assert_red_green("icon-tile-over-heading", red: red, green: green)
      end

      def test_wall_of_cards
        card = %(<div class="border rounded-xl bg-card p-4">x</div>)
        red = "<section>#{card * 4}</section>"
        green = "<section>#{card * 2}<ul><li>a</li><li>b</li></ul></section>"

        assert_red_green("wall-of-cards", red: red, green: green)
      end

      def test_off_scale_arbitrary_values
        assert_red_green("off-scale-arbitrary",
                         red: %(<div class="p-[13px] mt-2">x</div>),
                         green: %(<div class="p-3.5 mt-2 text-[0.875rem] w-[calc(100%-2rem)]">x</div>))
      end

      def test_off_scale_message_names_the_nearest_steps
        finding = DesignLint.lint(%(<div class="p-[13px]">x</div>)).first

        assert_match(/p-3 = 12px/, finding.message)
        assert_match(/p-3\.5 = 14px/, finding.message)
      end

      # --- motion floor --------------------------------------------------

      def test_motion_ease_in_but_not_ease_in_out
        assert_red_green("motion-ease-in",
                         red: %(<div class="transition ease-in">x</div>),
                         green: %(<div class="transition ease-out">x</div>))
        # ease-in-out and ease-linear are softer preferences, not floor fails.
        assert_empty rules_hit(%(<div class="transition ease-in-out">x</div>))
      end

      def test_motion_duration_ceiling_named_and_arbitrary
        assert_red_green("motion-duration-ceiling",
                         red: %(<div class="transition duration-1000">x</div>),
                         green: %(<div class="transition duration-300">x</div>))
        assert_includes rules_hit(%(<div class="transition duration-[800ms]">x</div>)),
                        "motion-duration-ceiling"
        # 500ms is the ceiling, not over it (the drawer's data-open enter).
        refute_includes rules_hit(%(<div class="transition duration-500">x</div>)),
                        "motion-duration-ceiling"
      end

      def test_motion_scale_from_zero_only_when_unprefixed_and_unfaded
        assert_red_green("motion-scale-from-zero",
                         red: %(<div class="transition scale-0 data-open:scale-100">x</div>),
                         green: %(<div class="transition scale-95 data-open:scale-100">x</div>))
        # A state-scoped scale-0 (an exit target) is not a bare rest state.
        refute_includes rules_hit(%(<div class="transition data-closed:scale-0">x</div>)),
                        "motion-scale-from-zero"
        # scale-0 WITH opacity-0 is an icon crossfade (invisible at scale-0),
        # not a visible pop - the clipboard copy/check swap.
        refute_includes rules_hit(%(<div class="transition scale-0 opacity-0 data-open:scale-100">x</div>)),
                        "motion-scale-from-zero"
      end

      def test_motion_rules_are_inert_without_a_declared_transition
        # duration/ease/scale alone do nothing without a transition.
        assert_empty rules_hit(%(<div class="duration-1000 ease-in scale-0">x</div>))
        # A continuous animation loop is exempt: the floor governs
        # transitions, not keyframe loops (a blinking caret, a spinner, a
        # pulse legitimately run long/linear).
        assert_empty rules_hit(%(<div class="animate-caret-blink duration-1000">x</div>))
        assert_empty rules_hit(%(<div class="animate-spin duration-1000 ease-linear">x</div>))
      end

      def test_motion_class_findings_is_reusable_for_the_theme_self_audit
        findings = DesignLint.motion_class_findings(%w[transition ease-in data-open:duration-700], 42)

        assert_equal %w[motion-duration-ceiling motion-ease-in], findings.map(&:rule).sort
        assert(findings.all? { |finding| finding.line == 42 })
      end

      # transition-all is a REPORT-ONLY advisory, never an enforced rule (it
      # is pervasive in the upstream-ported theme layer); `lint` must never
      # emit it, and it is not in the RULES registry.
      def test_transition_all_is_advisory_only_not_an_enforced_rule
        refute_includes rules_hit(%(<div class="transition-all hover:bg-muted">x</div>)),
                        "motion-transition-all"
        refute_includes DesignLint::RULES.keys, "motion-transition-all"

        advisory = DesignLint.transition_all_advisory(%w[hover:transition-all bg-muted], 7)

        assert_equal ["motion-transition-all"], advisory.map(&:rule)
        assert_equal 7, advisory.first.line
        assert_empty DesignLint.transition_all_advisory(%w[transition-colors], 1)
      end

      def test_exact_scale_values_get_the_scale_spelling
        finding = DesignLint.lint(%(<div class="w-[200px]">x</div>)).first

        assert_match(/is the scale value w-50 - use the scale spelling/, finding.message)
      end

      def test_gradient_off_token
        assert_red_green("gradient-off-token",
                         red: %(<div class="bg-gradient-to-r from-purple-500 to-blue-500">x</div>),
                         green: %(<div class="bg-primary text-primary-foreground">x</div>))
      end

      def test_heading_skip
        assert_red_green("heading-skip",
                         red: "<h1>Title</h1><h3>Skipped</h3>",
                         green: "<h1>Title</h1><h2>Section</h2><h3>Sub</h3>")
      end

      def test_center_everything
        centered = %(<p class="text-center">x</p>)

        assert_red_green("center-everything",
                         red: "<div>#{centered * 3}</div>",
                         green: "<div class='text-center'><h1>Hero</h1>#{centered}</div>")
      end

      def test_centered_cells_and_controls_never_count
        # A calendar month: dozens of centered gridcells are correct design.
        cell = %(<div role="gridcell" class="text-center"><button class="text-center">1</button></div>)
        green = %(<div role="grid">#{cell * 40}</div>)

        refute_includes rules_hit(green), "center-everything"
      end

      def test_shadow_stack
        assert_red_green("shadow-stack",
                         red: %(<div class="shadow-lg"><div class="shadow-sm">x</div></div>),
                         green: %(<div class="shadow-lg"><div class="shadow-none border">x</div></div>))
      end

      def test_findings_carry_file_line_and_fix_naming_messages
        findings = DesignLint.lint("<h1>a</h1>\n<h4>b</h4>", file: "app/views/home.html.erb")
        finding = findings.first

        assert_equal "app/views/home.html.erb", finding.file
        assert_equal 2, finding.line
        assert_equal :warning, finding.severity
        assert_match(/insert h2 or demote/, finding.message)
      end

      # --- DOM tier ------------------------------------------------------

      def dom_lint(html, styles_by_selector, context: {})
        doc = Nokogiri::HTML5.fragment(html)
        styles = lambda do |el|
          styles_by_selector.find { |selector, _| el.matches?(selector) }&.last ||
            { "font-size" => "16px", "background-color" => "rgba(0, 0, 0, 0)" }
        end
        DesignLint.lint_dom(doc: doc, styles: styles, context: context).map(&:rule)
      end

      def test_type_scale_monotony
        html = "<main>#{"<p>copy</p>" * 5}<h1>title</h1></main>"
        flat = { "p, h1, main" => { "font-size" => "16px" } }
        varied = { "h1" => { "font-size" => "30px" }, "p, main" => { "font-size" => "16px" } }

        assert_includes dom_lint(html, flat), "type-scale-monotony"
        refute_includes dom_lint(html, varied), "type-scale-monotony"
      end

      def test_typeset_prose_is_exempt_from_type_scale_monotony
        # Typeset sizes prose via em-derived nested :where() rules
        # the static renderer cannot compute - bare elements at one computed
        # size are the pattern there, not the slop.
        prose = "#{"<p>copy</p>" * 5}<h1>title</h1>"
        html = %(<main><div class="typeset typeset-docs">#{prose}</div></main>)
        flat = { "p, h1, main, div" => { "font-size" => "16px" } }

        refute_includes dom_lint(html, flat), "type-scale-monotony"
      end

      def test_adjacent_same_surface
        html = %(<div class="wrap"><section class="a">x</section><section class="b">y</section></div>)
        same = { "section" => { "background-color" => "oklch(1 0 0)" },
                 ".wrap" => { "gap" => "0px", "background-color" => "rgba(0,0,0,0)" } }
        separated = { "section.a" => { "background-color" => "oklch(1 0 0)", "border-width" => "1px" },
                      "section.b" => { "background-color" => "oklch(1 0 0)" },
                      ".wrap" => { "gap" => "0px", "background-color" => "rgba(0,0,0,0)" } }

        assert_includes dom_lint(html, same), "adjacent-same-surface"
        refute_includes dom_lint(html, separated), "adjacent-same-surface"
      end

      def test_contrast_adjacent_surfaces
        html = %(<div class="wrap"><section class="a">x</section><section class="b">y</section></div>)
        near = { "section.a" => { "background-color" => "oklch(1 0 0)" },
                 "section.b" => { "background-color" => "oklch(0.99 0 0)" },
                 ".wrap" => { "gap" => "0px", "background-color" => "rgba(0,0,0,0)" } }
        distinct = { "section.a" => { "background-color" => "oklch(1 0 0)" },
                     "section.b" => { "background-color" => "oklch(0.85 0 0)" },
                     ".wrap" => { "gap" => "0px", "background-color" => "rgba(0,0,0,0)" } }

        assert_includes dom_lint(html, near), "contrast-adjacent"
        refute_includes dom_lint(html, distinct), "contrast-adjacent"
      end

      def test_stock_theme_nudge
        hit = dom_lint("<div></div>", {}, context: { design_md_present: true, overrides_present: false })
        applied = dom_lint("<div></div>", {}, context: { design_md_present: true, overrides_present: true })

        assert_includes hit, "stock-theme-nudge"
        refute_includes applied, "stock-theme-nudge"
      end

      def test_mixed_status_weight_in_one_table
        red = <<~HTML
          <table>
            <tr><td><span data-slot="badge" data-variant="success">Fulfilled</span></td></tr>
            <tr><td><span data-slot="badge" data-variant="default">Overdue</span></td></tr>
          </table>
        HTML
        green = <<~HTML
          <table>
            <tr><td><span data-slot="badge" data-variant="success">Fulfilled</span></td></tr>
            <tr><td><span data-slot="badge" data-variant="warning">Processing</span></td></tr>
            <tr><td><span data-slot="badge" data-variant="destructive">Failed</span></td></tr>
            <tr><td><span data-slot="badge" data-variant="outline">Refunded</span></td></tr>
          </table>
        HTML

        assert_red_green("mixed-status-weight", red: red, green: green)
      end

      def test_mixed_status_weight_scopes_per_table
        separate = <<~HTML
          <table><tr><td><span data-slot="badge" data-variant="default">Failed</span></td></tr></table>
          <table><tr><td><span data-slot="badge" data-variant="success">Paid</span></td></tr></table>
        HTML

        refute_includes rules_hit(separate), "mixed-status-weight",
                        "solid and soft in DIFFERENT tables are two consistent sets"
      end

      # --- tranche 2: copy/composition tells -----------------------------

      def test_em_dash_overuse
        prose = "We build tools — fast ones — for teams — everywhere — always — now. " * 2
        red = "<p>#{prose}</p>"
        green = "<p>We build fast tools for teams. One aside — that is fine. #{"filler words " * 10}</p>"

        assert_red_green("em-dash-overuse", red: red, green: green)
      end

      def test_em_dash_ignores_code_samples
        code = "<pre>#{"a — b — c — d — e — f\n" * 3}</pre><p>#{"plain copy here " * 8}</p>"

        refute_includes rules_hit(code), "em-dash-overuse", "em dashes in code are content, not prose"
      end

      def test_marketing_buzzword
        red = "<p>Streamline your workflow with our enterprise-grade, all-in-one platform " \
              "and take shipping to the next level. #{"more words " * 8}</p>"
        green = "<p>Renders components on the server and checks the result. #{"plain detail " * 10}</p>"

        assert_red_green("marketing-buzzword", red: red, green: green)
      end

      def test_aphoristic_cadence
        red = "<p>Not a framework. A contract. Not a wrapper. A rewrite. " \
              "No config. Just results. #{"context words " * 10}</p>"
        green = "<p>It is not a framework replacement; it layers on top of Rails. #{"detail " * 12}</p>"

        assert_red_green("aphoristic-cadence", red: red, green: green)
      end

      def test_numbered_section_markers
        red = "<div><span>01</span> Plan <span>02</span> Build <span>03</span> Ship " \
              "#{"filler copy words here " * 5}</div>"
        green = "<p>3 steps, 12 components, 2 gems - shipped in 4 weeks. #{"prose " * 15}</p>"

        assert_red_green("numbered-section-markers", red: red, green: green)
      end

      def test_repeated_section_kickers
        kicker = %(<p class="uppercase tracking-widest text-xs">Features</p><h2>One</h2>)
        red = "<section>#{kicker * 3}</section>"
        green = "<section>#{kicker}<h2>Two</h2><h2>Three</h2></section>"

        assert_red_green("repeated-section-kickers", red: red, green: green)
      end

      def test_repeated_section_kickers_skips_nav_chrome
        item = %(<span class="uppercase tracking-wide">Docs</span><h2 class="sr-only">Section</h2>)
        nav = "<nav>#{item * 3}</nav>"

        refute_includes rules_hit(nav), "repeated-section-kickers", "nav chrome never counts"
      end

      def test_hero_eyebrow_chip
        red = %(<p class="uppercase tracking-widest text-xs">New for 2026</p><h1>The headline</h1>)
        green = %(<span data-slot="badge" data-variant="default" class="uppercase tracking-wide">New</span>) +
                %(<h1>The headline</h1>)

        assert_red_green("hero-eyebrow-chip", red: red, green: green)
      end

      def test_oversized_h1
        long = "A very long headline that keeps going well past forty characters total"

        assert_red_green("oversized-h1",
                         red: %(<h1 class="text-8xl font-semibold">#{long}</h1>),
                         green: %(<h1 class="text-8xl font-semibold">Ship faster</h1>))
      end

      # --- tranche 3: the craft floor ------------------------------------

      def test_undersized_ui_text_from_classes_and_inline_styles
        assert_red_green("undersized-ui-text",
                         red: %(<span class="text-[10px] uppercase tracking-wide">New</span>),
                         green: %(<span class="text-xs uppercase tracking-wide">New</span>))
        assert_red_green("undersized-ui-text",
                         red: %(<small style="font-size: 0.6rem">fine print</small>),
                         green: %(<small style="font-size: 11px">at the floor</small>))
        # A variant-scoped size counts; an under-floor token is one finding,
        # the floor's, never a second off-scale one.
        assert_includes rules_hit(%(<span class="md:text-[9px]">x</span>)), "undersized-ui-text"
        assert_equal ["undersized-ui-text"], rules_hit(%(<span class="text-[10px]">x</span>))
      end

      # --- a symbol or an emoji standing in for an icon ---

      def test_a_symbol_that_is_all_an_element_holds_is_a_glyph_icon
        [%(<button class="rounded-md p-1">☰</button>), %(<span class="text-gray-400">⌄</span>),
         %(<div><span>✓</span> Show archived</div>), %(<p>★★★★☆</p>),
         %(<button aria-label="Close">✕</button>)].each do |red|
          assert_includes rules_hit(red), "glyph-icon", red
        end
      end

      def test_a_symbol_that_leads_or_trails_the_words_is_a_glyph_icon
        [%(<div>✦ Assistant is thinking…</div>), %(<span>Invoice ↕</span>), %(<a href="/pricing">Learn more →</a>),
         %(<summary>Products ▾</summary>)].each do |red|
          assert_includes rules_hit(red), "glyph-icon", red
        end
      end

      # Keys are text wherever a shortcut is written out, a symbol between
      # words is prose, and what a helper is handed is not text here.
      def test_keys_prose_code_and_ruby_are_not_glyph_icons
        [%(<p>Press ⌘K to search, ⇧⏎ for a new line</p>), %(<kbd>↑</kbd>), %(<code>brand → primary</code>),
         %(<p>The import maps brand → primary and keeps the rest</p>), %(<pre>→ done</pre>),
         %(<p>© 2026 Acme™, 5 × 3 seats</p>), %(<%= poetry_link(href: "/jobs") { "careers ↗" } %>),
         %(<%= poetry_kbd { "⌘K" } %>)].each do |green|
          refute_includes rules_hit(green), "glyph-icon", green
        end
      end

      # An emoji is content more often than not, so it counts in one place:
      # alone in a control that says nothing else of itself.
      def test_an_emoji_counts_only_as_a_controls_whole_name
        [%(<button>📁</button>), %(<a href="/search">🔍</a>), %(<summary>⚙️</summary>),
         %(<button>×</button>)].each do |red|
          assert_includes rules_hit(red), "glyph-icon", red
        end
        [%(<span>👍</span><span>🎉</span>), %(<button aria-label="Open files">📁</button>),
         %(<button title="Search">🔍</button>), %(<button>📁 Files</button>), %(<p>Shipped 🚀</p>),
         %(<div class="text-xl">📁</div>)].each do |green|
          refute_includes rules_hit(green), "glyph-icon", green
        end
      end

      def test_a_glyph_icon_names_the_symbol_and_how_to_find_the_icon
        known = DesignLint.lint(%(<button>☰</button>)).find { |finding| finding.rule == "glyph-icon" }
        unknown = DesignLint.lint(%(<span>☂</span>)).find { |finding| finding.rule == "glyph-icon" }

        assert_includes known.message, %("☰" stands in for an icon)
        assert_includes known.message, %(find_icon "menu", or bin/rails "poetry:icons[menu]")
        assert_includes unknown.message, %(find_icon, or bin/rails "poetry:icons[...]", by what it means)
        assert_equal :warning, known.severity
      end

      def test_an_element_is_reported_once_however_many_symbols_it_holds
        findings = DesignLint.lint(%(<p>✓ Paid ✓</p>\n<p>Late ⚠</p>)).select { |finding| finding.rule == "glyph-icon" }

        assert_equal [1, 2], findings.map(&:line)
      end

      def test_blinking_cursor_glyph_and_bar
        assert_red_green("blinking-cursor",
                         red: %(<h1 class="text-5xl">Build faster<span class="animate-pulse">|</span></h1>),
                         green: %(<h1 class="text-5xl">Build faster</h1><p class="animate-pulse">Loading</p>))
        bar = %(<span class="ml-1 inline-block h-8 w-0.5 animate-caret-blink bg-current"></span>)

        assert_red_green("blinking-cursor",
                         red: %(<h1>Ship#{bar}</h1>),
                         green: %(<div data-slot="input-otp-slot"><div class="w-px animate-caret-blink"></div></div>))
      end

      def test_content_hidden_at_rest_hover_only_or_never
        assert_red_green("content-hidden-at-rest",
                         red: %(<div class="opacity-0 group-hover:opacity-100"><button>Delete</button></div>),
                         green: %(<div class="opacity-0 group-hover:opacity-100 group-focus-within:opacity-100">) +
                                %(<button>Delete</button></div>))
        assert_red_green("content-hidden-at-rest",
                         red: %(<p class="translate-y-4 opacity-0 transition">Revealed on scroll</p>),
                         green: %(<div class="opacity-0 data-open:opacity-100">menu</div>))
        # The sanctioned shapes: a native control over a styled one, a
        # decorative crossfade glyph, an empty element.
        green = <<~HTML
          <input class="absolute inset-0 opacity-0" type="file">
          <span class="scale-0 opacity-0 transition-all" aria-hidden="true"><svg viewBox="0 0 24 24"></svg></span>
          <span class="absolute opacity-0"></span>
        HTML

        refute_includes rules_hit(green), "content-hidden-at-rest"
      end

      def test_radial_halo_gradient_glow_and_blob
        assert_red_green("radial-halo",
                         red: %(<div class="bg-[radial-gradient(circle_at_top,oklch(0.6_0.2_280),#0000)]">x</div>),
                         green: %(<div class="bg-muted">x</div>))
        assert_red_green("radial-halo",
                         red: %(<div class="shadow-[0_0_40px_rgba(99,102,241,.5)]">x</div>),
                         green: %(<div class="shadow-lg ring-2 ring-ring">x</div>))
        assert_red_green("radial-halo",
                         red: %(<div class="absolute -z-10 h-72 w-72 rounded-full bg-primary/30 blur-3xl"></div>),
                         green: %(<div class="h-72 w-72 rounded-full bg-primary/30"></div>))
        # bg-radial is the halo, never a second gradient finding.
        assert_equal ["radial-halo"], rules_hit(%(<div class="bg-radial from-primary/40 to-transparent">x</div>))
      end

      def test_rules_registry_documents_every_rule_with_a_rationale
        assert_equal 28, DesignLint::RULES.size
        DesignLint::RULES.each do |id, (tier, rationale)|
          assert_includes %i[ast dom], tier, id
          assert_operator rationale.to_s.length, :>=, 15,
                          "#{id} must state the design discipline it enforces"
        end
      end
    end
  end
end
