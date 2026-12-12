# frozen_string_literal: true

require "test_helper"

module Poetry
  module Core
    module HTML
      # What reads as a script: an inline event handler's name, and an
      # address a browser would run, read as a browser reads its scheme.
      class ScriptsTest < Minitest::Test
        def test_an_on_attribute_is_an_inline_handler_and_nothing_else_is
          assert(%w[onclick onload ONMOUSEOVER onpointerdown].all? { |name| Scripts.handler?(name) })
          refute(["on", "data-onclick", "on-click", "action", "button", :title].any? { |name| Scripts.handler?(name) })
        end

        def test_a_javascript_address_is_read_as_a_browser_reads_its_scheme
          ["javascript:alert(1)", "JavaScript:alert(1)", " \u0001javascript:alert(1)", "java\tscript:alert(1)",
           "jav\nas\rcript:alert(1)"].each do |address|
            assert Scripts.address?(address), "#{address.inspect} reads as a script"
          end
        end

        def test_any_other_address_or_value_is_not_one
          ["https://example.test", "/javascript:", "#javascript:x", "java script:x", "javascript&#58;x",
           "xjavascript:x", ""].each do |address|
            refute Scripts.address?(address), "#{address.inspect} reads as no script"
          end
          refute Scripts.address?(:"javascript:x")
          refute Scripts.address?(nil)
        end

        def test_an_address_is_refused_only_where_an_address_is_read
          assert(%w[href src action formaction].all? { |name| Scripts.refused?(name, "javascript:x") })
          refute Scripts.refused?("title", "javascript:x")
          refute Scripts.refused?("href", "/home")
          assert Scripts.refused?("onclick", "go()")
        end
      end
    end
  end
end
