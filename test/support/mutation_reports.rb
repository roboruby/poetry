# frozen_string_literal: true

# A held run's report, as mutineer writes it, and a second run's, for the
# tests of a second judgement (mutation_alone_test.rb, mutation_merge_test.rb).
module MutationReports
  MENUS = "app/components/poetry/ui/menus.rb"
  FILES = [MENUS, "lib/a.rb", "lib/b.rb"].freeze

  private

  # Under load: three survivors, two of them in one file, and a timeout.
  def first
    { "summary" => { "total" => 28, "killed" => 22, "survived" => 3, "no_coverage" => 1, "errored" => 1,
                     "timeout" => 1, "no_verdict" => 2, "attempted" => 27, "score" => 88.0 },
      "survivors" => [mutant("s1", MENUS, 10), mutant("s2", MENUS, 20), mutant("s3", "lib/a.rb", 5, ["s3copy"])],
      "no_verdict" => [mutant("e1", MENUS, 30).merge("status" => "error"),
                       mutant("t1", "lib/b.rb", 7).merge("status" => "timeout")],
      "killed" => killed, "no_coverage" => [mutant("n1", MENUS, 40)], "ignored" => [mutant("i1", "lib/a.rb", 8)],
      "per_source" => [source(MENUS, 1, 2), source("lib/a.rb", 1, 1), source("lib/b.rb", 0, 0),
                       source("lib/c.rb", 20, 0)] }
  end

  def killed
    [mutant("k1", MENUS, 11, ["k1copy"]), *(1..20).map { |n| mutant("c#{n}", "lib/c.rb", n) },
     mutant("k6", "lib/a.rb", 6)]
  end

  def mutant(id, file, line, copies = nil)
    { "id" => id, "file" => file, "line" => line, "operator" => "statement_removal", "copies" => copies }.compact
  end

  def source(file, killed, survived)
    reached = killed + survived
    { "file" => file, "killed" => killed, "survived" => survived,
      "score" => reached.positive? ? (killed * 100.0 / reached).round(1) : nil }
  end

  # The second run's report: the mutants it killed and the ones that survived it.
  def second(killed:, survived: [])
    { "killed" => killed.map { |id| { "id" => id, "file" => "x", "diff" => "alone" } },
      "survivors" => survived.map { |id| { "id" => id } }, "no_verdict" => [] }
  end

  def ids(rows)
    rows.map { |row| row["id"] }
  end
end
