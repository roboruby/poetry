# frozen_string_literal: true

require "test_helper"

module Poetry
  module Core
    # What the other tests of the component base did not ask: the corners
    # mutation testing showed no test would notice a change in. Each test
    # reads the base through what a caller sees - what is raised, logged,
    # rendered or returned.
    class ComponentEdgesTest < ViewComponent::TestCase
      # A vocabulary declared every way the runtime values tier reads one.
      module Sided
        class Component < Poetry::Core::Component
          style :tone, default: :sky, variants: %i[sky rose]
          option :side, :symbol
          option :mood, :symbol
          option :level, :integer
          option :plain, :symbol
          option :columns, :integer
          attribute :raw, :string

          validates :side, inclusion: { in: %i[left right] }
          validates "mood", inclusion: { in: %i[calm loud] }
          validates :raw, inclusion: { in: %w[first second] }
          validates :columns, inclusion: { in: [10, 20] }
          # None of these is a vocabulary: a range is not a list, a list of
          # what is refused is not a list of what is allowed, a method is not
          # an attribute, and a style's own variants are its list already.
          validates :level, inclusion: { in: 1..3 }
          validates :plain, exclusion: { in: %i[left right] }
          validates :shout, inclusion: { in: %w[A B] }
          validates :tone, inclusion: { in: %i[sky] }

          def shout = side.to_s.upcase

          def call = content_tag(:span, side)
        end
      end

      # Options whose names sit near what a caller passes on purpose.
      module Near
        class Component < Poetry::Core::Component
          style :tone, default: :sky, variants: %i[sky rose]
          style :follow, default: -> { tone }, variants: %i[sky rose]
          style :shade, variants: %i[rose roses]
          option :roles, :string
          option :hrefs, :string
          option :classes, :string
          option :data_role, :string
          option :label_text, :string
          option :label_texts, :string
          option :note, :string, default: -> { "a #{tone} note" }

          def call = content_tag(:span, "#{note} at #{request.host}", html_attributes)

          private

          def strict_passthrough? = self.class.strict
        end
        Component.singleton_class.attr_accessor :strict
        Component.strict = true
      end

      # A title of two words, and classes of its own on the root.
      module SplitRow
        class Component < Poetry::Core::Component
          def call = content_tag(:span, "row", html_attributes)

          def css(*) = "cn-split-row"
        end
      end

      module Needy
        class Component < Poetry::Core::Component
          requires_content "the label"

          def call = content_tag(:span, content)
        end

        class Child < Component; end
      end

      # Reads its content twice, and logs where a stricter component raises.
      module Twice
        class Component < Poetry::Core::Component
          def call = content_tag(:span, safe_join([content, content]))
        end
      end

      # --- the vocabulary a validator declares ---

      def test_a_list_an_inclusion_validator_names_is_the_vocabulary_of_its_option
        error = assert_raises(ArgumentError) { Sided::Component.new(side: :lft) }

        assert_equal "sided side: :lft is not one of :left, :right (did you mean :left?)", error.message
        assert_equal :right, Sided::Component.new(side: :right).side
      end

      def test_a_validator_naming_its_attribute_as_a_string_declares_one_too
        error = assert_raises(ArgumentError) { Sided::Component.new(mood: :lod) }

        assert_equal "sided mood: :lod is not one of :calm, :loud (did you mean :loud?)", error.message
      end

      def test_an_attribute_declared_without_the_dsl_takes_its_vocabulary_from_its_validator
        error = assert_raises(ArgumentError) { Sided::Component.new(raw: "zzz") }

        assert_equal %(sided raw: "zzz" is not one of "first", "second"), error.message
      end

      def test_what_is_suggested_is_the_allowed_value_as_it_is_written
        named = assert_raises(ArgumentError) { Sided::Component.new(raw: "secnd") }
        counted = assert_raises(ArgumentError) { Sided::Component.new(columns: 100) }

        assert_equal %(sided raw: "secnd" is not one of "first", "second" (did you mean "second"?)), named.message
        assert_equal "sided columns: 100 is not one of 10, 20 (did you mean 10?)", counted.message
      end

      def test_nothing_given_is_no_off_list_value_and_nothing_here_is_required
        component = Sided::Component.new

        assert_equal [nil, nil, nil, nil], [component.side, component.mood, component.raw, component.columns]
      end

      def test_a_range_an_exclusion_and_a_method_s_validator_are_not_vocabularies
        component = Sided::Component.new(level: 9, plain: :left, side: :left)

        assert_equal [9, :left, "LEFT"], [component.level, component.plain, component.shout]
        refute_predicate component, :valid?, "each validator still has its say when asked"
        assert_equal :other, Sided::Component.new(plain: :other).plain, "an exclusion names no list of what is allowed"
      end

      def test_a_style_s_declared_variants_are_its_vocabulary_whatever_a_validator_adds
        assert_equal :rose, Sided::Component.new(tone: :rose).tone
      end

      def test_of_two_allowed_values_with_a_similar_name_the_nearer_is_suggested
        error = assert_raises(ArgumentError) { Near::Component.new(shade: :rosee) }

        assert_equal "near shade: :rosee is not one of :rose, :roses (did you mean :rose?)", error.message
      end

      def test_a_required_option_given_as_an_empty_string_is_missing
        probe = Class.new(Poetry::Core::Component) { option :label, :string, required: true }

        assert_equal "this component requires label:", assert_raises(ArgumentError) { probe.new(label: "") }.message
      end

      # --- what passes through to the root ---

      def test_a_keyword_that_is_an_html_attribute_is_never_read_as_a_slip_for_an_option
        component = Near::Component.new(role: "button", class: "wide", "data-role" => "x", href: "/one")

        assert_equal %w[button x /one], component.html_attributes.to_h.values_at("role", "data-role", "href")
        assert_includes component.html_attributes[:class].to_s, "wide"
      end

      def test_a_keyword_near_no_option_passes_through
        assert_equal "1", Near::Component.new(zzzqqq: 1).html_attributes[:zzzqqq].to_s
      end

      def test_of_two_options_with_a_similar_name_the_nearer_is_suggested
        error = assert_raises(ArgumentError) { Near::Component.new(label_tex: "x") }

        assert_equal "near has no option label_tex: (did you mean label_text:?) - " \
                     "unknown keywords render as HTML attributes", error.message
      end

      def test_a_class_with_no_name_is_called_this_component
        probe = Class.new(Poetry::Core::Component) { option :label, :string }
        error = assert_raises(ArgumentError) { probe.new(labl: "x") }

        assert_includes error.message, "this component has no option labl: (did you mean label:?)"
      end

      def test_where_a_slip_does_not_raise_it_is_logged_and_passes_through
        Near::Component.strict = false
        log = logged { assert_equal "x", Near::Component.new(rolse: "x").html_attributes[:rolse].to_s }

        assert_includes log, "poetry: near has no option rolse: (did you mean roles:?)"
      ensure
        Near::Component.strict = true
      end

      def test_logging_a_slip_with_no_logger_set_is_no_error
        Near::Component.strict = false
        original = Rails.logger
        Rails.logger = nil

        assert_equal "x", Near::Component.new(rolse: "x").html_attributes[:rolse].to_s
      ensure
        Rails.logger = original
        Near::Component.strict = true
      end

      # A component with no Style class of its own says so in the log the
      # first time it is styled; with no logger there is nowhere to say it.
      def test_a_component_styled_for_the_first_time_with_no_logger_set_is_no_error
        probe = Class.new(Near::Component)
        Near.const_set(:"Fresh#{Near.constants.size}", probe)
        original = Rails.logger
        Rails.logger = nil

        assert_kind_of String, probe.new.html_attributes[:class].to_s
      ensure
        Rails.logger = original
      end

      def test_key_webmcp_and_identity_are_taken_as_strings_too_and_never_render
        component = Near::Component.new("key" => "row-1", "webmcp" => "probe", "identity" => "chip")

        assert_equal ["row-1", true, { "data-component" => "chip" }],
                     [component.stable_key, component.webmcp_enabled?, component.component_data_attributes]
        assert_empty component.html_attributes.to_h.slice("key", "webmcp", "identity")
        assert_empty Near::Component.new(webmcp: "probe").html_attributes.to_h.slice("webmcp")
      end

      def test_what_is_declared_never_renders_as_an_html_attribute
        component = Near::Component.new(tone: :rose, "roles" => "x", note: "n", title: "kept")

        assert_equal({ "title" => "kept" }, component.html_attributes.to_h.except("class"))
      end

      def test_every_problem_with_what_was_passed_is_said_at_once
        error = assert_raises(ArgumentError) { Near::Component.new("data-component" => "x", data: { component: "y" }) }
        values = assert_raises(ArgumentError) { Sided::Component.new(side: :lft, mood: :lod) }

        assert_equal "data-component is near's own identity attribute and is never overridable; " \
                     "data: { component: } is near's own identity attribute and is never overridable", error.message
        assert_equal "sided side: :lft is not one of :left, :right (did you mean :left?); " \
                     "sided mood: :lod is not one of :calm, :loud (did you mean :loud?)", values.message
      end

      def test_where_problems_are_logged_they_are_logged_as_one_line
        Near::Component.strict = false
        log = logged { Near::Component.new("data-component" => "x", data: { component: "y" }) }

        assert_includes log, "is never overridable; data: { component: } is near's own"
      ensure
        Near::Component.strict = true
      end

      def test_reading_the_html_attributes_twice_reads_the_same
        component = SplitRow::Component.new(class: "cn-hook")

        assert_equal ["cn-split-row cn-hook"] * 2, Array.new(2) { component.html_attributes[:class].to_s }
      end

      def test_a_title_of_two_words_names_its_parts_with_hyphens
        assert_equal({ "data-slot" => "split-row-icon", "class" => "cn-split-row" },
                     SplitRow::Component.new.element_attributes(:icon))
      end

      def test_an_id_given_as_a_symbol_is_the_instance_id_as_a_string_and_an_empty_one_is_none
        assert_equal "given", Near::Component.new(id: :given).poetry_instance_id("near")
        assert_match(/\Anear-.+/, Near::Component.new(id: "", key: "row").poetry_instance_id("near"))
      end

      def test_a_helper_name_that_is_no_method_name_is_refused_in_words
        error = assert_raises(ArgumentError) { Class.new(Poetry::Core::Component) { helper "Not-A-Method" } }

        assert_equal 'helper name "Not-A-Method" must be a plain method name (a-z, 0-9, _)', error.message
      end

      def test_a_part_with_no_classes_of_its_own_has_no_class_attribute
        assert_equal({ "data-slot" => "near-icon" }, Near::Component.new.element_attributes(:icon))
      end

      # --- proc defaults ---

      def test_the_attributes_hash_follows_a_proc_default_until_it_is_written
        component = Near::Component.new
        component.tone = :rose

        assert_equal [:rose, "a rose note"], component.attributes.values_at("follow", "note")

        component.follow = :sky
        component.tone = :sky

        assert_equal [:sky, "a sky note"], component.attributes.values_at("follow", "note")
      end

      # --- content ---

      def test_a_subclass_inherits_what_its_parent_requires_as_content
        assert_equal "the label", Needy::Child.required_content
        assert_nil Poetry::Core::Component.required_content
        assert_raises(ArgumentError) { render_inline(Needy::Child.new) { 42 } }
      end

      def test_content_read_twice_is_judged_once
        log = logged { render_inline(Twice::Component.new) { 42 } }

        assert_equal 1, log.scan("content block returned 42").size
      end

      def test_a_long_return_is_cut_short_in_the_log
        log = logged { render_inline(Twice::Component.new) { 10**80 } }

        assert_includes log, "content block returned 1#{"0" * 56}... (Integer)"
      end

      def test_an_empty_string_is_a_string_and_no_scalar
        assert_empty(logged { render_inline(Twice::Component.new) { "" } })
      end

      def test_a_render_with_no_block_has_no_return_to_judge
        assert_empty(logged { render_inline(Twice::Component.new) })
      end

      # --- the small helpers ---

      def test_json_for_a_script_element_carries_no_character_that_could_close_it
        value = { "note" => "</script><b>&amp;  " }
        json = Near::Component.new.script_json(value)

        refute_match(/[<>&  ]/, json)
        assert_predicate json, :html_safe?
        assert_equal value, JSON.parse(json)
        already = Near::Component.new.script_json('{"a":"<"}')

        assert_equal "{\"a\":\"\\u003c\"}", already, "text that is JSON already is not serialised again"
      end

      def test_to_html_renders_with_a_request_for_what_reads_one
        assert_includes Near::Component.new.to_html, "a sky note at test.host"
      end

      # ActiveModel's own lint asks persisted? for true or false, never nil.
      def test_a_component_answers_persisted_with_false_itself
        assert_same false, Near::Component.new.persisted?
      end

      def test_a_dom_id_token_keeps_only_what_is_safe_in_an_id_and_a_selector
        component = Near::Component.new

        assert_equal "user-1_ab", component.dom_id_token("user-1_a b")
        assert_equal "astylex", component.dom_id_token("a</style>{x}")
        assert_equal "42", component.dom_id_token(42)
        assert_nil component.dom_id_token("</>")
        assert_nil component.dom_id_token(nil)
      end

      private

      # What the block logged through Rails.logger.
      def logged
        log = StringIO.new
        original = Rails.logger
        Rails.logger = Logger.new(log)
        yield
        log.string
      ensure
        Rails.logger = original
      end
    end
  end
end
