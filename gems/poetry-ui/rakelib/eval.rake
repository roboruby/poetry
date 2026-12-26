# frozen_string_literal: true

# Overlay-family arms are authored closed behind their triggers (the honest
# resting DOM), so a naive screenshot shows a lone button. One representative
# reveal interaction per task - run IDENTICALLY on both arms (the judge-
# evidence honesty rule): click the trigger, screenshot whatever results.
# An arm whose trigger does nothing captures that truth. Values are candidate
# trigger texts tried in order (both arms' spellings).
# Verdict classes that are not decisions (excluded from the decided-only
# calibration rate).
POETRY_JUDGE_UNDECIDED = %w[inconclusive error].freeze

# The table of reveal clicks lives with the eval's library (eval/reveal.rb):
# the judge reads it too, to say whether a click was made.
require_relative "../eval/reveal"
# What a capture cancels before its picture (see poetry_ui_eval_capture_all).
require_relative "../../../tools/visual/running"
POETRY_EVAL_REVEAL = Poetry::Eval::REVEAL

# What a person would use to open something: tried first, under every spelling.
POETRY_EVAL_CONTROLS = "button, summary, a[href], [role=button], [role=combobox]"
# Controls that declare they open something, for a page whose trigger
# matches none of its task's spellings.
POETRY_EVAL_POPUP_CONTROLS = "button[aria-haspopup], button[aria-expanded], button[popovertarget], " \
                             "[role=combobox], [role=button][aria-haspopup], summary"

# Tags preferred on text-length ties when picking the reveal trigger.
POETRY_EVAL_INTERACTIVE_TAGS = %w[button summary a].freeze

# The innermost visible element carrying the trigger text: matches include
# every wrapper whose text contains the needle, so take the shortest text
# (most specific), preferring real interactive tags on ties. Falls back to
# input values (a raw arm's readonly-input trigger). Matching is
# case-insensitive: generated arms spell their triggers freely
# ("Open settings" vs the table's "Settings"); the frozen captures stay
# byte-identical under this widening - verified at the change.
def poetry_ui_eval_reveal_target(session, candidates)
  patterns = candidates.map { |needle| Regexp.new(Regexp.escape(needle), Regexp::IGNORECASE) }
  # A control a person would use, under any of the task's spellings, comes
  # before a wrapper that merely contains the first one. The searchable
  # select showed why: its trigger reads "Next.js" (the last spelling),
  # the first spelling matched only the wrapper around the whole control,
  # and a click on a wrapper opens nothing - so the arm was photographed
  # closed while the judge was told it had been clicked.
  patterns.each_with_index do |pattern, index|
    controls = session.all(POETRY_EVAL_CONTROLS, text: pattern, visible: true, wait: index.zero? ? 2 : 0)
    return controls.min_by { |el| el.text.length } if controls.any?
  end
  patterns.each do |pattern|
    matches = session.all("button, summary, a, [role=button], [onclick], span, div",
                          text: pattern, visible: true, wait: 0)
    if matches.any?
      return matches.min_by { |el| [el.text.length, POETRY_EVAL_INTERACTIVE_TAGS.index(el.tag_name) || 9] }
    end

    input = session.all("input", visible: true, wait: 0).find { |el| el.value.to_s.match?(pattern) }
    return input if input
  end
  # No spelling on the page: a trigger can read as anything (a date field
  # shows the date the agent chose, which no list of spellings holds). A
  # control that says it opens something is the trigger then. Found on
  # the run of 2026-11-18, where a working date picker was scored as
  # having nothing to click.
  session.all(POETRY_EVAL_POPUP_CONTROLS, visible: true, wait: 0).first
end

def poetry_ui_eval_reveal(session, task)
  candidates = POETRY_EVAL_REVEAL[task]
  return if candidates.nil?

  target = poetry_ui_eval_reveal_target(session, candidates)
  if target.nil?
    puts "  (#{task}: no visible trigger matching #{candidates.inspect} - captured at rest)"
    return
  end
  begin
    target.click
    sleep 0.5 # floating-ui positioning settles; what still moves is cancelled before the picture
  rescue StandardError => e
    puts "  (#{task}: reveal click failed - #{e.class}: #{e.message} - captured at rest)"
  end
end

# The behaviour tier (eval/probes.rb) over every arm of the tasks that have
# a trigger to use: the same steps, in the same browser, on each arm's own
# page. A page that errors is a failed probe with the error as its note.
def poetry_ui_eval_probe_all(runner, only: nil)
  require_relative "../eval/probes"

  session = poetry_ui_browser_session
  POETRY_EVAL_REVEAL.each_with_object({}) do |(task, candidates), results|
    arms = runner.tasks.key?(task) ? runner.arms(task) : {}
    arms = arms.slice(*only) if only
    next if arms.empty?

    results[task] = arms.keys.sort.to_h do |arm|
      record = begin
        Poetry::Eval::Probes.run(session, visit: -> { poetry_ui_visit_preview(session, "/eval/#{task}/#{arm}") },
                                          find: -> { poetry_ui_eval_reveal_target(session, candidates) })
      rescue StandardError => e
        Poetry::Eval::Probes.verdict({}, "page errored: #{e.class}")
      end
      [arm, record]
    end
  end
end

# Prints a probe run as one line per task and arm, then the totals.
def poetry_ui_eval_probe_report(results)
  results.each do |task, arms|
    arms.each do |arm, record|
      steps = Poetry::Eval::Probes::STEPS.map { |step| "#{step} #{record[step] ? "yes" : "no"}" }.join(", ")
      note = record["note"] ? "  (#{record["note"]})" : ""
      puts "  #{task.ljust(18)} #{arm.ljust(13)} #{(record["pass"] ? "PASS" : "FAIL").ljust(5)} #{steps}#{note}"
    end
  end
  puts "behaviour: #{Poetry::Eval::Probes.summary(results)}"
end

# Screenshot every arm the runner can see into captures_root - shared by
# the frozen capture task and the benchmark's generated-arm capture (which
# points the runner and the arms endpoint at a results/<date>/generated
# corpus). Tasks with no arms present (a subset benchmark state) are
# skipped, not errors.
def poetry_ui_eval_capture_all(runner, captures_root, tolerant: false, only: nil)
  require "fileutils"

  session = poetry_ui_browser_session
  count = 0
  # The runner's OWN task set (the page-scale companion gate's
  # tasks are not Runner::TASKS).
  runner.tasks.keys.sort.each do |task|
    arms = runner.arms(task)
    arms = arms.slice(*only) if only
    next if arms.empty?

    dir = captures_root.join(task)
    FileUtils.mkdir_p(dir)
    arms.keys.sort.each do |arm|
      begin
        poetry_ui_visit_preview(session, "/eval/#{task}/#{arm}")
        poetry_ui_eval_reveal(session, task)
      rescue StandardError => e
        # A GENERATED arm may 500 at render (a real authoring failure) -
        # the error state IS the judge's honest evidence, so screenshot it
        # (tolerant mode, benchmark only). Frozen arms stay loud.
        raise unless tolerant

        puts "  (#{task}/#{arm}: page errored - #{e.class} - capturing the error state)"
      end
      # An arm is photographed at rest, as it was while the preview layout
      # stilled every page: a spinner not mid-turn, a fade at its end. The
      # layout no longer does that, so the capture cancels what a
      # stylesheet still runs. It judges nothing here: what an arm moves
      # under reduced motion is the arm's own, and the judge's to weigh.
      session.evaluate_script(Visual::Running::STILL_JS)
      session.driver.save_screenshot(dir.join("#{arm}.png").to_s, full: true)
      count += 1
    end
  end
  count
end

