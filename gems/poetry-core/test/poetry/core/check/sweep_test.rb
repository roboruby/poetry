# frozen_string_literal: true

require "test_helper"
require "open3"

module Poetry
  module Core
    module Check
      # One run of the check over an app's files, in an app made for each
      # test: the files a list of paths names, the run set against a
      # revision, and the findings that belong to the whole app.
      class SweepTest < Minitest::Test
        CATALOG = Catalog.new(
          { "poetry/ui/button" => { "options" => [{ "name" => "label" }],
                                    "styles" => [{ "name" => "variant", "variants" => %w[default ghost] }] } }
        )
        BAD = %(<%= poetry_button(variant: :nope, label: "Pay") %>\n)
        RAW = %(<div class="bg-red-500">x</div>\n)

        def setup
          @root = Pathname(Dir.mktmpdir("sweep")).realpath
        end

        def teardown
          FileUtils.remove_entry(@root)
        end

        def write(name, text)
          path = @root.join(name)
          path.dirname.mkpath
          path.write(text)
          path.to_s
        end

        def git(*arguments)
          out, status = Open3.capture2e("git", *arguments, chdir: @root.to_s)
          raise "git #{arguments.join(" ")} failed: #{out}" unless status.success?
        end

        def commit
          git "init", "-q"
          git "config", "user.email", "test@example.invalid"
          git "config", "user.name", "Test"
          git "config", "commit.gpgsign", "false"
          # Git looks after a repository in the background once it is committed to,
          # and the folder is removed when the test ends.
          git "config", "maintenance.auto", "false"
          git "add", "-A"
          git "commit", "-q", "-m", "a commit"
        end

        def sweep(**) = Sweep.new(root: @root, catalog: CATALOG, **)

        def rules(result) = result.findings.map(&:rule)

        # --- the files a list of paths names ---

        def test_no_path_is_the_apps_templates_and_its_ruby
          view = write("app/views/orders/index.html.erb", RAW)
          part = write("app/components/tile_component.html.erb", RAW)
          ruby = write("app/models/order.rb", "class Order; end\n")
          write("lib/elsewhere.rb", "x = 1\n")
          write("app/views/orders/index.text.erb", "text")
          files, unmatched = sweep.expand

          assert_equal [part, view, ruby].sort, files.sort
          assert_empty unmatched
        end

        def test_a_path_is_a_file_of_the_app_or_a_glob_and_one_that_names_nothing_is_said
          view = write("app/views/orders/index.html.erb", RAW)
          show = write("app/views/orders/show.html.erb", RAW)
          files, unmatched = Sweep.files(root: @root, paths: ["app/views/orders/index.html.erb", show,
                                                              "app/views/**/*.erb", "app/views/none.html.erb"])

          assert_equal [view, show], files
          assert_equal ["app/views/none.html.erb"], unmatched
          assert_equal [__FILE__], Sweep.outside(root: @root, files: [view, __FILE__])
        end

        # No file's name holds a NUL byte, and Ruby raises when asked for one.
        def test_a_path_that_holds_a_nul_byte_names_nothing
          view = write("app/views/orders/index.html.erb", RAW)
          files, unmatched = Sweep.files(root: @root,
                                         paths: ["app/views/\u0000.erb", "app/views/orders/index.html.erb"])

          assert_equal [[view], ["app/views/\u0000.erb"]], [files, unmatched]
        end

        # --- one run ---

        def test_a_run_reads_the_named_files_and_counts_what_it_found
          bad = write("app/views/orders/index.html.erb", BAD + RAW)
          write("app/views/orders/show.html.erb", BAD)
          result = sweep.run(files: [bad], app: false)

          assert_equal %w[unknown-variant raw-color], rules(result)
          assert_equal [bad], result.files
          assert_equal [1, 1, 0], [result.errors, result.warnings, result.known]
          refute_predicate result, :passed?
          assert_nil result.revision
        end

        def test_a_run_with_no_files_named_sweeps_the_app
          write("app/views/orders/index.html.erb", BAD)
          write("app/views/orders/show.html.erb", RAW)

          assert_equal %w[raw-color unknown-variant], rules(sweep.run).sort
        end

        def test_a_run_set_against_a_revision_marks_the_warnings_that_were_there
          view = write("app/views/orders/index.html.erb", RAW)
          commit
          File.write(view, %(#{RAW}<p class="text-blue-600">y</p>\n#{BAD}))
          result = sweep.run(files: [view], since: "HEAD", app: false)

          assert_equal "HEAD", result.revision
          assert_equal [1, 1, 1], [result.errors, result.warnings, result.known]
          assert_equal %w[unknown-variant raw-color], result.listed.map(&:rule).sort.reverse
          assert_includes result.listed.map(&:message).join, "text-blue-600"
        end

        def test_a_run_of_what_changed_reads_the_edited_and_the_untracked_alone
          edited = write("app/views/orders/index.html.erb", RAW)
          write("app/views/orders/show.html.erb", BAD)
          commit
          File.write(edited, RAW + RAW)
          fresh = write("app/views/orders/new.html.erb", BAD)
          result = sweep.run(changed: true)

          assert_equal [edited, fresh].sort, result.files.sort
          assert_equal "HEAD", result.revision
          assert_equal 0, result.known, "changed alone lists every warning: nothing was set against the revision"
        end

        def test_a_run_of_what_changed_with_nothing_changed_is_empty_and_asks_the_app_nothing
          write("app/views/orders/index.html.erb", BAD)
          write("config/component_registry.yml", "not a registry\n")
          commit
          result = sweep.run(changed: true)

          assert_empty result.files
          assert_empty result.findings
          assert_predicate result, :passed?
        end

        def test_a_revision_that_is_not_one_stops_the_run
          write("app/views/orders/index.html.erb", RAW)

          assert_raises(ArgumentError) { sweep.run(since: "--output=x") }
        end

        def test_the_taste_tier_is_added_on_request_and_leaves_mail_alone
          page = %(<div class="bg-gradient-to-r from-purple-500 to-pink-500 p-4">x</div>\n)
          view = write("app/views/orders/index.html.erb", page)
          mail = write("app/views/order_mailer/receipt.html.erb", page)
          plain = sweep.run(files: [view], app: false).findings.size
          taste = sweep.run(files: [view], design: true, app: false).findings.size
          mailed = sweep.run(files: [mail], design: true, app: false).findings.size

          assert_operator taste, :>, plain
          assert_equal sweep.run(files: [mail], app: false).findings.size, mailed
        end

        # --- the findings of the whole app ---

        def test_a_run_of_the_whole_app_says_a_committed_registry_is_not_one
          write("app/views/orders/index.html.erb", RAW)
          write("config/component_registry.yml", "not a registry\n")

          assert_equal %w[raw-color registry-invalid], rules(sweep.run)
          assert_equal %w[raw-color], rules(sweep.run(app: false))
          assert_equal Registry::RELATIVE_PATH, sweep.run.findings.last.file
        end

        def test_the_tiers_a_caller_hands_over_are_asked_with_the_apps_root
          write("app/views/orders/index.html.erb", RAW)
          asked = []
          tier = lambda do |root|
            asked << root
            [Finding.new(rule: "preflight-missing", severity: :warning, message: "no floor", file: "app.css")]
          end

          assert_equal %w[raw-color preflight-missing], rules(sweep(tiers: [tier]).run)
          assert_equal [@root], asked
          assert_equal %w[raw-color], rules(sweep(tiers: [tier]).run(app: false))
        end

        def test_the_gems_templates_are_compiled_by_a_run_of_the_whole_app_and_their_roots_asked_for_then
          write("app/views/orders/index.html.erb", RAW)
          gem_root = Pathname(Dir.mktmpdir("shipped")).realpath
          gem_root.join("app/components/poetry/ui/tile").mkpath
          gem_root.join("app/components/poetry/ui/tile/component.html.erb").write("<div></div>\n")
          asked = 0
          shipped = lambda do
            asked += 1
            [gem_root, @root]
          end
          one = sweep(compile: Compile.tier, shipped: shipped)
          one.run(files: [@root.join("app/views/orders/index.html.erb").to_s], app: false)

          assert_equal 0, asked, "a run of named files never asks for the gems' roots"
          assert_equal %w[raw-color], rules(one.run)
          assert_equal 1, asked
        ensure
          FileUtils.remove_entry(gem_root) if gem_root
        end
      end
    end
  end
end
