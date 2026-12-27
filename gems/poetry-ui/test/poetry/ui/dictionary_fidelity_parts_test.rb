# frozen_string_literal: true

require "test_helper"
require "json"
require "timeout"
require "tmpdir"
require "poetry/ui/dictionary_fidelity"

module Poetry
  module Ui
    # The dictionary ledger's own parts, on sources and records written for
    # the test: what is read from a source file, the diff of one component,
    # the reconciliation against a record, and the snapshot written from a
    # checkout. DictionaryFidelityTest is the gate over the gem's previews.
    class DictionaryFidelityPartsTest < ActiveSupport::TestCase
      SOURCE = <<~'TSX'
        import { cva } from "class-variance-authority"

        const buttonVariants = cva(
          "cn-button inline-flex shrink-0",
          {
            variants: {
              variant: {
                default: "bg-primary text-primary-foreground",
                outline:
                  "border bg-background",
              },
              size: {
                default: "h-9 px-4",
                "icon-sm": "size-8",
              },
            },
          }
        )

        const badgeVariants = cva(
          "cn-badge inline-flex",
          {
            variants: {
              tone: {
                quiet: "text-muted-foreground",
              },
            },
          }
        )

        function Button({ className, variant, size, ...props }) {
          return (
            <ButtonPrimitive
              data-slot="button"
              className={cn(buttonVariants({ variant, size, className }))}
              {...props}
            />
          )
        }

        function Card({ className, ...props }) {
          return (
            <div
              data-slot="card"
              className={cn("cn-card flex flex-col gap-6", className)}
              {...props}
            >
              <h3 data-slot="card-title" className="font-semibold leading-none">A > B</h3>
              <Primitive.Close data-slot="card-close" render={<Button className="absolute top-2" />} />
              <IconPlaceholder data-slot="card-icon" className="size-4" title="a > b" />
              <span className="not-a-slot">no slot</span>
              <p data-slot="card-title" className="text-sm font-semibold" />
              <span data-slot="pill" className={cn(badgeVariants({ tone }))} />
              <div data-slot="bare" />
              <p title="a > b" data-slot="note" className="text-xs">x</p>
              <p title="5\" > 4" data-slot="inches" className="text-sm">y</p>
              <div className={cn(open > 0 ? "block" : "hidden")} data-slot="cond" />
              <Trigger data-slot="both" className="own" render={<Button className="borrowed" />} />
            </div>
          )
        }

        function Badge({ className, render, ...props }) {
          return useRender({
            defaultTagName: "span",
            props: mergeProps({ className: cn("cn-badge inline-flex w-fit", className) }, props),
            render,
            state: { slot: "badge" },
          })
        }

        function Chip({ className, ...props }) {
          return useRender({
            props: { "data-slot": "chip", className: cn("rounded-full px-2", className) },
          })
        }

        // a call at the start of a statement, and one that names no slot
        export const tag = useRender({ props: { "data-slot": "tag", className: cn("px-1") } })
        export const none = useRender({ props: { className: cn("no-slot") } })
      TSX

      # -- what a source file holds ----------------------------------------------

      test "each slot of a source file has its tag and its utilities, hooks left out" do
        assert_equal({ "button" => read(nil, %w[inline-flex shrink-0 bg-primary text-primary-foreground
                                                border bg-background h-9 px-4 size-8]),
                       "card" => read("div", %w[flex flex-col gap-6]),
                       "card-title" => read("h3", %w[font-semibold leading-none text-sm]),
                       "card-close" => read(nil, %w[absolute top-2]),
                       "card-icon" => read("svg", %w[size-4]),
                       "pill" => read("span", %w[inline-flex text-muted-foreground]),
                       "bare" => read("div", []), "note" => read("p", %w[text-xs]),
                       "inches" => read("p", %w[text-sm]), "cond" => read("div", %w[block hidden]),
                       "both" => read(nil, %w[own borrowed]),
                       "badge" => read(nil, %w[inline-flex w-fit]),
                       "chip" => read(nil, %w[rounded-full px-2]), "tag" => read(nil, %w[px-1]) }, extracted(SOURCE))
      end

      # -- the diff of one component ------------------------------------------------

      test "a slot is recorded with what was dropped, what is classic, what was added and a changed tag" do
        source = { "zed" => slot("div", %w[flex gap-2], %w[flex gap-2 shadow-sm]), "gone" => slot("div", [], []),
                   "all-classic" => slot("p", %w[flex], %w[flex rounded]), "same" => slot("div", %w[flex], []),
                   "untagged" => slot("div", %w[flex], []), "shared" => slot("div", %w[flex], []),
                   "sourceless" => slot(nil, %w[flex], []) }
        rendered = { "zed" => shown("span", %w[flex shadow-sm p-2]),
                     "all-classic" => shown("p", %w[flex rounded]),
                     "same" => shown("div", %w[flex]),
                     "untagged" => shown(nil, %w[flex]), "sourceless" => shown("div", %w[flex]),
                     "shared" => DictionaryFidelity::COMPOSED, "extra" => shown("div", []) }

        assert_equal({ "missing_slots" => %w[gone], "poetry_slots" => %w[extra],
                       "slots" => { "all-classic" => { "classic" => %w[rounded] },
                                    "zed" => { "dropped" => %w[gap-2], "classic" => %w[shadow-sm], "added" => %w[p-2],
                                               "tag" => "div -> span" } } }, DictionaryFidelity.diff(source, rendered))
        assert_equal %w[all-classic zed], DictionaryFidelity.diff(source, rendered)["slots"].keys
      end

      # -- the gate over a root made for it ---------------------------------------------

      test "a root whose record is empty and whose components agree has no finding" do
        root = ledger({ "card" => { "root" => slot("div", %w[flex], []) } }, "")

        assert_empty DictionaryFidelity.verify(root, "card" => { "root" => shown("div", %w[flex]) })
      ensure
        FileUtils.remove_entry(root)
      end

      test "components and slots only one side has are findings until they are recorded with a reason" do
        components = { "card" => { "root" => slot("div", %w[flex], []), "foot" => slot("div", [], []) },
                       "gone" => { "root" => slot("div", [], []) } }
        rendered = { "card" => { "root" => shown("div", %w[flex]), "head" => shown("div", []) },
                     "extra" => {} }
        root = ledger(components, "")

        assert_equal ["missing_components gone is not recorded - add it with a reason",
                      "missing_components needs a reason",
                      "poetry_components extra is not recorded - add it with a reason",
                      "poetry_components needs a reason",
                      "card: missing slots foot is not recorded - add it with a reason",
                      "card: missing slots needs a reason",
                      "card: poetry slots head is not recorded - add it with a reason",
                      "card: poetry slots needs a reason"], DictionaryFidelity.verify(root, rendered)
        recorded = { "missing_components" => { "list" => %w[gone], "reason" => "not ported" },
                     "poetry_components" => { "list" => %w[extra old], "reason" => " " },
                     "card" => { "missing_slots" => { "list" => %w[foot], "reason" => "no footer" },
                                 "poetry_slots" => { "list" => %w[head], "reason" => "our own" } } }
        File.write(File.join(root, DictionaryFidelity::DIR, "deviations.yml"), YAML.dump(recorded))

        assert_equal ["poetry_components: recorded poetry components old no longer differs - stale entry",
                      "poetry_components needs a reason"], DictionaryFidelity.verify(root, rendered)
      ensure
        FileUtils.remove_entry(root)
      end

      test "a slot that deviates is held to its record, kind by kind, tag and reason" do
        components = { "zeta" => { "root" => slot("div", %w[flex gap-2], []), "new" => slot("div", %w[flex], []),
                                   "fine" => slot("div", %w[flex], []) },
                       "alpha" => { "root" => slot("div", %w[flex], []) } }
        rendered = { "zeta" => { "root" => shown("span", %w[flex p-2]),
                                 "new" => shown("div", %w[grid]), "fine" => shown("div", %w[grid]) },
                     "alpha" => { "root" => shown("div", %w[flex]) } }
        recorded = { "zeta" => { "slots" => { "root" => { "dropped" => %w[gap-2 shadow], "reason" => " " },
                                              "old" => { "added" => %w[x], "reason" => "stale" },
                                              "fine" => { "dropped" => %w[flex], "added" => %w[grid],
                                                          "reason" => "a grid of our own" } } } }
        root = ledger(components, YAML.dump(recorded))

        assert_equal ["zeta/new deviates but is not recorded - add it with a reason",
                      "zeta/old: recorded deviation no longer exists - stale entry",
                      "zeta/root recorded dropped now stale: shadow",
                      "zeta/root added not recorded: p-2",
                      "zeta/root tag: actual \"div -> span\", recorded nil",
                      "zeta/root needs a reason"], DictionaryFidelity.verify(root, rendered)
        assert_equal %w[alpha zeta missing_components poetry_components],
                     DictionaryFidelity.current_diffs(root, rendered).keys
      ensure
        FileUtils.remove_entry(root)
      end

      test "no snapshot or two of them stops the gate by name" do
        root = ledger({}, "")
        File.write(File.join(root, DictionaryFidelity::DIR, "upstream-other.json"), "{}")
        two = assert_raises(RuntimeError) { DictionaryFidelity.snapshot_path(root) }
        Dir.glob(File.join(root, DictionaryFidelity::DIR, "upstream-*.json")).each { |file| File.delete(file) }
        none = assert_raises(RuntimeError) { DictionaryFidelity.snapshot_path(root) }

        assert_equal ["expected exactly one config/dictionary_fidelity/upstream-<pin>.json, found 2",
                      "expected exactly one config/dictionary_fidelity/upstream-<pin>.json, found 0"],
                     [two.message, none.message]
      ensure
        FileUtils.remove_entry(root)
      end

      # -- the snapshot written from a checkout ---------------------------------------------

      test "a snapshot holds each styled component's slots, sorted, with the classic side beside them" do
        root = ledger({}, "")
        styled = DictionaryFidelity::STYLED
        checkout = checkout_of("#{styled}/card.tsx" => %(<div data-slot="card" className="gap-6 flex" />),
                               "#{styled}/alert.tsx" => %(<p data-slot="alert" className="p-2" />),
                               "#{styled}/notes.md" => "not a component",
                               "#{DictionaryFidelity::CLASSIC}/card.tsx" =>
                                 %(<div data-slot="card" className="shadow-sm flex" />))
        path = DictionaryFidelity.write_snapshot(root, checkout: checkout, pin: "HEAD")

        assert_equal File.join(root, DictionaryFidelity::DIR, "upstream-HEAD.json"), path
        assert_equal({ "pin" => "HEAD",
                       "components" => { "alert" => { "alert" => slot("p", %w[p-2], []) },
                                         "card" => { "card" => { "tag" => "div", "styled" => %w[flex gap-6],
                                                                 "classic" => %w[flex shadow-sm] } } } },
                     JSON.parse(File.read(path)))
        assert_equal %w[alert card], JSON.parse(File.read(path))["components"].keys
      ensure
        [root, checkout].each { |dir| FileUtils.remove_entry(dir) }
      end

      test "a checkout with no styled registry at the pin stops the snapshot by name" do
        root = ledger({}, "")
        checkout = checkout_of("README.md" => "nothing here")
        error = assert_raises(RuntimeError) { DictionaryFidelity.write_snapshot(root, checkout: checkout, pin: "HEAD") }

        assert_equal "no styled registry at HEAD", error.message
      ensure
        [root, checkout].each { |dir| FileUtils.remove_entry(dir) }
      end

      private

      # What a source file holds, within two seconds: a scan that stopped
      # moving forward would never end.
      def extracted(text)
        Timeout.timeout(2) { DictionaryFidelity.extract(text) }
      end

      # One slot as it is read from a source file.
      def read(tag, tokens)
        { "tag" => tag, "tokens" => tokens }
      end

      # One slot as the previews render it.
      def shown(tag, tokens)
        { "tag" => tag, "tokens" => tokens.to_set }
      end

      # One slot of a snapshot.
      def slot(tag, styled, classic)
        { "tag" => tag, "styled" => styled, "classic" => classic }
      end

      # A gem's root with one snapshot of those components and that record.
      def ledger(components, deviations)
        root = File.realpath(Dir.mktmpdir("dictionary-fidelity"))
        FileUtils.mkdir_p(File.join(root, DictionaryFidelity::DIR))
        File.write(File.join(root, DictionaryFidelity::DIR, "upstream-abc.json"),
                   JSON.generate("pin" => "abc", "components" => components))
        File.write(File.join(root, DictionaryFidelity::DIR, "deviations.yml"), deviations)
        root
      end

      # A checkout whose one commit holds those files.
      def checkout_of(files)
        checkout = File.realpath(Dir.mktmpdir("dictionary-source"))
        files.each do |path, content|
          FileUtils.mkdir_p(File.dirname(File.join(checkout, path)))
          File.write(File.join(checkout, path), content)
        end
        # Git looks after a repository in the background once it is committed to,
        # and the folder is removed when the test ends.
        git = ["git", "-C", checkout, "-c", "user.name=test", "-c", "user.email=test@example.com", "-c",
               "commit.gpgsign=false", "-c", "maintenance.auto=false"]
        system(*git.first(3), "init", "--quiet", exception: true)
        system(*git, "add", ".", exception: true)
        system(*git, "commit", "--quiet", "-m", "sources", exception: true)
        checkout
      end
    end
  end
end
