# frozen_string_literal: true

require "test_helper"

module Poetry
  module Core
    module CSS
      # The namespace pins: which class a pin covers, and which pin a class
      # inherits. (The kit-level behaviour, with rendering, is in
      # components/poetry/core/concerns/bem_test.rb.)
      class ModesTest < Minitest::Test
        HERE = name

        module Acme
          module Mixin; end

          class Pill < Poetry::Core::Component; end

          # Prints as a class of another namespace; its name is still its own.
          class Loud < Poetry::Core::Component
            def self.to_s = "#{HERE}::AcmeOther::Loud"
          end
        end

        module AcmeOther
          class Chip < Poetry::Core::Component; end
        end

        module Plain
          class Base < Poetry::Core::Component; end

          class Mixed < Poetry::Core::Component
            include Acme::Mixin
          end
        end

        module Acme
          class Child < Plain::Base; end
        end

        def teardown
          Modes.pins.keys.grep(/\A#{HERE}/o).each { |namespace| Modes.unpin(namespace) }
        end

        def test_a_pin_on_a_class_s_own_name_covers_that_class
          Modes.pin(Acme::Pill, :bem)

          assert_equal :bem, Modes.for(Acme::Pill)
        end

        def test_a_pin_covers_its_namespace_and_not_one_that_starts_with_the_same_letters
          Modes.pin("#{HERE}::Acme", :bem)

          assert_equal :bem, Modes.for(Acme::Pill)
          assert_nil Modes.for(AcmeOther::Chip)
        end

        def test_a_class_is_pinned_by_its_name_whatever_it_prints_as
          Modes.pin("#{HERE}::AcmeOther", :bem)

          assert_nil Modes.for(Acme::Loud)
        end

        def test_a_mode_given_as_a_string_is_pinned_as_its_symbol
          assert_equal :bem, Modes.pin("#{HERE}::Acme", "bem")
          assert_equal :bem, Modes.for(Acme::Pill)
        end

        def test_a_mode_that_is_none_is_refused_in_words
          error = assert_raises(Poetry::Core::Error) { Modes.pin("#{HERE}::Acme", :sass) }

          assert_equal "unknown css_mode :sass (expected :tailwind or :bem)", error.message
        end

        def test_a_pin_made_on_a_class_is_taken_off_by_the_class
          Modes.pin(Acme::Pill, :bem)
          Modes.unpin(Acme::Pill)

          assert_nil Modes.for(Acme::Pill)
        end

        def test_a_class_with_no_name_has_no_pin
          Modes.pin("#{HERE}::Acme", :bem)

          assert_nil Modes.for(Class.new)
        end

        def test_a_class_with_no_pinned_ancestor_inherits_none
          assert_nil Modes.inherited_for(Plain::Base)
        end

        # The root-most ancestor of Acme::Child is Plain::Base, which no pin
        # covers; the pin of its own namespace is the one it inherits.
        def test_the_pin_inherited_is_the_root_most_pinned_ancestor_s
          Modes.pin("#{HERE}::Acme", :bem)

          assert_equal :bem, Modes.inherited_for(Acme::Child)
        end

        def test_a_module_mixed_in_from_a_pinned_namespace_lends_no_pin
          Modes.pin("#{HERE}::Acme", :bem)

          assert_nil Modes.inherited_for(Plain::Mixed)
        end
      end
    end
  end
end