# The judge worker pool (shared by eval:judge and eval:benchmark:judge):
# pull tasks off a queue, stage blind pairs from captures_root, judge, and
# persist every finished task to the partial file (crash insurance). Task
# failures become error-verdict records - the blast-radius rule.
def poetry_ui_eval_judge_run(names:, card:, captures_root:, judge:, partial:)
  require_relative "../eval/parallel"

  results = {}
  concurrency = Integer(ENV.fetch("POETRY_JUDGE_CONCURRENCY", "4"))
  Poetry::Eval::Parallel.each(names, concurrency: concurrency) do |task, lock|
    spec = card["tasks"].fetch(task)
    arms = spec["arms"].keys.sort.to_h do |arm|
      png = captures_root.join(task, "#{arm}.png")
      abort "missing capture #{png} - run the capture task first" unless png.exist?

      [arm, { "capture" => png.to_s, "ledger" => spec["arms"][arm]["cross_arm"] }]
    end
    record = begin
      judge.judge_pair(task: task, brief: spec["description"], arms: arms,
                       revealed: POETRY_EVAL_REVEAL.key?(task))
    rescue Poetry::Eval::Judge::Error => e
      # A task-level failure is a reported verdict class, not a run
      # killer (the blast-radius lesson: call ~180 of 186 once raised
      # and took the whole run's verdicts with it).
      { "brief" => spec["description"], "arms" => arms.keys, "votes" => [],
        "verdict" => "error", "surviving_votes" => 0, "swap_consistency" => 0.0,
        "malformed_votes" => 0, "error" => e.message }
    end
    lock.synchronize do
      results[task] = record
      Poetry::Ui.root.join(partial).write(JSON.pretty_generate(results.sort.to_h))
      puts format("  %<task>-19s %<verdict>-14s swap-consistency %<swap>.2f",
                  task: task, verdict: record["verdict"], swap: record["swap_consistency"])
    end
  end
  results
end

