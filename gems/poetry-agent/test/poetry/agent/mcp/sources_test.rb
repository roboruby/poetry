# frozen_string_literal: true

require "test_helper"
require "tmpdir"
require "fileutils"

module Poetry
  module Agent
    # A server lives as long as an agent's session, and the app changes
    # under it. What this file proves: the watched files report a change
    # once, a running server takes a component the app's registry gained,
    # an unchanged registry is never read twice, and a registry that stops
    # parsing leaves the last read in place.
    class MCPSourcesTest < Minitest::Test
      BADGE = <<~YAML
        components:
          demo/badge:
            class_name: Demo::Badge::Component
            helper: demo_badge
            description: A demo badge label.
            styles: []
            options: []
            slots: []
      YAML
      PILL = <<-YAML
  demo/pill:
    class_name: Demo::Pill::Component
    helper: demo_pill
    description: A demo pill.
    styles: []
    options: []
    slots: []
      YAML

      def app
        Dir.mktmpdir("host-app") do |root|
          FileUtils.mkdir_p(File.join(root, "config"))
          yield root, File.join(root, "config/component_registry.yml")
        end
      end

      def tool(server, name, arguments = {})
        server.handle("jsonrpc" => "2.0", "id" => 1, "method" => "tools/call",
                      "params" => { "name" => name, "arguments" => arguments })
              .dig("result", "content", 0, "text")
      end

      # A rewrite inside one tick of the clock still counts: the size moves.
      def rewrite(path, content)
        File.write(path, content)
        File.utime(Time.now, Time.now + 2, path)
      end

      # --- the watched files ---

      def test_a_change_is_reported_once
        app do |root, registry|
          File.write(registry, BADGE)
          sources = MCP::Sources.new(roots: [], app_root: root)

          refute_predicate sources, :changed?, "nothing moved since the sources were built"
          rewrite(registry, BADGE + PILL)

          assert_predicate sources, :changed?
          refute_predicate sources, :changed?, "the same change is not reported twice"
        end
      end

      def test_a_registry_committed_for_the_first_time_and_one_removed_are_both_changes
        app do |root, registry|
          sources = MCP::Sources.new(roots: [], app_root: root)
          File.write(registry, BADGE)

          assert_predicate sources, :changed?, "the app's first registry"
          File.delete(registry)

          assert_predicate sources, :changed?, "a registry taken away"
        end
      end

      def test_the_apps_component_and_helper_sources_are_watched_and_nothing_else_is
        app do |root, _registry|
          FileUtils.mkdir_p(File.join(root, "app/components/demo"))
          FileUtils.mkdir_p(File.join(root, "app/helpers"))
          FileUtils.mkdir_p(File.join(root, "app/models"))
          sources = MCP::Sources.new(roots: [], app_root: root)

          File.write(File.join(root, "app/models/order.rb"), "class Order; end\n")

          refute_predicate sources, :changed?, "a model is not something the server reads"
          File.write(File.join(root, "app/components/demo/pill.rb"), "module Demo; end\n")

          assert_predicate sources, :changed?, "a component source"
          File.write(File.join(root, "app/helpers/poetry_pagy_helper.rb"), "module PoetryPagyHelper; end\n")

          assert_predicate sources, :changed?, "a helper source"
        end
      end

      def test_a_gem_roots_controllers_manifest_is_watched
        Dir.mktmpdir("gem-root") do |gem_root|
          FileUtils.mkdir_p(File.join(gem_root, "config"))
          manifest = File.join(gem_root, "config/controllers_manifest.json")
          File.write(manifest, "{}")
          sources = MCP::Sources.new(roots: [gem_root])

          rewrite(manifest, %({"demo--pill": {}}))

          assert_predicate sources, :changed?
        end
      end

      # --- a running server ---

      def test_a_running_server_takes_a_component_the_apps_registry_gained
        app do |root, registry|
          File.write(registry, BADGE)
          server = MCP::Server.from_registries([Poetry::Core.root, root], app_root: root)

          refute_includes tool(server, "list_components"), "demo_pill"
          rewrite(registry, BADGE + PILL)

          assert_includes tool(server, "list_components"), "demo_pill", "seen without a restart"
          assert_includes tool(server, "describe_component", "name" => "demo_pill"), "A demo pill."
          assert_includes tool(server, "list_components"), "demo_badge", "what was there stays"
        end
      end

      def test_the_bundled_server_takes_the_apps_first_registry
        app do |root, registry|
          server = MCP::Bundled.server(app_root: root)

          refute_includes tool(server, "list_components"), "demo_badge"
          File.write(registry, BADGE)

          assert_includes tool(server, "list_components"), "demo_badge",
                          "an app that commits its first registry mid-session becomes one of the roots"
        end
      end

      def test_an_unchanged_registry_is_not_read_again
        app do |root, registry|
          File.write(registry, BADGE)
          assemblies = 0
          server = MCP::Server.from_registries([Poetry::Core.root, root], app_root: root)
          server.refreshed_by(MCP::Sources.new(roots: [Poetry::Core.root], app_root: root)) do
            assemblies += 1
            MCP::Server.from_registries([Poetry::Core.root, root], app_root: root)
          end

          3.times { tool(server, "list_components") }

          assert_equal 0, assemblies
          rewrite(registry, BADGE + PILL)
          3.times { tool(server, "list_components") }

          assert_equal 1, assemblies, "one change, one re-read"
        end
      end

      def test_a_registry_that_stops_parsing_leaves_the_last_read_in_place
        app do |root, registry|
          File.write(registry, BADGE)
          server = MCP::Server.from_registries([Poetry::Core.root, root], app_root: root)
          tool(server, "list_components")
          rewrite(registry, "components: [unclosed")
          listing = nil
          _out, err = capture_io { listing = tool(server, "list_components") }

          assert_includes listing, "demo_badge", "still answering from the last read"
          assert_includes err, "still answering from the last read"
          rewrite(registry, "#{BADGE}#{PILL}\n")

          assert_includes tool(server, "list_components"), "demo_pill", "and it recovers when the file does"
        end
      end

      def test_a_server_built_by_hand_reads_nothing_again
        server = MCP::Server.new(entries: {}, catalog: Poetry::Core::Check::Catalog.new({}))

        assert_includes tool(server, "list_blocks"), "no blocks"
      end
    end
  end
end
