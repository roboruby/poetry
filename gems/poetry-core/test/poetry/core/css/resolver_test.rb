# frozen_string_literal: true

require "test_helper"

module Poetry
  module Core
    module CSS
      class ResolverTest < Minitest::Test
        def build_resolver
          Resolver.new
                  .base("inline-flex items-center")
                  .element(:icon, "size-4 shrink-0")
                  .variant(:color, red: "text-red-600", gray: "text-gray-600")
                  .variant(:size, sm: "text-sm", lg: "text-lg")
                  .compound({ color: :red, size: :lg }, "font-bold")
        end

        def test_renders_base_plus_matching_variants
          css = build_resolver.render(color: :red, size: :sm)

          assert_includes css, "inline-flex"
          assert_includes css, "text-red-600"
          assert_includes css, "text-sm"
          refute_includes css, "font-bold"
        end

        def test_compound_applies_only_when_all_criteria_match
          css = build_resolver.render(color: :red, size: :lg)

          assert_includes css, "font-bold"
        end

        def test_renders_named_element
          assert_equal "size-4 shrink-0", build_resolver.render(:icon)
        end

        def test_unknown_element_renders_empty
          assert_nil build_resolver.render(:nope)
        end

        def test_extra_classes_win_tailwind_conflicts
          css = build_resolver.render(color: :red, size: :sm, extra: "text-blue-500")

          assert_includes css, "text-blue-500"
          refute_includes css, "text-red-600" # same property: caller wins via the merger
        end

        def test_missing_criteria_keys_are_skipped_silently
          css = build_resolver.render(color: :gray)

          assert_includes css, "text-gray-600"
          refute_includes css, "text-sm"
        end

        def test_stores_no_defaults_by_design
          refute_respond_to Resolver.new, :defaults
        end

        def test_compound_requires_at_least_two_keys
          assert_raises(ArgumentError) { Resolver.new.compound({ color: :red }, "x") }
        end

        def test_all_classes_collects_the_whole_dictionary
          classes = build_resolver.all_classes

          assert_includes classes, "inline-flex"
          assert_includes classes, "size-4"
          assert_includes classes, "text-red-600"
          assert_includes classes, "font-bold"
          assert_equal classes.uniq, classes
        end

        def test_variant_options_exposes_the_declared_space
          assert_equal({ color: %i[red gray], size: %i[sm lg] }, build_resolver.variant_options)
        end

        def test_a_copy_carries_the_whole_dictionary
          copy = build_resolver.dup

          assert_equal build_resolver.render(color: :red, size: :lg), copy.render(color: :red, size: :lg)
          assert_equal build_resolver.render(:icon), copy.render(:icon)
          assert_equal build_resolver.digest, copy.digest
        end

        def test_what_a_copy_gains_never_reaches_the_original
          original = build_resolver
          copy = original.dup
          copy.base("rounded").element(:icon, "text-red-600")

          assert_equal build_resolver.render, original.render
          assert_equal build_resolver.render(:icon), original.render(:icon)
          assert_includes copy.render, "rounded"
          assert_includes copy.render(:icon), "text-red-600"
        end

        # A render keeps its root classes for the next one; a declaration
        # made since has to show in it.
        def test_a_declaration_made_after_a_render_shows_in_the_next
          resolver = Resolver.new.base("p-4").variant(:size, sm: "text-sm")

          assert_equal "p-4", resolver.render(size: :lg, tone: :loud)

          resolver.base("rounded")

          assert_equal "p-4 rounded", resolver.render(size: :lg, tone: :loud)

          resolver.variant(:size, lg: "text-lg")

          assert_equal "p-4 rounded text-lg", resolver.render(size: :lg, tone: :loud)

          resolver.compound({ size: :lg, tone: :loud }, "font-bold")

          assert_equal "p-4 rounded text-lg font-bold", resolver.render(size: :lg, tone: :loud)
        end

        # A variant keyed on nil is the one for a value given as nothing; a
        # variant not asked about at all adds nothing.
        def test_a_variant_not_asked_about_adds_nothing_where_one_asked_with_nil_does
          resolver = Resolver.new.base("p-4").variant(:size, nil => "text-base", sm: "text-sm")

          assert_equal "p-4", resolver.render
          assert_equal "p-4 text-base", resolver.render(size: nil)
        end

        def test_the_merger_is_handed_the_classes_that_apply_and_nothing_else
          resolver, merged = resolver_with_a_recording_merger

          resolver.render(color: :blue, size: :sm)
          resolver.render(:icon)
          resolver.render(:icon, extra: "size-6")

          assert_equal [["inline-flex items-center", "text-sm"], ["size-4 shrink-0"], ["size-4 shrink-0", "size-6"]],
                       merged
        end

        # The digest is of the dictionary, not of the order it was declared in.
        def test_the_digest_is_the_same_whatever_order_the_dictionary_was_declared_in
          forwards = Resolver.new.base("p-4")
                             .element(:icon, "size-4").element(:label, "truncate")
                             .variant(:color, red: "text-red-600", gray: "text-gray-600")
                             .variant(:size, sm: "text-sm", lg: "text-lg")
                             .compound({ color: :red, size: :lg }, "font-bold")
          backwards = Resolver.new.base("p-4")
                              .element(:label, "truncate").element(:icon, "size-4")
                              .variant(:size, lg: "text-lg", sm: "text-sm")
                              .variant(:color, gray: "text-gray-600", red: "text-red-600")
                              .compound({ size: :lg, color: :red }, "font-bold")

          assert_equal forwards.digest, backwards.digest
          refute_equal forwards.digest, backwards.variant(:size, xl: "text-xl").digest
        end

        def test_names_are_read_as_symbols_and_classes_as_strings_however_they_are_given
          given = Resolver.new.base(:block).element("icon", :truncate).variant("size", sm: :italic)
                          .variant(:color, red: "uppercase").compound({ "size" => :sm, "color" => :red }, :underline)
          plain = Resolver.new.base("block").element(:icon, "truncate").variant(:size, sm: "italic")
                          .variant(:color, red: "uppercase").compound({ size: :sm, color: :red }, "underline")

          assert_equal "block italic uppercase underline", given.render(size: :sm, color: :red)
          assert_equal %w[truncate truncate], [given.render("icon"), given.render(:icon)]
          assert_equal %w[block truncate italic uppercase underline], given.all_classes
          assert_equal plain.digest, given.digest
        end

        def test_a_class_named_twice_is_listed_once
          assert_equal %w[p-4 flex], Resolver.new.base("p-4 flex").element(:icon, "flex").all_classes
        end

        def test_the_digest_is_twelve_characters_and_follows_a_compound_s_criteria_and_classes
          dictionary = lambda do |criteria, classes|
            Resolver.new.base("p-4").variant(:color, red: "a", gray: "b").variant(:size, lg: "c")
                    .compound(criteria, classes)
          end
          digest = dictionary.call({ color: :red, size: :lg }, "font-bold").digest

          assert_match(/\A\h{12}\z/, digest)
          refute_equal digest, dictionary.call({ color: :red, size: :lg }, "font-black").digest
          refute_equal digest, dictionary.call({ color: :gray, size: :lg }, "font-bold").digest
        end

        def test_a_compound_of_one_key_is_refused_in_words
          error = assert_raises(ArgumentError) { Resolver.new.compound({ color: :red }, "x") }

          assert_equal "compound criteria must name at least two variant keys", error.message
        end

        def test_dup_isolates_the_copy_from_the_original
          original = build_resolver
          copy = original.dup
          copy.variant(:color, blue: "text-blue-600")
          copy.base("rounded")

          assert_nil original.variants[:color][:blue]
          refute_includes original.bases, "rounded"
          assert_equal "text-blue-600", copy.variants[:color][:blue]
        end

        # A value no variant declares still renders, so a resolver can be
        # asked about any number of criteria. It keeps the root classes of
        # the newest ROOT_CACHE_LIMIT and works the oldest out again.
        def test_the_root_classes_kept_stay_within_the_limit_and_the_oldest_go_first
          walked = []
          resolver = build_resolver
          limit = Resolver::ROOT_CACHE_LIMIT
          colors = Array.new(limit + 1) { |index| Unlisted.new(index, walked) }
          colors.each { |color| resolver.render(color: color, size: :lg) }
          walked.clear
          resolver.render(color: colors[1], size: :lg)
          resolver.render(color: colors[limit], size: :lg)

          assert_empty walked, "the newest #{limit} are still kept"

          resolver.render(color: colors[0], size: :lg)

          assert_equal [0], walked, "the oldest was dropped to make room"
          assert_equal "inline-flex items-center text-red-600 text-lg font-bold",
                       resolver.render(color: :red, size: :lg)
        end

        # A color no variant declares, equal to another of the same index.
        # The compound's check compares it with ==, which it records, so a
        # test sees each time the resolver works its classes out.
        class Unlisted
          attr_reader :index

          def initialize(index, walked)
            @index = index
            @walked = walked
          end

          def hash = index.hash

          def eql?(other) = other.is_a?(Unlisted) && other.index == index

          def ==(other)
            @walked << index
            eql?(other)
          end
        end

        private

        # The usual resolver, owned by something whose merger records what
        # it is handed: the resolver, and each call's classes.
        def resolver_with_a_recording_merger
          merged = []
          merger = Object.new
          merger.define_singleton_method(:merge) { |*classes| (merged << classes) && classes.join(" ") }
          resolver = build_resolver
          resolver.owner = Struct.new(:merger).new(merger)
          [resolver, merged]
        end
      end
    end
  end
end