namespace :eval do
  desc "Screenshot every frozen eval arm through the browser rig (the golden-baseline " \
       "settings: light, #{POETRY_BROWSER_VIEWPORT.join("x")}) into eval/captures/ - " \
       "the judge's evidence (not in the default gate - needs Chrome)"
  task capture: :"browser:assets" do
    require_relative "../eval/runner"

    count = poetry_ui_eval_capture_all(Poetry::Eval::Runner.new, Poetry::Ui.root.join("eval/captures"))
    puts "eval capture: #{count} screenshots in eval/captures/ " \
         "(#{Poetry::Eval::Runner::TASKS.size} tasks, viewport #{POETRY_BROWSER_VIEWPORT.join("x")})"
  end

  desc "The behaviour tier over the frozen arms: use each trigger in a real browser, no judge " \
       "-> eval/probes.json (needs Chrome; every poetry arm must pass)"
  task probe: :"browser:assets" do
    require_relative "../eval/runner"

    results = poetry_ui_eval_probe_all(Poetry::Eval::Runner.new)
    path = Poetry::Ui.root.join("eval/probes.json")
    path.write("#{JSON.pretty_generate("schema" => "probes-v1", "steps" => Poetry::Eval::Probes::STEPS,
                                       "tasks" => results)}\n")
    poetry_ui_eval_probe_report(results)
    failed = results.select { |_task, arms| arms["poetry"] && !arms["poetry"]["pass"] }.keys
    abort "eval:probe: the poetry arm fails its own behaviour probe on #{failed.join(", ")}" if failed.any?
  end

  namespace :probe do
    desc "The behaviour probe proved on two pages of its own: a native popover must pass every step " \
         "and a button that does nothing must fail (needs Chrome)"
    task self_test: :"browser:assets" do
      require_relative "../eval/probes"
      require "tmpdir"

      # The controls use the platform alone, so they say nothing about any
      # library: a probe that failed the first would be measuring itself,
      # and one that passed the second would be measuring nothing.
      controls = {
        "native" => %(<button type="button" popovertarget="probe-panel">Open popover</button>\n) +
                    %(<div id="probe-panel" popover><p>Shown by the platform.</p></div>\n),
        "inert" => %(<button type="button">Open popover</button>\n<p hidden>Never shown.</p>\n)
      }
      Dir.mktmpdir("eval-probe-controls") do |root|
        FileUtils.mkdir_p(File.join(root, "floating"))
        controls.each { |arm, html| File.write(File.join(root, "floating", "#{arm}.html.erb"), html) }
        previous = ENV.fetch("POETRY_EVAL_ARMS_ROOT", nil)
        ENV["POETRY_EVAL_ARMS_ROOT"] = root
        session = poetry_ui_browser_session
        results = controls.keys.to_h do |arm|
          [arm, Poetry::Eval::Probes.run(session, visit: lambda {
            poetry_ui_visit_preview(session, "/eval/floating/#{arm}")
          },
                                                  find: -> { poetry_ui_eval_reveal_target(session, ["Open popover"]) })]
        end
        ENV["POETRY_EVAL_ARMS_ROOT"] = previous
        poetry_ui_eval_probe_report("floating" => results)
        abort "eval:probe:self_test: the native popover must pass every step" unless results["native"]["pass"]
        abort "eval:probe:self_test: a button that does nothing must fail" if results["inert"]["pass"]
        puts "eval:probe:self_test: the probe passes what works and fails what does nothing"
      end
    end
  end

  desc "The eval regression net (deterministic - in the default gate): every poetry arm passes " \
       "every cross-arm gate and every diagnostic; every raw arm still fails at least one " \
       "cross-arm gate, so the planted tells survive gate evolution"
  task :verify do
    poetry_ui_boot!
    require_relative "../eval/runner"

    card = Poetry::Eval::Runner.new.scorecard
    failures = []
    card["tasks"].each do |task, spec|
      spec["arms"].each do |arm, result|
        if result["render_error"]
          # A frozen arm must always render; the rescue that keeps a
          # GENERATED corpus scoreable must never let a frozen
          # crash sit quiet here.
          failures << "#{task}/#{arm} failed to render: #{result["render_error"]}"
        elsif result.key?("poetry_only_diagnostics")
          broken = result["cross_arm"].reject { |_, pass| pass }.keys +
                   result["poetry_only_diagnostics"].reject { |_, pass| pass }.keys
          failures << "#{task}/#{arm} fails: #{broken.join(", ")}" unless broken.empty?
        elsif result["cross_arm"].values.all?
          failures << "#{task}/#{arm} passes every cross-arm gate - its planted tell is gone " \
                      "(a gate rewrite stopped catching this arm's authored failure modes)"
        end
      end
    end
    abort "eval verify:\n  #{failures.join("\n  ")}" unless failures.empty?

    puts "eval verify: #{card["tasks"].size} task pairs hold (poetry arms fully green, " \
         "every raw arm still carries a tell)"
  end

  desc "Run the paired LLM judge over the frozen eval arms (the claude CLI; needs eval/captures) " \
       "and write eval/results/<date>/judge-verdicts.json. POETRY_JUDGE_TASKS=a,b filters; " \
       "POETRY_JUDGE_MODEL, POETRY_JUDGE_CONCURRENCY, POETRY_JUDGE_DATE tune."
  task :judge do
    poetry_ui_boot!
    require_relative "../eval/runner"
    require_relative "../eval/judge"
    require_relative "../eval/verdicts"
    require "json"
    require "date"

    runner = Poetry::Eval::Runner.new
    card = runner.scorecard # fresh mechanical ledgers; only cross_arm reaches the judge
    judge = Poetry::Eval::Judge.new

    names = Poetry::Eval::Runner::TASKS.keys.sort
    if (filter = ENV.fetch("POETRY_JUDGE_TASKS", nil))
      names = filter.split(",").map(&:strip)
      unknown = names - Poetry::Eval::Runner::TASKS.keys
      abort "unknown POETRY_JUDGE_TASKS: #{unknown.join(", ")}" unless unknown.empty?
    end

    puts "judging #{names.size} task pairs (model #{judge.model}, " \
         "#{judge.votes_per_order} votes x 2 orders each)..."
    results = poetry_ui_eval_judge_run(
      names: names, card: card, captures_root: Poetry::Ui.root.join("eval/captures"),
      judge: judge, partial: "tmp/eval-judge-partial.json"
    )

    generated_on = ENV.fetch("POETRY_JUDGE_DATE", Date.today.iso8601)
    dir = Poetry::Ui.root.join("eval/results", generated_on)
    dir.mkpath
    path = dir.join("judge-verdicts.json")

    # A subset run (POETRY_JUDGE_TASKS) MERGES into the same-date file:
    # re-judged tasks replace their records, the rest stand, usage
    # accumulates - a single-task re-run never clobbers a calibration.
    results, usage = Poetry::Eval::Verdicts.merge(path, results, Poetry::Eval::Verdicts.usage_of(judge))

    decided = results.reject { |_, record| POETRY_JUDGE_UNDECIDED.include?(record["verdict"]) }
    agreement = decided.count { |_, record| record["verdict"] == "poetry" }
    payload = {
      "schema" => Poetry::Eval::Judge::SCHEMA,
      "prompt_version" => Poetry::Eval::Judge::PROMPT_VERSION,
      "generated_on" => generated_on,
      "model" => judge.model,
      "votes_per_order" => judge.votes_per_order,
      "axes" => Poetry::Eval::Judge::AXES,
      "tasks" => results.sort.to_h,
      "summary" => Poetry::Eval::Verdicts.summary(results, usage),
      "calibration" => {
        "note" => "Frozen arms have known intended winners (the raw arms were authored WITH " \
                  "failure modes): the intended winner is the poetry arm on every task.",
        "intended_winner" => "poetry",
        "agreement_rate" => "#{agreement}/#{results.size}",
        "agreement_rate_decided" => "#{agreement}/#{decided.size}"
      }
    }
    path.write(JSON.pretty_generate(payload))

    puts "verdicts: #{payload["summary"]["verdicts"].map { |verdict, n| "#{verdict} #{n}" }.join(", ")}"
    puts "calibration agreement: #{payload["calibration"]["agreement_rate"]} " \
         "(#{payload["calibration"]["agreement_rate_decided"]} of decided)"
    puts "mean swap-consistency: #{payload["summary"]["mean_swap_consistency"]}"
    puts "usage: #{judge.calls} judge calls this run, $#{payload["summary"]["usage"]["total_cost_usd"]} cumulative"
    puts "verdicts written: #{path}"
  end

  desc "Run the eval harness (frozen task arms, deterministic gates) and emit the scorecard"
  task :scorecard do
    poetry_ui_boot!
    require_relative "../eval/runner"

    card, path = Poetry::Eval::Runner.new.write!
    card["tasks"].each do |task, spec|
      puts "#{task}: #{spec["description"]}"
      spec["arms"].each do |arm, result|
        gates = result["cross_arm"].map { |gate, pass| "#{pass ? "+" : "-"}#{gate}" }.join(" ")
        puts "  #{arm.ljust(14)} cross-arm #{result["cross_arm_score"]}  #{gates}"
        if (diag = result["poetry_only_diagnostics"])
          puts "  #{" ".ljust(14)} diagnostics    #{diag.map { |gate, pass| "#{pass ? "+" : "-"}#{gate}" }.join(" ")}"
        end
      end
    end
    puts "components exercised: #{card["components_exercised"].join(", ")}"
    if (judged = card["judged"])
      tally = judged["verdicts"].values.tally.map { |verdict, n| "#{verdict} #{n}" }.join(", ")
      puts "judged (#{judged["model"]}, #{judged["source"]}): #{tally}; " \
           "calibration agreement #{judged.dig("calibration", "agreement_rate")}"
    end
    puts "scorecard: #{path}"
  end

  # --- The generated-arm benchmark (the thesis test) -----------------------
  #
  # Protocol pre-registered before the run. Stages, each idempotent
  # and resumable, all writing under eval/results/<POETRY_BENCH_DATE>/:
  #
  #   hosts     build the twin fixture hosts (token-free)
  #   generate  62 claude CLI agents write the arms  -> generated/, manifest
  #   score     mechanical gate array on generated arms -> generated-scorecard.json
  #   capture   superset-stylesheet screenshots -> captures/
  #   judge     the paired judge -> benchmark-verdicts.json (NEVER
  #             judge-verdicts.json - that file is the frozen calibration)
  #   aggregate fold everything -> results.json (schema results-v1)
  #
  # Env: POETRY_BENCH_DATE, POETRY_BENCH_MODEL, POETRY_BENCH_MAX_TURNS,
  # POETRY_BENCH_HOSTS, POETRY_BENCH_TASKS, POETRY_BENCH_CONCURRENCY,
  # POETRY_BENCH_FORCE=1 (regenerate), plus the POETRY_JUDGE_* family.
  namespace :benchmark do
    desc "Build the twin fixture hosts (A: installed poetry surface; B: raw-Tailwind twin)"
    task :hosts do
      poetry_ui_boot!
      require_relative "../eval/benchmark"

      a, b = Poetry::Eval::Benchmark.new(results_root: poetry_bench_results_root).build_hosts!
      puts "twin hosts built:\n  A #{a}\n  B #{b}"
    end

    desc "Generate every benchmark arm (claude CLI agents in the twin hosts; resumable)"
    task :generate do
      poetry_ui_boot!
      require_relative "../eval/runner"
      require_relative "../eval/benchmark"
      require_relative "../eval/manifest"
      require_relative "../eval/parallel"

      bench = Poetry::Eval::Benchmark.new(results_root: poetry_bench_results_root)
      bench.build_hosts!
      manifest = Poetry::Eval::Manifest.new(poetry_bench_results_root.join("generation-manifest.json"))
      manifest.config = { "model" => bench.model, "max_turns" => bench.max_turns,
                          "guided" => Poetry::Eval::Benchmark.guided?,
                          "build_page_available" => Poetry::Eval::Benchmark.build_page_available?,
                          "installed" => Poetry::Eval::Benchmark.installed?,
                          "brand" => Poetry::Eval::Benchmark.brand,
                          "shell" => Poetry::Eval::Benchmark.shell?,
                          "check_wording" => Poetry::Eval::Benchmark.check_wording,
                          "skill_layout" => Poetry::Eval::Benchmark.skill_layout,
                          "toolbelts" => Poetry::Eval::Benchmark.resolved_toolbelts }
      prior_receipted = manifest.prior_receipted

      units = poetry_bench_task_names.flat_map do |task|
        Poetry::Eval::Benchmark::ARM_HOSTS.keys.map { |arm| [task, arm] }
      end
      # POETRY_BENCH_ARMS=poetry regenerates only the treated arm (a
      # remediation re-run keeps the control arm's pre-registered
      # sample frozen - resampling the control would confound the delta).
      if (arm_filter = ENV.fetch("POETRY_BENCH_ARMS", nil))
        arms = arm_filter.split(",").map(&:strip)
        unknown = arms - Poetry::Eval::Benchmark::ARM_HOSTS.keys
        abort "unknown POETRY_BENCH_ARMS: #{unknown.join(", ")}" unless unknown.empty?
        units = units.select { |_task, arm| arms.include?(arm) }
      end
      units = manifest.pending(units, force: ENV["POETRY_BENCH_FORCE"] == "1") do |task, arm|
        poetry_bench_results_root.join("generated", task, "#{arm}.html.erb").exist?
      end
      puts "generating #{units.size} units (model #{bench.model}, max-turns #{bench.max_turns}, " \
           "hosts #{bench.hosts_root}, results #{poetry_bench_results_root})..."

      concurrency = Integer(ENV.fetch("POETRY_BENCH_CONCURRENCY", "4"))
      Poetry::Eval::Parallel.each(units, concurrency: concurrency) do |(task, arm), lock|
        entry = begin
          bench.generate_unit(task: task, arm: arm,
                              brief: poetry_bench_spec_tasks.fetch(task)["description"])
        rescue Poetry::Eval::Benchmark::HermeticityError
          raise # experiment-invalidating - the join re-raises and kills the run
        rescue Poetry::Eval::Benchmark::Error => e
          { "error" => e.message[0, 300], "artifact" => false }
        end
        lock.synchronize do
          manifest.record(task, arm, entry, poetry_bench_manifest_usage(manifest, bench, prior_receipted))
          status = if entry["error"]
                     "ERROR #{entry["error"][0, 60]}"
                   else
                     format("$%<cost>.2f  %<turns>2d turns  %<dur>4.0fs",
                            cost: entry["cost_usd"], turns: entry["num_turns"].to_i,
                            dur: entry["duration_s"])
                   end
          puts format("  %<task>-19s %<arm>-13s %<status>s", task: task, arm: arm, status: status)
        end
      end

      usage = manifest.usage
      puts "generation: #{usage["units_recorded"]} units recorded, " \
           "$#{usage["unit_cost_sum_usd"]} unit-sum, $#{usage["receipted_cost_usd"]} receipted; " \
           "manifest: #{manifest.path}"
    end

    desc "Run the mechanical gate array over the generated arms -> generated-scorecard.json"
    task :score do
      poetry_ui_boot!
      require_relative "../eval/runner"
      require "json"

      card = Poetry::Eval::Runner.new(arms_root: poetry_bench_results_root.join("generated"),
                                      tasks: poetry_bench_spec_tasks)
                                 .scorecard(fold_judged: false)
      card["generated_note"] = "GENERATED arms (benchmark run), deterministic gates. " \
                               "cross_arm gates are the only comparable numbers; poetry_only " \
                               "gates are diagnostics."
      path = poetry_bench_results_root.join("generated-scorecard.json")
      path.write(JSON.pretty_generate(card))
      card["tasks"].each do |task, spec|
        next if spec["arms"].empty?

        scores = spec["arms"].sort.map do |arm, result|
          note = result["render_error"] ? " (render error)" : ""
          "#{arm} #{result["cross_arm_score"]}#{note}"
        end
        puts format("  %<task>-19s %<scores>s", task: task, scores: scores.join("  "))
      end
      puts "generated scorecard: #{path}"
    end

    desc "Screenshot the generated arms (superset stylesheet - no purge bias) -> captures/"
    task capture: :"browser:assets" do
      require_relative "../eval/runner"

      generated = poetry_bench_results_root.join("generated")
      abort "no generated arms at #{generated} - run eval:benchmark:generate first" unless generated.exist?

      # Recompile the capture stylesheet WITH the generated arms as a
      # Tailwind source: a raw arm's arbitrary utilities must render with
      # full fidelity or the judge's evidence is purge-biased.
      # A run generated with a brand is captured with it: the manifest
      # says which, so a capture made later, in another shell, agrees.
      require_relative "../eval/benchmark"
      manifest = poetry_bench_results_root.join("generation-manifest.json")
      brand = (manifest.exist? && JSON.parse(manifest.read).dig("config", "brand")) || Poetry::Eval::Benchmark.brand
      File.write(poetry_ui_dummy_assets_dir.join("poetry.css"),
                 poetry_ui_compile_tailwind(extra_sources: [generated]) +
                 (brand ? Poetry::Eval::Benchmark.brand_css(brand) : ""))
      ENV["POETRY_EVAL_ARMS_ROOT"] = generated.to_s
      count = poetry_ui_eval_capture_all(
        Poetry::Eval::Runner.new(arms_root: generated, tasks: poetry_bench_spec_tasks),
        poetry_bench_results_root.join("captures"), tolerant: true
      )
      puts "benchmark capture: #{count} screenshots in #{poetry_bench_results_root.join("captures")}"
    end

    desc "The behaviour tier over the generated arms: use each trigger in a real browser, no judge " \
         "-> generated-probes.json"
    task probe: :"browser:assets" do
      require_relative "../eval/runner"

      generated = poetry_bench_results_root.join("generated")
      abort "no generated arms at #{generated} - run eval:benchmark:generate first" unless generated.exist?

      File.write(poetry_ui_dummy_assets_dir.join("poetry.css"),
                 poetry_ui_compile_tailwind(extra_sources: [generated]))
      ENV["POETRY_EVAL_ARMS_ROOT"] = generated.to_s
      results = poetry_ui_eval_probe_all(Poetry::Eval::Runner.new(arms_root: generated, tasks: poetry_bench_spec_tasks))
      path = poetry_bench_results_root.join(ENV.fetch("POETRY_BENCH_PROBES", "generated-probes.json"))
      path.write("#{JSON.pretty_generate("schema" => "probes-v1", "steps" => Poetry::Eval::Probes::STEPS,
                                         "tasks" => results)}\n")
      poetry_ui_eval_probe_report(results)
      puts "behaviour probes: #{path}"
    end

    desc "Theme-variant recapture: poetry arms under POETRY_BENCH_THEME, raw PNGs reused byte-for-byte"
    task capture_themed: :"browser:assets" do
      require_relative "../eval/runner"
      require "fileutils"

      # The theme sensitivity pass: SAME generated markup (poetry
      # components are theme-agnostic by construction - cn-* names resolve
      # through the theme layer), recaptured under a shipped rich theme.
      # The raw arm's evidence is reused from the source run untouched: raw
      # utilities restate their colors inline and must not shift under a
      # theme's base layer, so the judge compares themed poetry against the
      # exact raw pixels the pre-registered run judged.
      theme = ENV.fetch("POETRY_BENCH_THEME", "vega")
      source = Pathname(ENV.fetch("POETRY_BENCH_SOURCE"))
      generated = source.join("generated")
      abort "no generated arms at #{generated}" unless generated.exist?

      captures = poetry_bench_results_root.join(ENV.fetch("POETRY_BENCH_CAPTURES_DIR", "captures-themed-#{theme}"))
      File.write(poetry_ui_dummy_assets_dir.join("poetry.css"),
                 poetry_ui_compile_tailwind(theme: theme, extra_sources: [generated]))
      ENV["POETRY_EVAL_ARMS_ROOT"] = generated.to_s
      count = poetry_ui_eval_capture_all(Poetry::Eval::Runner.new(arms_root: generated), captures,
                                         tolerant: true, only: ["poetry"])
      copied = Dir.glob(source.join("captures/*/raw_tailwind.png").to_s).sum do |png|
        task_dir = captures.join(File.basename(File.dirname(png)))
        FileUtils.mkdir_p(task_dir)
        FileUtils.cp(png, task_dir.join("raw_tailwind.png"))
        1
      end
      puts "themed capture (#{theme}): #{count} poetry screenshots + #{copied} raw reused in #{captures}"
    end

    desc "Judge the generated pairs (the paired judge) -> benchmark-verdicts.json"
    task :judge do
      poetry_ui_boot!
      require_relative "../eval/runner"
      require_relative "../eval/judge"
      require_relative "../eval/verdicts"
      require_relative "../eval/benchmark"
      require "json"
      require "date"
      require "tmpdir"

      # Variant runs point SOURCE at the arms/captures to judge and
      # VERDICTS at their own output file - the default remains this run's
      # own dir end-to-end.
      source = Pathname(ENV.fetch("POETRY_BENCH_SOURCE", poetry_bench_results_root.to_s))
      generated = source.join("generated")
      captures = poetry_bench_results_root.join(ENV.fetch("POETRY_BENCH_CAPTURES_DIR", "captures"))
      card = Poetry::Eval::Runner.new(arms_root: generated, tasks: poetry_bench_spec_tasks)
                                 .scorecard(fold_judged: false)
      # POETRY_JUDGE_VOTES deepens the anti-bias harness (votes per
      # presentation order; the default 3 = 6 calls/pair, 5 = 10). Pair a
      # non-default depth with POETRY_BENCH_VERDICTS so the canonical
      # verdicts file stays frozen.
      judge = Poetry::Eval::Judge.new(
        workdir: File.join(Dir.tmpdir, "ui-eval-bench-judge"),
        votes_per_order: Integer(ENV.fetch("POETRY_JUDGE_VOTES", Poetry::Eval::Judge::VOTES_PER_ORDER))
      )

      names = poetry_bench_task_names.select do |task|
        card["tasks"].fetch(task)["arms"].size == 2 &&
          Poetry::Eval::Benchmark::ARM_HOSTS.keys.all? { |arm| captures.join(task, "#{arm}.png").exist? }
      end
      skipped = poetry_bench_task_names - names
      puts "skipping #{skipped.size} tasks without complete pairs+captures: #{skipped.join(", ")}" if skipped.any?

      path = poetry_bench_results_root.join(ENV.fetch("POETRY_BENCH_VERDICTS", "benchmark-verdicts.json"))
      puts "judging #{names.size} generated pairs (model #{judge.model}, " \
           "#{judge.votes_per_order} votes x 2 orders each) -> #{path.basename}..."
      results = poetry_ui_eval_judge_run(
        names: names, card: card, captures_root: captures,
        judge: judge, partial: "tmp/eval-bench-judge-partial-#{path.basename(".json")}.json"
      )
      results, usage = Poetry::Eval::Verdicts.merge(path, results, Poetry::Eval::Verdicts.usage_of(judge))

      payload = {
        "schema" => Poetry::Eval::Judge::SCHEMA,
        "prompt_version" => Poetry::Eval::Judge::PROMPT_VERSION,
        "context" => "generated-arm benchmark - agent output, unknown intended winner; " \
                     "no calibration key by design (the frozen-arm judge-verdicts.json carries it)",
        "generated_on" => ENV.fetch("POETRY_BENCH_DATE", Date.today.iso8601),
        "model" => judge.model,
        "votes_per_order" => judge.votes_per_order,
        "axes" => Poetry::Eval::Judge::AXES,
        "tasks" => results.sort.to_h,
        "summary" => Poetry::Eval::Verdicts.summary(results, usage)
      }
      path.write(JSON.pretty_generate(payload))

      puts "verdicts: #{payload["summary"]["verdicts"].map { |verdict, n| "#{verdict} #{n}" }.join(", ")}"
      puts "mean swap-consistency: #{payload["summary"]["mean_swap_consistency"]}"
      puts "usage: #{judge.calls} judge calls this run, $#{usage["total_cost_usd"]} cumulative"
      puts "verdicts written: #{path}"
    end

    desc "Fold generation + gates + verdicts into results.json (schema results-v1)"
    task :aggregate do
      poetry_ui_boot!
      require_relative "../eval/benchmark"
      require "json"
      require "date"

      root = poetry_bench_results_root
      # Variant folds (vote-depth re-judge): POETRY_BENCH_VERDICTS
      # names the verdicts input and POETRY_BENCH_RESULTS the output, so a
      # re-judge aggregates alongside the canonical results.json, never
      # over it.
      verdicts_path = root.join(ENV.fetch("POETRY_BENCH_VERDICTS", "benchmark-verdicts.json"))
      payload = Poetry::Eval::Benchmark.aggregate(
        scorecard: JSON.parse(root.join("generated-scorecard.json").read),
        verdicts: JSON.parse(verdicts_path.read),
        manifest: JSON.parse(root.join("generation-manifest.json").read),
        meta: {
          "generated_on" => ENV.fetch("POETRY_BENCH_DATE", Date.today.iso8601),
          "generation" => JSON.parse(root.join("generation-manifest.json").read)
                              .values_at("config", "usage").compact.reduce(:merge),
          "protocol_notes" => [
            "hermetic generation: claude CLI cwd'd into twin tmp hosts; host B tree+prompt " \
            "asserted free of the house name (HermeticityError aborts the run)",
            "one identical generation prompt for both arms; the treatment lives in host files",
            "symmetric no-<script> rule; native HTML capabilities allowed on both arms",
            "capture stylesheet compiled with the generated arms as a Tailwind source (no purge bias)"
          ]
        }
      )
      path = root.join(ENV.fetch("POETRY_BENCH_RESULTS", "results.json"))
      path.write(JSON.pretty_generate(payload))

      summary = payload["summary"]
      puts "benchmark: #{summary["overall"].map { |verdict, n| "#{verdict} #{n}" }.join(", ")} " \
           "(#{payload["tasks"].size} pairs; incomplete: #{payload["incomplete"].size})"
      win = summary["win_rate"]
      puts "win rate: headline #{win["poetry_headline"]["n"]}/#{win["poetry_headline"]["of"]}, " \
           "decided #{win["poetry_decided"]["n"]}/#{win["poetry_decided"]["of"]}"
      summary["axes"].each do |axis, tally|
        puts format("  axis %<axis>-12s %<tally>s", axis: axis,
                                                    tally: tally.map { |winner, n| "#{winner} #{n}" }.join(", "))
      end
      payload["predictions"].each do |key, record|
        outcome = record.key?("held") ? "held: #{record["held"]}" : "triggered: #{record["triggered"]}"
        puts "#{key}: #{outcome}"
      end
      puts "results: #{path}"
    end

    desc "The full benchmark pipeline: generate -> score -> capture -> judge -> aggregate"
    task run: %i[generate score capture judge aggregate]
  end

  # Degradation mode: multi-turn convention-survival over the
  # pre-registered 10-brief sample. The generate stage is its own driver
  # (conversation chains + probes); every downstream stage is the UNCHANGED
  # eval:benchmark machinery pointed at the probe dirs (they are
  # benchmark-run shaped on purpose). Root: eval/results/<date>-degradation
  # with p0/p1/p2 probe runs inside.
  namespace :degradation do
    desc "Run the 10-brief x 2-arm degradation conversations -> probe dirs + degradation-manifest.json"
    task :generate do
      poetry_ui_boot!
      require_relative "../eval/degradation"
      require "json"

      require_relative "../eval/manifest"
      require_relative "../eval/parallel"

      deg = Poetry::Eval::Degradation.new(results_root: poetry_degradation_root)
      deg.build_hosts!
      manifest = Poetry::Eval::Manifest.new(poetry_degradation_root.join("degradation-manifest.json"))
      manifest.config = {
        "model" => deg.model, "sample" => Poetry::Eval::Degradation::SAMPLE,
        "budgets" => Poetry::Eval::Degradation::BUDGETS,
        "sequence" => Poetry::Eval::Degradation::SEQUENCE.map { |step| step.compact.join(":") },
        "toolbelts" => Poetry::Eval::Degradation::TOOLBELTS
      }
      prior_receipted = manifest.prior_receipted

      # POETRY_BENCH_TASKS chunks the run (long
      # CLI-spawning rakes die to SIGTERM in the background - foreground
      # chunks are the kill-proof procedure; the manifest resumes exactly).
      sample = Poetry::Eval::Degradation::SAMPLE
      if (filter = ENV.fetch("POETRY_BENCH_TASKS", nil))
        names = filter.split(",").map(&:strip)
        unknown = names - sample
        abort "unknown POETRY_BENCH_TASKS: #{unknown.join(", ")}" unless unknown.empty?
        sample = names
      end
      units = sample.flat_map do |task|
        Poetry::Eval::Degradation::ARM_HOSTS.keys.map { |arm| [task, arm] }
      end
      units = manifest.pending(units, force: ENV["POETRY_BENCH_FORCE"] == "1") do |task, arm|
        Poetry::Eval::Degradation::PROBES.all? do |probe|
          poetry_degradation_root.join(probe, "generated", task, "#{arm}.html.erb").exist?
        end
      end
      puts "degradation: #{units.size} conversations (model #{deg.model}, " \
           "#{Poetry::Eval::Degradation::SEQUENCE.count { |step, _k, _i| step == :message }} messages each) " \
           "-> #{poetry_degradation_root}..."

      concurrency = Integer(ENV.fetch("POETRY_BENCH_CONCURRENCY", "4"))
      Poetry::Eval::Parallel.each(units, concurrency: concurrency) do |(task_name, arm), lock|
        entry = begin
          deg.degrade_unit(task: task_name, arm: arm,
                           brief: Poetry::Eval::Runner::TASKS.fetch(task_name)["description"])
        rescue Poetry::Eval::Benchmark::HermeticityError
          raise
        rescue Poetry::Eval::Benchmark::Error => e
          { "error" => e.message[0, 300] }
        end
        lock.synchronize do
          manifest.record(task_name, arm, entry, poetry_degradation_usage(manifest, deg, prior_receipted))
          status = if entry["error"]
                     "ERROR #{entry["error"][0, 60]}"
                   else
                     cost = entry["messages"].sum { |message| message["cost_usd"].to_f }
                     format("$%<cost>.2f  probes %<probes>s", cost: cost,
                                                              probes: entry["probes"].values.join("/"))
                   end
          puts format("  %<task>-19s %<arm>-13s %<status>s", task: task_name, arm: arm, status: status)
        end
      end
      puts "degradation manifest: #{manifest.path} ($#{manifest.usage["receipted_cost_usd"]} receipted)"
    end

    desc "Score all three probes through the benchmark score stage"
    task :score do
      require_relative "../eval/degradation"
      poetry_degradation_stage("score", Poetry::Eval::Degradation::PROBES)
    end

    desc "Capture the judged probes (p0, p2) through the benchmark capture stage"
    task :capture do
      require_relative "../eval/degradation"
      poetry_degradation_stage("capture", Poetry::Eval::Degradation::JUDGED_PROBES)
    end

    desc "Judge the p0 and p2 pairs through the benchmark judge stage"
    task :judge do
      require_relative "../eval/degradation"
      poetry_degradation_stage("judge", Poetry::Eval::Degradation::JUDGED_PROBES)
    end

    desc "Fold probes + verdicts + manifest into degradation-results.json (schema degradation-v1)"
    task :aggregate do
      poetry_ui_boot!
      require_relative "../eval/degradation"
      require "json"
      require "date"

      root = poetry_degradation_root
      scorecards = Poetry::Eval::Degradation::PROBES.to_h do |probe|
        [probe, JSON.parse(root.join(probe, "generated-scorecard.json").read)]
      end
      verdicts = Poetry::Eval::Degradation::JUDGED_PROBES.to_h do |probe|
        [probe, JSON.parse(root.join(probe, "benchmark-verdicts.json").read)]
      end
      artifacts = Poetry::Eval::Degradation::PROBES.to_h do |probe|
        [probe, Poetry::Eval::Degradation::SAMPLE.to_h do |task|
          [task, Poetry::Eval::Degradation::ARM_HOSTS.keys.to_h do |arm|
            path = root.join(probe, "generated", task, "#{arm}.html.erb")
            [arm, path.exist? ? path.read : ""]
          end]
        end]
      end
      payload = Poetry::Eval::Degradation.aggregate(
        scorecards: scorecards, verdicts: verdicts, artifacts: artifacts,
        manifest: JSON.parse(root.join("degradation-manifest.json").read),
        meta: {
          "generated_on" => ENV.fetch("POETRY_BENCH_DATE", Date.today.iso8601),
          "protocol_notes" => [
            "multi-turn continuation via claude -p --resume (session chain per unit)",
            "probes p0/p1/p2 at the pre-registered depths; p1 mechanical-only",
            "fillers are chat-only by instruction; the distractor is a temptation, never an order",
            "budget exhaustion on a follow-up is recorded data, never a unit error"
          ]
        }
      )
      path = root.join("degradation-results.json")
      path.write(JSON.pretty_generate(payload))
      summary = payload["summary"]
      puts "pass rates: #{summary["probe_pass_rates"].map do |arm, rates|
        "#{arm} #{rates.values.join(" -> ")}"
      end.join("  |  ")}"
      puts "drop p0->p2: #{summary["drop_p0_to_p2"].map { |arm, drop| "#{arm} #{drop}" }.join(", ")}"
      puts "judged poetry wins: #{summary["judged_poetry_wins"].map { |probe, n| "#{probe} #{n}" }.join(", ")}"
      summary["predictions"].each do |key, record|
        puts "#{key}: #{record["pass"] ? "PASS" : "FAIL"} - #{record["detail"]}"
      end
      puts "results: #{path}"
    end

    desc "The full degradation pipeline: generate -> score -> capture -> judge -> aggregate"
    task run: %i[generate score capture judge aggregate]
  end

  # The check-wording run's result (protocol: eval/wording.md): the six
  # manifests under eval/results/<POETRY_WORDING_RUN>/{rails,poetry}-{1,2,3}
  # and the errors the check finds in each page, folded into results.json.
  # Token-free: it reads what the generate stage wrote.
  namespace :wording do
    desc "Fold the check-wording run's manifests and pages into its results.json (POETRY_WORDING_RUN names the run)"
    task :report do
      poetry_ui_boot!
      require_relative "../eval/wording"

      run = Poetry::Ui.root.join("eval/results", ENV.fetch("POETRY_WORDING_RUN"))
      catalog = Poetry::Ui::CheckCatalog.build(root: Rails.root)
      units = Poetry::Eval::Wording::WORDINGS.to_h do |wording|
        trials = Dir.glob(run.join("#{wording}-*").to_s)
        read = trials.flat_map do |trial|
          manifest = JSON.parse(File.read(File.join(trial, "generation-manifest.json")))
          manifest.fetch("units").filter_map do |task, arms|
            entry = arms["poetry"] or next
            page = File.join(trial, "generated", task, "poetry.html.erb")
            errors = if File.file?(page)
                       Poetry::Core::Check.lint(File.read(page), catalog: catalog)
                                          .count { |finding| finding.severity == :error }
                     end
            Poetry::Eval::Wording.unit(entry, errors: errors).merge("task" => task, "trial" => File.basename(trial))
          end
        end
        [wording, read]
      end
      result = Poetry::Eval::Wording.result(units).merge("units" => units)
      run.join("results.json").write("#{JSON.pretty_generate(result)}\n")
      result.fetch("wordings").each do |wording, pooled|
        puts format("%<wording>-7s %<units>2d units, checked %<checked>2d, checked last %<last>2d, " \
                    "pages with errors %<pages>2d, median %<seconds>ss and %<turns>s turns, $%<cost>.2f (%<by>s)",
                    wording: wording, units: pooled["units"], checked: pooled["checked"],
                    last: pooled["checked_last"], pages: pooled["pages_with_errors"],
                    seconds: pooled["median_duration_s"], turns: pooled["median_turns"], cost: pooled["cost_usd"],
                    by: pooled["by_command"].map { |name, count| "#{name} #{count}" }.join(", "))
      end
      result.fetch("predictions").each { |name, held| puts "#{name}: #{held.inspect}" }
      puts "results: #{run.join("results.json")}"
    end
  end

  # The routing run's result (protocol: eval/routing.md): the manifests
  # under eval/results/<POETRY_ROUTING_RUN>/{family,show}-{1,2,3} and what
  # the check finds in each page (errors, warnings, the design tier's
  # warnings), folded into results.json. Token-free: it reads what the
  # generate stage wrote.
  namespace :routing do
    desc "Fold the routing run's manifests and pages into its results.json (POETRY_ROUTING_RUN names the run)"
    task :report do
      poetry_ui_boot!
      require_relative "../eval/routing"

      run = Poetry::Ui.root.join("eval/results", ENV.fetch("POETRY_ROUTING_RUN"))
      catalog = Poetry::Ui::CheckCatalog.build(root: Rails.root)
      units = Poetry::Eval::Routing::ROUTES.to_h do |route|
        read = Dir.glob(run.join("#{route}-*").to_s).flat_map do |trial|
          manifest = JSON.parse(File.read(File.join(trial, "generation-manifest.json")))
          manifest.fetch("units").filter_map do |task, arms|
            entry = arms["poetry"] or next
            page = File.join(trial, "generated", task, "poetry.html.erb")
            findings = if File.file?(page)
                         found = Poetry::Core::Check.lint(File.read(page), catalog: catalog)
                         { "errors" => found.count { |finding| finding.severity == :error },
                           "warnings" => found.count { |finding| finding.severity == :warning },
                           "design" => Poetry::Core::DesignLint.lint(File.read(page)).size }
                       end
            Poetry::Eval::Routing.unit(entry, findings: findings)
                                 .merge("task" => task, "trial" => File.basename(trial))
          end
        end
        [route, read]
      end
      result = Poetry::Eval::Routing.result(units).merge("units" => units)
      run.join("results.json").write("#{JSON.pretty_generate(result)}\n")
      result.fetch("routes").each do |route, pooled|
        puts format("%<route>-6s %<units>2d units, $%<mean>.3f a unit ($%<cost>.2f), median %<turns>s turns; read " \
                    "%<family>s of family files and %<line>s from the command line a unit; opened a family " \
                    "file %<opened>d; pages with errors %<pages>d, warnings %<warnings>d, design %<design>d (%<ran>s)",
                    route: route, units: pooled["units"], mean: pooled["mean_cost_usd"].to_f, cost: pooled["cost_usd"],
                    turns: pooled["median_turns"], family: pooled["mean_read_family"],
                    line: pooled["mean_read_command_line"], opened: pooled["opened_a_family_file"],
                    pages: pooled["pages_with_errors"], warnings: pooled["warnings_left"],
                    design: pooled["design_left"],
                    ran: pooled["ran"].map { |name, count| "#{name} #{count}" }.join(", "))
      end
      result.fetch("predictions").each { |name, held| puts "#{name}: #{held.inspect}" }
      puts "results: #{run.join("results.json")}"
    end
  end

  # The layout run (protocol: eval/layout.md): the usage skill cut by
  # component and by block against the layout it replaced, a file a
  # family. `run` is the whole of it as one command, six trials that
  # alternate; `report` folds what they left into results.json and is
  # token-free.
  namespace :layout do
    desc "The layout run: three trials of each layout, alternating, 72 units and real token cost " \
         "(POETRY_LAYOUT_RUN names the run; POETRY_LAYOUT_DRY=1 builds both layouts' hosts and calls no agent)"
    task :run do
      poetry_ui_boot!
      require_relative "../eval/benchmark"
      require_relative "../eval/layout"

      layout = Poetry::Eval::Layout
      run = ENV.fetch("POETRY_LAYOUT_RUN") { "#{Date.today.iso8601}-layout" }
      hosts = Pathname(ENV.fetch("POETRY_BENCH_HOSTS") { File.join(Dir.tmpdir, "ui-eval-layout-hosts") })
      cap = Float(ENV.fetch("POETRY_LAYOUT_CAP", layout::CAP))
      trials = ENV.fetch("POETRY_LAYOUT_TRIALS", layout::TRIALS.join(",")).split(",").map(&:strip)
      unknown = trials - layout::TRIALS
      abort "unknown POETRY_LAYOUT_TRIALS: #{unknown.join(", ")}" unless unknown.empty?

      next poetry_layout_dry(run, hosts, trials) if ENV["POETRY_LAYOUT_DRY"] == "1"

      trials.each do |trial|
        spent = poetry_layout_spent(run)
        if spent + layout::ONE_TRIAL > cap
          abort format("STOPPED before %<trial>s: $%<spent>.2f spent, and one more trial could pass the cap of " \
                       "$%<cap>.2f", trial: trial, spent: spent, cap: cap)
        end

        started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
        # A trial is a process of its own, begun with its knobs in its
        # environment. Set in this one they would be lost to the units:
        # the harness calls the agent outside the bundle, and for as long
        # as one call runs every thread sees the environment the process
        # began with.
        generated = system(poetry_layout_knobs(run, hosts, trial), "bundle", "exec", "rake",
                           "eval:benchmark:generate", chdir: Poetry::Ui.root.to_s)
        units = poetry_layout_units(run, trial)
        errored = units.count { |unit| unit["error"] }
        puts format("TRIAL %<trial>s: %<units>d units, %<errored>d errored, $%<cost>.2f, %<minutes>.1f min; " \
                    "total $%<total>.2f",
                    trial: trial, units: units.size, errored: errored, cost: units.sum { |unit| unit["cost_usd"].to_f },
                    minutes: (Process.clock_gettime(Process::CLOCK_MONOTONIC) - started) / 60,
                    total: poetry_layout_spent(run))
        unless generated && errored.zero? && units.size == poetry_layout_briefs.size
          abort "FAILED #{trial}: a unit errored or is missing; the manifest says which. Run the task again to resume."
        end
      end
      next unless trials == layout::TRIALS

      ENV["POETRY_LAYOUT_RUN"] = run
      Rake::Task["eval:layout:report"].invoke
    end

    desc "Fold the layout run's manifests and pages into its results.json (POETRY_LAYOUT_RUN names the run)"
    task :report do
      poetry_ui_boot!
      require_relative "../eval/layout"

      run = Poetry::Ui.root.join("eval/results", ENV.fetch("POETRY_LAYOUT_RUN"))
      catalog = Poetry::Ui::CheckCatalog.build(root: Rails.root)
      units = Poetry::Eval::Layout::LAYOUTS.to_h do |layout|
        read = Dir.glob(run.join("#{layout}-*").to_s).flat_map do |trial|
          manifest = JSON.parse(File.read(File.join(trial, "generation-manifest.json")))
          manifest.fetch("units").filter_map do |task, arms|
            entry = arms["poetry"] or next
            page = File.join(trial, "generated", task, "poetry.html.erb")
            findings = if File.file?(page)
                         found = Poetry::Core::Check.lint(File.read(page), catalog: catalog)
                         { "errors" => found.count { |finding| finding.severity == :error },
                           "warnings" => found.count { |finding| finding.severity == :warning },
                           "design" => Poetry::Core::DesignLint.lint(File.read(page)).size }
                       end
            Poetry::Eval::Layout.unit(entry, findings: findings)
                                .merge("task" => task, "trial" => File.basename(trial))
          end
        end
        [layout, read]
      end
      result = Poetry::Eval::Layout.result(units).merge("units" => units)
      run.join("results.json").write("#{JSON.pretty_generate(result)}\n")
      result.fetch("layouts").each do |layout, pooled|
        puts format("%<layout>-8s %<units>2d units, $%<mean>.3f a unit ($%<cost>.2f), median %<turns>s turns; read " \
                    "%<references>s of reference files in %<files>s files a unit (opened none %<none>d), %<all>s " \
                    "in all; pages with errors %<pages>d, warnings %<warnings>d, design %<design>d (%<ran>s)",
                    layout: layout, units: pooled["units"], mean: pooled["mean_cost_usd"].to_f,
                    cost: pooled["cost_usd"], turns: pooled["median_turns"],
                    references: pooled["mean_read_references"], files: pooled["median_reference_files"],
                    none: pooled["opened_no_reference_file"], all: pooled["mean_read_all"],
                    pages: pooled["pages_with_errors"], warnings: pooled["warnings_left"],
                    design: pooled["design_left"],
                    ran: pooled["ran"].map { |name, count| "#{name} #{count}" }.join(", "))
      end
      result.fetch("predictions").each { |name, held| puts "#{name}: #{held.inspect}" }
      puts "ship: #{result["ship"].inspect}"
      puts "results: #{run.join("results.json")}"
    end
  end
