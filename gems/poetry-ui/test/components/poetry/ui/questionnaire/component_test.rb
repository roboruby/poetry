# frozen_string_literal: true

require "test_helper"

module Poetry
  module Ui
    module Questionnaire
      # A form that asks one question at a time. The server renders every
      # question and marks the one that shows; the buttons it renders
      # hidden or visible are the ones that fit that question.
      class ComponentTest < ViewComponent::TestCase
        Style = Poetry::Ui::Questionnaire::Style

        def test_it_is_a_form_that_posts_to_the_url_and_needs_a_question
          form = survey(id: "survey", http_method: :patch) { |q| q.with_item(name: "week", title: "Your week?") }
          error = assert_raises(ArgumentError) { render_inline(Component.new(url: "/surveys")) }

          assert_equal %w[/surveys post questionnaire-survey], form.to_h.values_at("action", "method", "id")
          assert_equal "patch", form.at_css('input[name="_method"]')["value"]
          assert_equal "Questionnaire needs at least one with_item", error.message
          assert_match(/\Aquestionnaire-\h+\z/, survey { |q| q.with_item(name: "a", title: "A") }["id"])
        end

        # With every question disabled there is none to show, and nothing to say about the buttons.
        def test_a_questionnaire_whose_every_question_is_disabled_is_refused
          error = assert_raises(ArgumentError) do
            render_inline(Component.new(url: "/surveys")) do |q|
              q.with_item(name: "week", title: "Week?", disabled: true)
            end
          end

          assert_equal "Questionnaire needs at least one with_item that is not disabled", error.message
        end

        # -- which question shows --------------------------------------------------

        def test_the_first_question_shows_and_the_others_are_hidden_and_inert
          items = three.css("fieldset")

          assert_equal(%w[week mood notes], items.map { |item| item["data-name"] })
          assert_equal([[true, false, false], [false, true, true], [false, true, true]],
                       items.map { |item| [item.key?("data-active"), item.key?("hidden"), item.key?("inert")] })
        end

        def test_the_default_item_shows_when_it_names_a_question_that_is_not_disabled
          shown = ["mood", "notes", "nowhere", nil].map do |name|
            three(default_item: name, disabled: "notes").css("fieldset[data-active]").map { |item| item["data-name"] }
          end

          assert_equal [%w[mood], %w[week], %w[week], %w[week]], shown
        end

        # A reset of the form goes back to it, so the form says which it is.
        def test_the_form_names_the_default_item_only_where_one_is_given
          name = "data-poetry--core--questionnaire-default-item-value"

          assert_equal(["mood", nil], [three(default_item: "mood"), three].map { |form| form[name] })
        end

        def test_a_disabled_question_is_a_disabled_fieldset_that_is_never_the_one_shown
          form = three(disabled: "week")
          week = form.at_css('fieldset[data-name="week"]')

          assert_equal ["disabled", false], [week["disabled"], week.key?("data-active")]
          assert_equal "mood", form.at_css("fieldset[data-active]")["data-name"]
          assert_equal([false, false], form.css('fieldset:not([data-name="week"])').map do |item|
            item.key?("disabled")
          end)
        end

        # -- the buttons -------------------------------------------------------------------

        def test_the_buttons_that_fit_the_question_shown_are_visible_and_the_rest_hidden
          visible = { nil => %w[next], "mood" => %w[previous skip next], "notes" => %w[previous skip submit] }

          visible.each do |shown, expected|
            buttons = three(default_item: shown).css('[data-slot="questionnaire-actions"] button')

            assert_equal expected, visible_among(buttons), "showing #{shown || "the first"}"
          end
        end

        def test_one_question_alone_has_neither_previous_nor_next_and_a_required_one_no_skip
          buttons = survey { |q| q.with_item(name: "week", title: "Week?", required: true) }.css("button")

          assert_equal %w[submit], visible_among(buttons)
        end

        def test_a_hidden_button_is_out_of_reach_and_a_visible_one_is_not
          buttons = three.css('[data-slot="questionnaire-actions"] button')
          hidden, visible = buttons.partition { |button| button.key?("data-hidden") }
          out_of_reach = %w[hidden inert tabindex aria-hidden]

          assert_equal(%w[previous skip submit], hidden.map { |button| kind(button) })
          assert_equal([%w[hidden inert -1 true]] * 3, hidden.map { |button| button.to_h.values_at(*out_of_reach) })
          assert_empty(visible.flat_map { |button| out_of_reach.select { |name| button.key?(name) } })
          assert_equal(%w[button button button submit], buttons.map { |button| button["type"] })
        end

        def test_each_button_is_the_controllers_target_and_wears_its_own_classes_and_words
          form = three(previous_label: "Back", skip_label: "Pass", next_label: "On", submit_label: "Send")
          buttons = form.css('[data-slot="questionnaire-actions"] button')

          assert_equal(%w[previous skip next submit],
                       buttons.map { |button| button["data-poetry--core--questionnaire-target"] })
          assert_equal(%w[Back Pass On Send], buttons.map { |button| button.text.strip })
          assert_equal(%w[outline outline default default], buttons.map { |button| button["data-variant"] })
          assert_empty(%i[previous skip next submit].zip(buttons).reject do |name, button|
            (Style.css(name).to_s.split - button["class"].split).empty?
          end)
        end

        # -- a question -------------------------------------------------------------------------

        def test_a_question_says_its_name_whether_it_is_answered_and_what_kind_it_is
          items = three.css("fieldset")

          assert_equal(%w[answered unanswered unanswered], items.map { |item| item["data-status"] })
          assert_equal([[true, false], [false, true], [false, false]],
                       items.map { |item| [item.key?("data-required"), item.key?("data-multiple")] })
          assert_equal(["#{Style.css(:item)} mine", Style.css(:item)], items.first(2).map { |item| item["class"] })
        end

        def test_a_description_describes_its_question_and_a_question_without_one_is_described_by_nothing
          form = three(id: "survey")
          week, mood = form.css("fieldset").first(2)

          assert_equal "questionnaire-survey-week-description", week["aria-describedby"]
          assert_equal ["questionnaire-survey-week-description", "Be honest."],
                       [week.at_css('[data-slot="questionnaire-description"]')["id"],
                        week.at_css('[data-slot="questionnaire-description"]').text]
          assert_equal [false, nil],
                       [mood.key?("aria-describedby"), mood.at_css('[data-slot="questionnaire-description"]')]
          assert_equal(["Your week?", "Mood?", "Notes?"], form.css("legend").map(&:text))
        end

        def test_a_question_is_answered_by_a_checked_choice_or_by_text_that_is_not_blank
          statuses = [{ checked: true }, { text: "fine" }, { text: " " }, { text: nil }, {}].map do |given|
            form = survey do |q|
              q.with_item(name: "week", title: "Week?") do |item|
                item.with_choice(value: "good", label: "Good", checked: given.fetch(:checked, false))
                item.with_input(label: "Other", value: given[:text]) if given.key?(:text)
              end
            end
            form.at_css("fieldset")["data-status"]
          end

          assert_equal %w[answered answered unanswered unanswered unanswered], statuses
        end

        def test_the_message_for_an_unanswered_question_is_the_one_given_or_fits_whether_it_can_be_skipped
          form = three(id: "survey")
          errors = form.css('[data-slot="questionnaire-error"]')

          assert_equal(["Choose an answer to continue.", "Pick one.", "Choose an answer or skip this question."],
                       errors.map(&:text))
          assert_equal(%w[week mood notes].map { |name| "questionnaire-survey-#{name}-error" },
                       errors.map { |error| error["id"] })
          assert_equal([true, true, true], errors.map { |error| error.key?("hidden") })
        end

        # -- choices ---------------------------------------------------------------------------------

        def test_a_choice_is_a_radio_named_for_its_question_or_a_checkbox_in_a_list_when_many_may_be_chosen
          form = three
          inputs = form.css('[data-slot="questionnaire-choice-input"]')

          assert_equal([%w[radio week good], %w[radio week bad], %w[checkbox mood[] up], %w[checkbox mood[] down]],
                       inputs.map { |input| input.to_h.values_at("type", "name", "value") })
          assert_equal(%w[radio radio checkbox checkbox],
                       form.css('[data-slot="questionnaire-choice"]').map { |choice| choice["data-type"] })
          assert_equal Style.css(:choice), form.at_css('[data-slot="questionnaire-choice"]')["class"]
        end

        def test_a_checked_choice_says_so_on_the_label_and_on_the_input_and_the_others_say_they_are_not
          form = three
          marks = %w[data-checked data-unchecked]
          labels = form.css('[data-slot="questionnaire-choice"]').first(2)
          inputs = form.css('[data-slot="questionnaire-choice-input"]').first(2)

          assert_equal([[true, false], [false, true]], labels.map { |label| marks.map { |mark| label.key?(mark) } })
          assert_equal([[true, false], [false, true]], inputs.map { |input| marks.map { |mark| input.key?(mark) } })
          assert_equal([true, false], inputs.map { |input| input.key?("checked") })
        end

        def test_a_choice_is_disabled_by_itself_or_by_its_question
          own = three
          whole = three(disabled: "week")
          disabled = lambda do |form|
            form.css('fieldset[data-name="week"] [data-slot="questionnaire-choice"]').map do |choice|
              [choice.key?("data-disabled"), choice.at_css("input").key?("disabled")]
            end
          end

          assert_equal [[false, false], [true, true]], disabled.call(own)
          assert_equal [[true, true], [true, true]], disabled.call(whole)
        end

        def test_a_choice_shows_its_description_only_when_it_has_one
          choices = three.css('fieldset[data-name="week"] [data-slot="questionnaire-choice"]')

          assert_equal([nil, "Sorry."],
                       choices.map { |choice| choice.at_css('[data-slot="questionnaire-choice-description"]')&.text })
          assert_equal(%w[Good Bad], choices.map do |choice|
            choice.at_css('[data-slot="questionnaire-choice-label"] span').text
          end)
        end

        def test_shortcuts_label_each_choice_with_a_letter_or_a_number_and_run_out_with_the_keys
          keys = lambda do |mode|
            form = survey(shortcuts: mode) do |q|
              q.with_item(name: "n", title: "N?") { |item| 11.times { |n| item.with_choice(value: n, label: n.to_s) } }
            end
            [form["data-poetry--core--questionnaire-shortcuts-value"],
             form.css('[data-slot="questionnaire-choice"]').map { |choice| choice["data-shortcut"] },
             form.css('[data-slot="questionnaire-choice-shortcut"]').map(&:text)]
          end

          assert_equal ["letters", %w[A B C D E F G H I J K], %w[A B C D E F G H I J K]], keys.call(:letters)
          assert_equal ["numbers", [*"1".."9", nil, nil], [*"1".."9"]], keys.call(:numbers)
          assert_equal [nil, [nil] * 11, []], keys.call(nil)
        end

        # with_item answers with the question, and a question with itself, so
        # the answers can be added in a chain or after the fact.
        def test_a_question_and_its_answers_can_be_declared_in_a_chain
          form = survey do |q|
            q.with_item(name: "week", title: "Week?").with_choice(value: "good", label: "Good")
             .with_input(label: "Other").with_choice(value: "bad", label: "Bad")
          end

          assert_equal(%w[good bad], form.css('[data-slot="questionnaire-choice-input"]').map do |input|
            input["value"]
          end)
          assert_equal "Other", form.at_css('[data-slot="questionnaire-input"]')["aria-label"]
        end

        # -- the free-text answer ------------------------------------------------------------------------

        def test_a_free_text_answer_is_an_input_named_for_its_question_that_says_whether_it_is_filled
          form = survey do |q|
            q.with_item(name: "week", title: "Week?") do |item|
              item.with_input(label: "Other", placeholder: "Type", value: "ok")
            end
            q.with_item(name: "mood", title: "Mood?", multiple: true) { |item| item.with_input(label: "Else") }
          end
          inputs = form.css('[data-slot="questionnaire-input"]')

          assert_equal([%w[text week Other Type ok off], ["text", "mood[]", "Else", nil, nil, "off"]],
                       inputs.map do |input|
                         input.to_h.values_at("type", "name", "aria-label", "placeholder", "value", "autocomplete")
                       end)
          assert_equal([[true, false], [false, true]],
                       inputs.map { |input| [input.key?("data-filled"), input.key?("data-empty")] })
          assert_nil three.at_css('fieldset[data-name="week"] [data-slot="questionnaire-input"]')
        end

        # -- progress ----------------------------------------------------------------------------------------

        def test_there_is_no_progress_readout_until_one_is_asked_for
          assert_nil three.at_css('[data-slot="questionnaire-progress"]')
        end

        def test_the_progress_readout_counts_the_questions_that_can_be_answered
          bar = three(default_item: "notes", disabled: "mood",
                      progress: {}).at_css('[data-slot="questionnaire-progress"]')

          assert_equal ["progressbar", "Questionnaire progress", "polite", "2", "2", "1", "2", "2", "Question 2 of 2"],
                       bar.to_h.values_at("role", "aria-label", "aria-live", "data-current", "data-total",
                                          "aria-valuemin", "aria-valuemax", "aria-valuenow", "aria-valuetext")
          assert_equal ["Question 2 of 2", false, Style.css(:progress)],
                       [bar.text.strip, bar.key?("data-custom"), bar["class"]]
        end

        def test_a_progress_readout_of_the_callers_replaces_the_words_and_keeps_the_numbers
          bar = three(progress: { class: "w-full" },
                      readout: "<b>one down</b>").at_css('[data-slot="questionnaire-progress"]')

          assert_equal ["one down", "", "1", "3", "Question 1 of 3"],
                       [bar.at_css("b").text, bar["data-custom"], bar["data-current"], bar["data-total"],
                        bar["aria-valuetext"]]
          assert_equal Style.css(:progress, class: "w-full"), bar["class"]
          assert_includes bar["class"].split, "w-full"
        end

        private

        # The form of a questionnaire whose questions the block declares.
        def survey(**, &)
          render_inline(Component.new(url: "/surveys", **), &).at_css("form")
        end

        # A survey of three questions: one answered and required, one that
        # takes many answers, one with nothing but a title.
        def three(disabled: nil, progress: nil, readout: nil, **)
          survey(**) do |q|
            q.with_progress(**progress) { readout&.html_safe } if progress
            q.with_item(name: "week", title: "Your week?", description: "Be honest.", required: true, class: "mine",
                        disabled: disabled == "week") do |item|
              item.with_choice(value: "good", label: "Good", checked: true)
              item.with_choice(value: "bad", label: "Bad", description: "Sorry.", disabled: true)
            end
            q.with_item(name: "mood", title: "Mood?", multiple: true, error: "Pick one.",
                        disabled: disabled == "mood") do |item|
              item.with_choice(value: "up", label: "Up")
              item.with_choice(value: "down", label: "Down")
            end
            q.with_item(name: :notes, title: "Notes?", disabled: disabled == "notes")
          end
        end

        # The buttons a person can reach, by kind.
        def visible_among(buttons)
          buttons.select { |button| button.key?("data-visible") }.map { |button| kind(button) }
        end

        # Which of the four buttons one is.
        def kind(button)
          button["data-slot"].delete_prefix("questionnaire-")
        end
      end
    end
  end
end
