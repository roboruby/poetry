# frozen_string_literal: true

require "test_helper"

module Poetry
  module Ui
    # The reset floor: preflight's rules at zero specificity, generated
    # from the pinned binary and gated against it.
    class ResetFloorTest < ActiveSupport::TestCase
      # The scan has mutants that never end: what a test asks of the floor is
      # given seconds, more of them where the binary runs.
      def within(seconds = 5, &) = Timeout.timeout(seconds, &)

      test "wraps every top-level selector in :where() and leaves pseudo-elements and at-rules alone" do
        css = <<~CSS
          /*! banner */
          *, ::after, ::before {
            margin: 0;
          }
          h1, h2 {
            font-size: inherit;
          }
          :where(select:is([multiple], [size])) optgroup {
            font-weight: bolder;
          }
          ::placeholder {
            opacity: 1;
          }
          @supports (color: red) {
            ::placeholder {
              color: currentcolor;
            }
          }
          [hidden]:where(:not([hidden='until-found'])) {
            display: none !important;
          }
        CSS
        floor = within { ResetFloor.floor(css) }

        assert floor.start_with?(ResetFloor::HEADER)
        assert_includes floor, ":where(*), ::after, ::before {"
        assert_includes floor, ":where(h1), :where(h2) {"
        assert_includes floor, ":where(:where(select:is([multiple], [size])) optgroup) {"
        assert_includes floor, "\n::placeholder {\n  opacity: 1;"
        assert_includes floor, "@supports (color: red) {\n  ::placeholder {\n    color: currentcolor;"
        assert_includes floor, ":where([hidden]:where(:not([hidden='until-found']))) {\n  display: none !important;"
        refute_includes floor, "banner"
      end

      test "a comment before a selector stays outside the wrap" do
        css = "/* the banner */\n\n/* a second */ h1, h2 {\n  font-size: 2rem;\n}\n"
        floor = within { ResetFloor.floor(css) }

        assert_includes floor, "/* the banner */\n\n/* a second */ :where(h1), :where(h2) {\n  font-size: 2rem;\n}"
      end

      test "a brace inside a comment does not open or close a rule" do
        css = "h1 {\n  /* not a } close */\n  font-size: 2rem;\n}\nh2 { color: red; }\n"
        floor = within { ResetFloor.floor(css) }

        assert_includes floor, ":where(h1) {\n  /* not a } close */\n  font-size: 2rem;\n}"
        assert_includes floor, ":where(h2) { color: red; }"
      end

      test "the committed floor matches the pinned preflight" do
        assert within(15) { ResetFloor.verified? }, "run `bin/rake reset:generate` and commit"
        text = ResetFloor.path.read

        assert_includes text, ":where(button), :where(input), :where(select), :where(optgroup), :where(textarea)"
        assert_includes text, "border: 0 solid;"
        assert_includes text, "border-collapse: collapse;"
        assert_includes text, "display: none !important;"
      end

      test "entry_state reads a host entry" do
        assert_equal :preflight, ResetFloor.entry_state(%(@import "tailwindcss";\n@import "./poetry/tokens.css";))
        assert_equal :preflight, ResetFloor.entry_state(%(@import 'tailwindcss' source(none);))
        floored = "#{ResetFloor::NO_PREFLIGHT_ENTRY}@import \"./poetry/reset.css\" layer(base);"

        assert_equal :floor, ResetFloor.entry_state(floored)
        assert_equal :none, ResetFloor.entry_state(ResetFloor::NO_PREFLIGHT_ENTRY)
        assert_equal :none, ResetFloor.entry_state(%(@import "tailwindcss/utilities.css" layer(utilities);))
      end

      # --- the scan, at its edges ---

      test "a slash or a star alone starts no comment" do
        css = "h1 {\n  background: url(/a.png);\n  aspect-ratio: 16 / 9;\n}\n" \
              "ul > * {\n  margin: 0;\n}\nh2 { color: red; }\n"
        floor = within { ResetFloor.floor(css) }

        assert_equal "#{ResetFloor::HEADER}:where(h1) {\n  background: url(/a.png);\n  aspect-ratio: 16 / 9;\n}\n" \
                     ":where(ul > *) {\n  margin: 0;\n}\n:where(h2) { color: red; }\n", floor
      end

      test "a comment is skipped to the end of its closing mark, whatever stands before the mark" do
        css = "h1 {\n  /*}*/\n  color: red;\n}\nh2 { color: red; }\n"

        floor = within { ResetFloor.floor(css) }
        empty = within { ResetFloor.floor("/**/h1 { color: red; }\n") }

        assert_equal "#{ResetFloor::HEADER}:where(h1) {\n  /*}*/\n  color: red;\n}\n:where(h2) { color: red; }\n", floor
        assert_equal "#{ResetFloor::HEADER}/**/:where(h1) { color: red; }\n", empty
      end

      test "a comment that never closes is written as it stands" do
        css = "h1 { color: red; }\n/* never closed { h2 {"

        floor = within { ResetFloor.floor(css) }

        assert_equal "#{ResetFloor::HEADER}:where(h1) { color: red; }\n/* never closed { h2 {", floor
      end

      # --- the file ---

      # The gem's root stood in for by a folder of the test's own.
      def with_root(root)
        original = Poetry::Ui.method(:root)
        Poetry::Ui.define_singleton_method(:root) { root }
        yield
      ensure
        Poetry::Ui.define_singleton_method(:root, original)
      end

      test "generate! writes the floor where the gem keeps it, and verified? reads it against the binary" do
        Dir.mktmpdir("reset-floor") do |dir|
          with_root(Pathname(dir)) do
            file = Pathname(dir).join("reset/reset.css")

            assert_not within(15) { ResetFloor.verified? }, "no file yet"
            assert_equal file, within(15) { ResetFloor.generate! }
            assert_equal within(15) { ResetFloor.floor }, file.read
            assert within(15) { ResetFloor.verified? }
            file.write("stale")

            assert_not within(15) { ResetFloor.verified? }, "a file that differs"
          end
        end
      end

      # The floor is made once first: the binary's gem is loaded by the floor itself.
      test "a binary that fails stops the floor with the command's own failure" do
        within(15) { ResetFloor.floor }
        executable = Tailwindcss::Ruby.method(:executable)
        Tailwindcss::Ruby.define_singleton_method(:executable) { "false" }
        error = assert_raises(RuntimeError) { within(15) { ResetFloor.floor } }

        assert_match(/Command failed with exit 1: false/, error.message)
      ensure
        Tailwindcss::Ruby.define_singleton_method(:executable, executable)
      end
    end
  end
end