end

# The layout run's briefs: the page-scale set, or the ones
# POETRY_BENCH_TASKS names (one unit, to prove a run before buying it).
def poetry_layout_briefs
  require_relative "../eval/pagescale"
  named = ENV.fetch("POETRY_BENCH_TASKS", nil)
  named ? named.split(",").map(&:strip) : Poetry::Eval::Pagescale::TASKS.keys
end

# The harness's knobs for one trial of the layout run: the shell belt
# with what an install leaves, the Poetry host only, the page-scale
# briefs, the trial's layout, its own results folder and its own hosts.
def poetry_layout_knobs(run, hosts, trial)
  layout, number = trial.split("-")
  { "POETRY_BENCH_SPEC" => "pagescale", "POETRY_BENCH_ARMS" => "poetry", "POETRY_BENCH_SHELL" => "1",
    "POETRY_BENCH_INSTALLED" => "1", "POETRY_BENCH_SKILL_LAYOUT" => layout,
    "POETRY_BENCH_DATE" => "#{run}/#{trial}",
    "POETRY_BENCH_HOSTS" => hosts.join("#{Poetry::Eval::Layout::HOSTS.fetch(layout)}-#{number}").to_s }
end

# A block run with knobs in this process's environment, put back after.
# For the dry run alone, which builds hosts and calls no agent: a trial
# that calls one is a process of its own.
def poetry_layout_with(knobs)
  kept = knobs.keys.to_h { |name| [name, ENV.fetch(name, nil)] }
  knobs.each { |name, value| ENV[name] = value }
  yield
