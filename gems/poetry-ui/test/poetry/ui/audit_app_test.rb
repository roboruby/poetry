# frozen_string_literal: true

require "test_helper"
require "timeout"
require "tmpdir"
require "herb"
require "herb/analysis/render_analyzer"

module Poetry
  module Ui
    # The audit over a small app written for it: every list and count it
    # works out itself, against files whose content is known. AuditTest
    # reads the dummy app, which holds no partial and no broken file.
    class AuditAppTest < ActiveSupport::TestCase
      INDEX = "app/views/posts/index.html.erb"
      FILES = {
        INDEX => <<~'ERB',
          <h1 class="text-[13px] text-[15px] text-[17px] text-[#ff0000]">Posts</h1>
          <%= poetry_button(variant: :outline) { "New" } %>
          <%= poetry_button(variant: :nope) { "Bad" } %>
          <%= render "row" %>
          <%= render "missing" %>
          <%= render partial_name %>
          <%= render "shared/#{kind}" %>
          <%= link_to "All", posts_path %>
          <%= link_to "Page two", "/posts?page=2" %>
          <%= form_with url: "/posts" do |form| %><% end %>
          <%= link_to "Gone", "/nowhere" %>
          <%= link_to "Edit", "/item" %>
        ERB
        "app/views/posts/_row.html.erb" => "<%= poetry_badge { \"New\" } %>\n<%= render \"posts/cell\" %>\n",
        "app/views/posts/_cell.html.erb" =>
          "<%= poetry_badge { \"x\" } %>\n<%= poetry_separator %>\n<%= render \"posts/row\" %>\n",
        "app/views/posts/_orphan.html.erb" => "<p>nothing renders this</p>\n",
        "app/views/posts/_broken.html.erb" => "<p>caf\xE9</p>\n".b,
        "app/views/shared/_note.html.erb" => "<p>reached by a name with an interpolation</p>\n",
        "app/views/user_mailer/welcome.html.erb" => "<p class=\"text-[11px]\">Welcome</p>\n",
        "app/helpers/posts_helper.rb" =>
          "module PostsHelper\n  FLASH_ICONS = { notice: \"definitely-not-an-icon\" }.freeze\nend\n"
      }.freeze
      ROUTES = [
        { "name" => "posts", "verb" => "GET", "path" => "/posts", "controller" => "posts", "action" => "index" },
        { "name" => nil, "verb" => "POST", "path" => "/posts", "controller" => "posts", "action" => "create" },
        { "name" => "post", "verb" => "GET", "path" => "/posts/:id", "controller" => "posts", "action" => "show" },
        { "name" => "item", "verb" => "PATCH", "path" => "/item", "controller" => "items", "action" => "update" },
        { "name" => nil, "verb" => "DELETE", "path" => "/item", "controller" => "items", "action" => "destroy" }
      ].freeze
      # A renderer that keeps what it is asked to render.
      Renderer = Struct.new(:asked) do
        def render(**given)
          asked << given
          "REPORT"
        end
      end

      setup { @root = app(FILES) }
      teardown { FileUtils.remove_entry(@root) }

      # -- routes ------------------------------------------------------------------

      def test_routes_from_keeps_the_apps_own_routes_that_name_a_controller_and_an_action
        route = Struct.new(:defaults, :name, :verb, :path)
        path = Struct.new(:spec)
        set = Struct.new(:routes).new(
          [route.new({ controller: "posts", action: "index" }, "posts", "GET", path.new("/posts(.:format)")),
           route.new({ controller: "rails/health", action: "show" }, "rails_health_check", "GET", path.new("/up")),
           route.new({ controller: "posts" }, "half", "GET", path.new("/half")),
           route.new({ action: "show" }, "other_half", "GET", path.new("/other"))]
        )

        assert_equal [ROUTES.first], Audit.routes_from(set)
      end

      # -- pages and the render graph ------------------------------------------------

      def test_a_page_counts_the_components_of_every_partial_it_reaches_once_most_used_first
        pages = data["flows"]["pages"]

        assert_equal([ROUTES.first.merge("template" => INDEX)], pages.map { |page| page.except("components") })
        assert_equal([%w[poetry_badge 2], %w[poetry_button 2], %w[poetry_separator 1]],
                     pages.first["components"].map { |row| [row["helper"], row["call_sites"].to_s] })
      end

      def test_a_partial_named_with_no_folder_is_the_one_beside_the_template_that_renders_it
        row = "app/views/posts/_row.html.erb"
        cell = "app/views/posts/_cell.html.erb"

        assert_equal({ INDEX => [row], row => [cell], cell => [row] }, data["flows"]["partials"]["graph"])
      end

      def test_partials_are_listed_as_unused_unresolved_or_dynamic_and_never_guessed
        partials = data["flows"]["partials"]

        assert_equal [{ "partial" => "posts/broken", "file" => "app/views/posts/_broken.html.erb" },
                      { "partial" => "posts/orphan", "file" => "app/views/posts/_orphan.html.erb" }], partials["unused"]
        assert_equal [{ "file" => INDEX, "partial" => "missing", "location" => "5:0" }], partials["unresolved"]
        assert_equal [{ "file" => INDEX, "location" => "6:0" }, { "file" => INDEX, "location" => "7:0" }],
                     partials["dynamic"]
      end

      # -- links ------------------------------------------------------------------------

      def test_a_link_finds_its_route_by_name_by_path_and_by_what_the_call_sends
        edges = data["flows"]["edges"]

        assert_equal([["link_to", "path_helper", "posts_path", "posts", "posts#index"],
                      ["link_to", "literal_path", "/posts?page=2", "posts", "posts#index"],
                      ["form_with", "literal_path", "/posts", nil, "posts#create"],
                      ["link_to", "literal_path", "/nowhere", nil, nil],
                      ["link_to", "literal_path", "/item", "item", "items#update"]],
                     edges.map { |edge| edge.values_at("call", "kind", "target", "route", "to") })
        assert_equal [INDEX], edges.map { |edge| edge["file"] }.uniq
      end

      def test_only_a_link_that_found_no_route_is_counted_by_its_kind
        flows = data["flows"]

        assert_equal({ "literal_path" => 1 }, flows["unresolved_kinds"])
        nowhere = flows["edges"].select { |edge| edge["target"] == "/nowhere" }

        assert_equal([false], nowhere.map { |edge| edge.key?("to") })
        assert_equal ROUTES, flows["routes"]
      end

      # -- what the check and the design tier find ------------------------------------------

      def test_findings_come_from_templates_and_ruby_files_under_paths_from_the_apps_root
        health = data["health"]

        assert_equal [%w[icon-declaration app/helpers/posts_helper.rb], ["raw-color", INDEX],
                      ["unknown-variant", INDEX], %w[unreadable app/views/posts/_broken.html.erb]],
                     health["findings"].map { |finding| finding.values_at("rule", "file") }.sort
        assert_equal [1, 3], health.values_at("errors", "warnings")
      end

      def test_the_design_tier_reads_no_mail_template
        design = data["health"]["design"]

        assert_equal [3, { "off-scale-arbitrary" => 3 }, [INDEX]],
                     [design["warnings"], design["by_rule"], design["findings"].map { |finding| finding["file"] }.uniq]
      end

      # -- the summary ---------------------------------------------------------------------------

      def test_the_summary_counts_what_the_files_hold
        summary = data["summary"]

        assert_equal({ "schema" => 1, "templates" => 7, "ruby_files" => 1,
                       "components" => { "used" => 3, "call_sites" => 5 },
                       "health" => { "errors" => 1, "warnings" => 3, "design_warnings" => 3 },
                       "raw_colors" => { "unique" => 1, "uses" => 1 }, "off_scale" => { "unique" => 4, "uses" => 4 },
                       "font_sizes" => { "distinct" => 4, "max_per_template" => 3, "template" => INDEX },
                       "icons" => { "distinct" => 0, "uses" => 0 },
                       "partials" => { "available" => true, "unused" => 2, "unresolved" => 1, "dynamic" => 2 },
                       "flows" => { "routes" => 5, "pages" => 1, "edges" => 5, "resolved" => 4, "unresolved" => 1 } },
                     summary.except("generated_at", "app", "coverage", "files"))
      end

      def test_the_summary_names_the_app_the_hour_in_utc_and_the_five_files
        summary = data["summary"]

        assert_equal File.basename(@root), summary["app"]
        assert_match(/\A\d{4}-\d\d-\d\dT\d\d:\d\d:\d\dZ\z/, summary["generated_at"])
        assert_equal %w[summary.json inventory.json health.json flows.json report.html].map { |name|
          ".poetry/audit/#{name}"
        },
                     summary["files"]
      end

      def test_the_summary_text_says_each_count_on_its_line
        lines = audit.tap { |made| quietly { made.run } }.summary_text.lines.map(&:chomp)

        assert_equal "poetry:audit: #{File.basename(@root)} - 7 templates, 1 Ruby files", lines.first
        assert_equal ["  health      1 check errors, 3 warnings, 3 design warnings",
                      "  paint       1 raw colors (1 uses), 4 off-scale lengths (4 uses), 4 font sizes app-wide " \
                      "(most in one template: 3)",
                      "  icons       0 names across 0 uses",
                      "  partials    2 with no static render site, 1 renders naming no file, 2 dynamic renders",
                      "  flows       5 routes, 1 with a template; 5 edges, 4 resolved to a route, 1 recorded by kind"],
                     lines.last(5)
      end

      def test_an_app_with_no_font_size_names_no_busiest_template
        bare = app("app/views/pages/home.html.erb" => "<p>Hello</p>\n")
        made = Audit.new(root: bare, catalog: CheckCatalog.build(root: bare))
        said = made.summary_text.lines.map(&:chomp)

        assert_equal({ "distinct" => 0, "max_per_template" => 0, "template" => nil },
                     made.data["summary"]["font_sizes"])
        assert_includes said, "  paint       0 raw colors (0 uses), 0 off-scale lengths (0 uses), 0 font sizes app-wide"
      ensure
        FileUtils.remove_entry(bare)
      end

      # -- writing ----------------------------------------------------------------------------------

      def test_write_runs_an_audit_not_yet_run_into_a_folder_not_yet_there
        made = audit(renderer: Renderer.new([]))
        files = quietly { made.write(File.join(@root, "tmp/deep/audit")) }

        assert_equal(%w[summary.json inventory.json health.json flows.json report.html], files.map do |file|
          file.basename.to_s
        end)
        assert_equal ["REPORT", 7], [files.last.read, JSON.parse(files.first.read)["templates"]]
      end

      def test_an_audit_already_run_is_not_run_again_to_be_written_or_summed_up
        made = audit(renderer: Renderer.new([]))
        ran = quietly { made.run }
        made.write(File.join(@root, "out"))
        made.summary_text

        assert_same ran, made.data
      end

      def test_the_renderer_given_is_handed_the_data_and_the_stylesheet_read_from_its_path
        File.write(File.join(@root, "app.css"), "body{color:red}")
        renderer = Renderer.new([])
        made = audit(renderer: renderer, compiled_css: File.join(@root, "app.css"))
        quietly { made.write(File.join(@root, "out")) }

        assert_equal [{ template: "poetry/ui/audit/report", layout: false,
                        assigns: { audit: made.data, stylesheet: "body{color:red}" } }], renderer.asked
      end

      def test_a_stylesheet_that_is_not_there_or_not_given_is_none
        asked = [{ compiled_css: File.join(@root, "missing.css") }, {}].map do |given|
          renderer = Renderer.new([])
          quietly { audit(renderer: renderer, **given).write(File.join(@root, "out")) }
          renderer.asked.first.dig(:assigns, :stylesheet)
        end

        assert_equal [nil, nil], asked
      end

      def test_with_no_renderer_given_the_apps_own_controller_renders_the_report
        ApplicationController.define_singleton_method(:render) { |**| "FROM THE APP" }
        files = quietly { audit.write(File.join(@root, "out")) }

        assert_equal "FROM THE APP", files.last.read
      ensure
        ApplicationController.singleton_class.send(:remove_method, :render)
      end

      # -- an analyzer that fails, and one with no seam ---------------------------------------------------

      def test_partials_that_could_not_be_analyzed_say_why_and_stop_nothing
        made = audit
        analyzed_by(->(*) { raise "no analyzer" }) { made.run }

        assert_equal({ "available" => false, "reason" => "RuntimeError: no analyzer", "unused" => [],
                       "unresolved" => [], "dynamic" => [], "graph" => {} }, made.data["flows"]["partials"])
        assert_equal({ "available" => false, "reason" => "RuntimeError: no analyzer", "unused" => 0,
                       "unresolved" => 0, "dynamic" => 0 }, made.data["summary"]["partials"])
        assert_includes made.summary_text.lines.map(&:chomp), "  partials    not analyzed (RuntimeError: no analyzer)"
      end

      def test_an_analyzer_with_no_seam_for_templates_read_here_runs_its_own_walk
        orphan = File.join(@root, "app/views/posts/_orphan.html.erb")
        made = audit
        walker = Struct.new(:analyze).new(walk(unused: [["posts/orphan", orphan]]))
        analyzed_by(->(*) { walker }) { made.run }

        assert_equal [true, [{ "partial" => "posts/orphan", "file" => "app/views/posts/_orphan.html.erb" }]],
                     made.data["flows"]["partials"].values_at("available", "unused")
      end

      # The analyzer's calls are of four kinds: named, named and flagged
      # dynamic, with no name, and named but on its own list of dynamic ones.
      def test_only_a_named_render_not_flagged_dynamic_is_an_edge_and_both_kinds_of_dynamic_are_listed
        index = File.join(@root, INDEX)
        calls = [{ file: index, partial: "row", location: "4:0" },
                 { file: index, partial: "posts/row", dynamic: true, location: "5:0" },
                 { file: index, location: "6:0" },
                 { file: index, partial: "posts/kind", location: "7:0" }]
        made = audit
        walker = Struct.new(:analyze).new(walk(render_calls: calls, dynamic_calls: [calls.last]))
        analyzed_by(->(*) { walker }) { made.run }
        partials = made.data["flows"]["partials"]

        assert_equal({ INDEX => ["app/views/posts/_row.html.erb"] }, partials["graph"])
        assert_equal [{ "file" => INDEX, "partial" => "posts/row", "location" => "5:0" },
                      { "file" => INDEX, "partial" => "posts/kind", "location" => "7:0" }], partials["dynamic"]
      end

      private

      # A folder holding those files, by its real path.
      def app(files)
        root = File.realpath(Dir.mktmpdir("poetry-audit-app"))
        files.each do |path, content|
          FileUtils.mkdir_p(File.dirname(File.join(root, path)))
          File.binwrite(File.join(root, path), content)
        end
        root
      end

      # An audit of the app, not yet run.
      def audit(**)
        Audit.new(root: @root, catalog: CheckCatalog.build(root: @root), routes: ROUTES, **)
      end

      # What the audit works out, once for a test.
      def data
        @data ||= quietly { audit.run }
      end

      # What an analyzer's own walk hands back, with the app's one partial known.
      def walk(render_calls: [], dynamic_calls: [], unused: [])
        result = Struct.new(:render_calls, :dynamic_calls, :partial_files, :unresolved, :unused, :view_root)
        result.new(render_calls, dynamic_calls, { "posts/row" => File.join(@root, "app/views/posts/_row.html.erb") },
                   [], unused, File.join(@root, "app/views"))
      end

      # The block's value, without what the analyzer says of the file it
      # cannot parse, and within half a minute: two partials here render
      # each other, and a walk that forgot where it has been would not end.
      def quietly(&)
        value = nil
        capture_io { value = Timeout.timeout(30, &) }
        value
      end

      # The block, with Herb's analyzer built by the callable given.
      def analyzed_by(builder, &)
        Herb::Analysis::RenderAnalyzer.define_singleton_method(:new, &builder)
        quietly(&)
      ensure
        Herb::Analysis::RenderAnalyzer.singleton_class.send(:remove_method, :new)
      end
    end
  end
end
