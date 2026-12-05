# frozen_string_literal: true

require "test_helper"
require "open3"
require "json"

module Poetry
  module Agent
    # The poetry-agent executable, driven as a real subprocess exactly as
    # .mcp.json does. It must carry the FULL check catalog: a blocks-gate
    # run (2026-07-09) once shipped a render crash the icon-membership tier
    # existed to prevent, because an exe launched the server without icon
    # names - every MCP check ran shape-only. One exe, one gem, one surface.
    class ExeTest < Minitest::Test
      def call_exe(requests, env = {})
        stdout, _stderr, status = Open3.capture3(
          { "BUNDLE_GEMFILE" => Poetry::Agent.root.join("Gemfile").to_s }.merge(env),
          # The exe file itself (a path checkout has no RubyGems binstub; an
          # installed gem does, and .mcp.json's `bundle exec poetry-agent`
          # resolves through it).
          "bundle", "exec", "ruby", Poetry::Agent.root.join("exe/poetry-agent").to_s,
          stdin_data: "#{requests.map { |request| JSON.generate(request) }.join("\n")}\n",
          chdir: Poetry::Agent.root.to_s
        )

        assert_predicate status, :success?, "poetry-agent exited #{status.exitstatus}"
        stdout.force_encoding(Encoding::UTF_8).lines.map { |line| JSON.parse(line) }
      end

      def check_request(id, source)
        { "jsonrpc" => "2.0", "id" => id, "method" => "tools/call",
          "params" => { "name" => "check", "arguments" => { "source" => source } } }
      end

      def test_the_resolving_exe_serves_the_skills_at_runtime
        requests = [
          { "jsonrpc" => "2.0", "id" => 1, "method" => "tools/call",
            "params" => { "name" => "get_skill",
                          "arguments" => { "name" => "poetry-design" } } },
          { "jsonrpc" => "2.0", "id" => 2, "method" => "tools/call",
            "params" => { "name" => "get_skill",
                          "arguments" => { "name" => "poetry-component" } } }
        ]
        design, component = call_exe(requests).map { |reply| reply.dig("result", "content", 0, "text") }

        assert_includes design, "poetry-design",
                        "the design skill reaches MCP-only hosts"
        assert_includes design, "references/audit.md", "the file index rides along"
        assert_includes component, "poetry-component",
                        "the authoring skill reaches MCP-only hosts"
        assert_includes component, "references/anatomy.md", "the file index rides along"
      end

      def test_the_resolving_exe_checks_icon_membership_and_helper_arity
        replies = call_exe([
                             check_request(1, %(<%= poetry_icon(name: :"circle-alrt") %>)),
                             check_request(2, %(<%= poetry_link "Meridian", href: "/" %>)),
                             check_request(3, %(<%= poetry_icon(name: :filter) %>))
                           ])
        texts = replies.to_h { |reply| [reply["id"], reply.dig("result", "content", 0, "text")] }

        assert_match(/FAIL/, texts[1])
        assert_match(/not in the icon set/, texts[1], "membership, not just shape")
        assert_match(/PASS/, texts[3])
        assert_match(/renamed :funnel/, texts[3],
                     "the data_table :filter crash class now renders through Lucide's alias, with a warning")
        assert_match(/FAIL/, texts[2])
        assert_match(/no positional arguments/, texts[2],
                     "helper arity reaches the boot-free path - the site_nav crash class")
      end

      # The exe loads no command line, and the answer for a name that is
      # none is built from the search the command line shares. In one
      # process with the command line's tests that search always had what it
      # needed; only the exe, on its own, shows whether it asks for it.
      def test_the_exe_answers_a_name_that_is_none_with_the_names_it_may_mean
        replies = call_exe([describe_request(1, "describe_component", "buton"),
                            describe_request(2, "describe_block", "nope")])
        texts = replies.to_h { |reply| [reply["id"], reply.dig("result", "content", 0, "text")] }

        assert_match(/\Ano such component: "buton" - it may be button\b/, texts[1])
        assert_match(/\Ano such block: "nope"/, texts[2])
      end

      # An agent host may start the server with an empty environment, which
      # gives it no locale. The registry, the skills and a request are
      # UTF-8 all the same: the server starts, and reads an accent it is sent.
      def test_the_exe_serves_where_no_locale_is_set
        replies = call_exe([describe_request(1, "describe_component", "button"),
                            describe_request(2, "describe_component", "café")], { "LANG" => "C", "LC_ALL" => "C" })
        texts = replies.to_h { |reply| [reply["id"], reply.dig("result", "content", 0, "text")] }

        assert_match(/\A# button \(`poetry_button`\)/, texts[1])
        assert_match(/\Ano such component: "café"/, texts[2])
      end

      def describe_request(id, tool, name)
        { "jsonrpc" => "2.0", "id" => id, "method" => "tools/call",
          "params" => { "name" => tool, "arguments" => { "name" => name } } }
      end
    end
  end
end