ensure
  kept.each { |name, value| ENV[name] = value }
end

# The recorded units of one trial of the layout run.
def poetry_layout_units(run, trial)
  path = Poetry::Ui.root.join("eval/results", run, trial, "generation-manifest.json")
  path.file? ? JSON.parse(path.read).fetch("units").values.filter_map { |arms| arms["poetry"] } : []
end

# What the layout run has spent so far: every attempt its manifests receipted.
def poetry_layout_spent(run)
  Poetry::Eval::Layout::TRIALS.sum do |trial|
    path = Poetry::Ui.root.join("eval/results", run, trial, "generation-manifest.json")
    path.file? ? JSON.parse(path.read).dig("usage", "receipted_cost_usd").to_f : 0.0
  end
end

# The layout run without an agent: each layout's host built as a trial
# builds it, and what a real run would do next. Nothing is spent.
def poetry_layout_dry(run, hosts, trials)
  trials.map { |trial| trial.split("-").first }.uniq.each do |layout|
    poetry_layout_with(poetry_layout_knobs(run, hosts.join("dry"), "#{layout}-0")) do
      host, = Poetry::Eval::Benchmark.new(results_root: poetry_bench_results_root).build_hosts!
      skill = host.join(".claude/skills/poetry")
      files = Dir.glob("**/*.md", base: skill.to_s)
      puts format("%<layout>-8s host %<host>s: the usage skill is %<files>d files, %<size>d characters, " \
                  "the largest %<largest>d",
                  layout: layout, host: host, files: files.size, size: files.sum { |file| skill.join(file).read.size },
                  largest: files.map { |file| skill.join(file).read.size }.max)
    end
  end
  briefs = poetry_layout_briefs
  puts "a run would generate #{trials.size * briefs.size} units: #{trials.join(", ")}, #{briefs.size} briefs each " \
       "(#{briefs.join(", ")})"
  puts format("results: %<results>s; hosts and transcripts: %<hosts>s; spent so far: $%<spent>.2f",
              results: Poetry::Ui.root.join("eval/results", run), hosts: hosts, spent: poetry_layout_spent(run))
