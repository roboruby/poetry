# frozen_string_literal: true

require "json"

module Poetry
  module Eval
    # The behaviour tier: whether what was built works when it is used, in
    # a real browser, decided without a judge.
    #
    # The gates read the DOM and the judge reads a picture. Neither uses
    # the thing: a trigger that does nothing passes every gate, and a
    # judge shown one picture can only guess. For two days of November
    # 2026 it guessed, from a section that happened to be drawn open, that
    # a click it was told about had worked (see eval/README.md). A probe
    # does what a person does and reports what happened.
    #
    # One probe covers the tasks whose point is a surface behind a trigger
    # (eval/reveal.rb): open it with a click, close it with Escape, see
    # focus come back, open it again from the keyboard. It runs the same
    # steps on both arms and asks nothing about how either is built: no
    # role, class or attribute is read, only what becomes visible, where
    # focus is, and real input. Markup is the gates' subject, not this
    # tier's.
    module Probes
      # The checks, in the order they run. A task passes when all hold.
      STEPS = %w[opens escape_closes focus_returns keyboard_opens].freeze

      # What each step means, for a report.
      MEANING = {
        "opens" => "a click on the trigger shows something that was not on screen",
        "escape_closes" => "Escape takes it away again",
        "focus_returns" => "focus is back on the trigger afterwards",
        "keyboard_opens" => "Enter on the focused trigger shows it again"
      }.freeze

      # Counts what a person could see: elements with a box inside the
      # window that are not hidden, plus the characters of visible text.
      SEEN = <<~JS
        (() => {
          let boxes = 0
          for (const el of document.body.querySelectorAll('*')) {
            const r = el.getBoundingClientRect()
            const s = getComputedStyle(el)
            if (r.width > 0 && r.height > 0 && r.bottom > 0 && r.right > 0 && r.top < innerHeight &&
                r.left < innerWidth && s.visibility !== 'hidden' && s.display !== 'none' && Number(s.opacity) > 0) boxes++
          }
          return [boxes, document.body.innerText.length]
        })()
      JS

      # Marks the control a person would use for the trigger: the element
      # carrying the text, or the nearest thing around it that takes focus.
      MARK = <<~JS
        ((el) => {
          const control = el.closest('button, summary, a[href], input, select, textarea, [tabindex]:not([tabindex="-1"])') || el
          document.querySelectorAll('[data-probe-trigger]').forEach((old) => old.removeAttribute('data-probe-trigger'))
          control.setAttribute('data-probe-trigger', '')
          return control.tagName.toLowerCase()
        })(arguments[0])
      JS

      # Whether focus is on the marked control or inside it.
      FOCUSED = "(() => { const t = document.querySelector('[data-probe-trigger]'); " \
                "return !!t && (t === document.activeElement || t.contains(document.activeElement)) })()"

      class << self
        # Runs the probe on one arm's page. The page is loaded twice, so
        # the keyboard step starts from a page nothing has touched and its
        # answer does not depend on how the steps before it went.
        #
        # @param session [Capybara::Session] the browser session
        # @param visit [#call] loads the arm's page afresh
        # @param find [#call] returns the trigger on the loaded page (the
        #   capture rig's own finder over the task's candidate texts), or nil
        # @param settle [Float] seconds to let the page settle after input
        # @return [Hash] each step's outcome, "pass", and a "note" for a failure
        def run(session, visit:, find:, settle: 0.4)
          steps = {}
          visit.call
          target = find.call
          return verdict({}, "no visible trigger to use") if target.nil?

          session.driver.execute_script(MARK, target.native)
          before = seen(session)
          target.click
          sleep settle
          steps["opens"] = more?(seen(session), before)
          press(session, :escape, settle)
          steps["escape_closes"] = steps["opens"] && !more?(seen(session), before)
          steps["focus_returns"] = session.evaluate_script(FOCUSED)
          steps["keyboard_opens"] = keyboard_opens?(session, visit, find, settle)
          verdict(steps)
        rescue StandardError => e
          verdict(steps, "#{e.class}: #{e.message.to_s[0, 120]}")
        end

        # Folds the steps into a record: pass only when every step held.
        #
        # @param steps [Hash{String=>Boolean}] the steps that ran
        # @param note [String, nil] why the probe could not run, if it could not
        # @return [Hash]
        def verdict(steps, note = nil)
          record = STEPS.to_h { |step| [step, steps[step] == true] }
          failed = STEPS.reject { |step| record[step] }
          record.merge("pass" => failed.empty?, "note" => note || (failed.first && "failed: #{MEANING[failed.first]}"))
        end

        # One line per arm for a report.
        #
        # @param results [Hash{String=>Hash{String=>Hash}}] task => arm => record
        # @return [String]
        def summary(results)
          arms = results.values.flat_map(&:keys).uniq.sort
          lines = arms.map do |arm|
            records = results.values.filter_map { |by_arm| by_arm[arm] }
            "#{arm}: #{records.count { |record| record["pass"] }} of #{records.size} pass"
          end
          lines.join("; ")
        end

        private

        def seen(session) = session.evaluate_script(SEEN)

        # Whether more is on screen now than before: more boxes or more text.
        def more?(now, before) = now[0] > before[0] || now[1] > before[1]

        def press(session, key, settle)
          session.driver.browser.keyboard.type(key)
          sleep settle
        end

        # On a fresh page, with focus put on the trigger as a Tab would put
        # it: Enter shows something that was not on screen.
        def keyboard_opens?(session, visit, find, settle)
          visit.call
          target = find.call
          return false if target.nil?

          session.driver.execute_script(MARK, target.native)
          before = seen(session)
          session.execute_script("document.querySelector('[data-probe-trigger]')?.focus()")
          return false unless session.evaluate_script(FOCUSED)

          press(session, :enter, settle)
          more?(seen(session), before)
        end
      end
    end
  end
end