end

# Shared roots/filters for the eval:benchmark:* stages.
def poetry_bench_results_root
  require "date"
  Poetry::Ui.root.join("eval/results", ENV.fetch("POETRY_BENCH_DATE", Date.today.iso8601))
end

# The benchmark's task-spec source: the standing 31-brief set by
# default; POETRY_BENCH_SPEC=pagescale runs the page-scale companion gate
# through the identical machinery. The companion gate NEVER replaces the
# standing headline (pre-registered, permanent).
def poetry_bench_spec_tasks
  case (spec = ENV.fetch("POETRY_BENCH_SPEC", "standing"))
  when "standing" then Poetry::Eval::Runner::TASKS
  when "pagescale", "guided"
    # pagescale = the page-scale briefs. "guided" reuses the
    # SAME briefs - composition is the page-scale axis - and puts the
    # treatment in the toolbelt instead: POETRY_BENCH_GUIDED=1 adds build_page
    # to the poetry belt (control vs treatment). Protocol + pre-registered
    # predictions: eval/guided.md.
    require_relative "../eval/pagescale"
    Poetry::Eval::Pagescale::TASKS
  when "holdout"
    # The holdout stratum: run ONLY to validate an agent-surface
    # change, never to tune one (doctrine in eval/holdout.rb).
    require_relative "../eval/holdout"
    Poetry::Eval::Holdout::TASKS
  else
    abort "unknown POETRY_BENCH_SPEC #{spec.inspect} (standing | pagescale | holdout | guided)"
  end
end

def poetry_bench_task_names
  tasks = poetry_bench_spec_tasks
  names = tasks.keys.sort
  if (filter = ENV.fetch("POETRY_BENCH_TASKS", nil))
    names = filter.split(",").map(&:strip)
    unknown = names - tasks.keys
    abort "unknown POETRY_BENCH_TASKS: #{unknown.join(", ")}" unless unknown.empty?
  end
  names
end

# Manifest usage totals: the comparable per-unit sum plus the receipted
# total (which includes retried attempts' spend, accumulated across
# resumed runs).
def poetry_bench_manifest_usage(manifest, bench, prior_receipted)
  entries = manifest.entries
  {
    "units_recorded" => entries.size,
    "unit_cost_sum_usd" => entries.sum { |entry| entry["cost_usd"].to_f }.round(4),
    "receipted_cost_usd" => (prior_receipted + bench.receipted_cost_usd).round(4)
  }
end

# The degradation run's own root: eval/results/<date>-degradation, with the
# p0/p1/p2 probe runs nested inside. POETRY_DEG_DATE (not POETRY_BENCH_DATE:
# the probe stages rewrite that per probe) pins a specific run.
def poetry_degradation_root
  require "date"
  Poetry::Ui.root.join("eval/results", "#{ENV.fetch("POETRY_DEG_DATE", Date.today.iso8601)}-degradation")
end

def poetry_degradation_usage(manifest, deg, prior_receipted)
  entries = manifest.entries
  {
    "units_recorded" => entries.size,
    "unit_cost_sum_usd" => entries.sum do |entry|
      (entry["messages"] || []).sum { |message| message["cost_usd"].to_f }
    end.round(4),
    "receipted_cost_usd" => (prior_receipted + deg.receipted_cost_usd).round(4)
  }
end

# Run one UNCHANGED eval:benchmark stage once per probe dir: the probe
# dirs are benchmark-run shaped exactly so these stages need no variants.
def poetry_degradation_stage(stage, probes)
  poetry_ui_boot!
  require_relative "../eval/degradation"
  prefix = poetry_degradation_root.basename.to_s
  probes.each do |probe|
    ENV["POETRY_BENCH_DATE"] = "#{prefix}/#{probe}"
    ENV["POETRY_BENCH_TASKS"] = Poetry::Eval::Degradation::SAMPLE.join(",")
    puts "== degradation #{stage} @ #{probe} =="
    stage_task = Rake::Task["eval:benchmark:#{stage}"]
    stage_task.reenable
    stage_task.invoke
  ensure
    ENV.delete("POETRY_BENCH_DATE")
    ENV.delete("POETRY_BENCH_TASKS")
  end
end
