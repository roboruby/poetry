# frozen_string_literal: true

module Visual
  # What moved on a page that a browser walk is about to read, under the
  # reduced-motion preference every walk emulates.
  #
  # For five months the preview layouts switched every animation and
  # transition off under that preference, with a rule of their own. The
  # pictures needed it, and it hid a defect: a component that ignored the
  # preference looked the same as one that honoured it, and most ignored
  # it unseen. Poetry's own rule now stills its parts (poetry-core's
  # tokens/aliases.css), the layouts' rule is gone, and the walks look for
  # what still moves:
  #
  # - WATCH_JS runs before a page's first script and keeps every animation
  #   and transition the page starts, so an entry that has ended by the
  #   time of a picture is still known.
  # - STILL_JS is run before a picture or an audit. It answers what the
  #   page started since it was last asked and what runs now, and cancels
  #   the animations and transitions a stylesheet started: a spinner is
  #   drawn at rest and a fade at its end, which is the pose the old rule
  #   gave every picture. An animation a script started is left as it is,
  #   as that rule left it.
  # - unexpected says which of those a walk fails on: all but the kinds
  #   that say work is going on or follow the scroll.
  module Running
    # The utilities whose animation stays under reduced motion: what says
    # work is going on (a spinner, a pulse, the caret's blink) and what
    # follows the scroll under the person's own hand. The same list as the
    # rule's own in poetry-ui (PoetryMotion::KEPT), held to it by a test.
    KEPT = %w[animate-spin animate-pulse animate-caret-blink scroll-fade].freeze

    # What a page runs before any script of its own: it keeps what the
    # page starts. Each entry says what it is, on which element, and how
    # long it lasts, since an animation of no length moves nothing. One
    # that starts paused moves nothing either and is not kept: if it is
    # set running later, the read finds it running.
    WATCH_JS = <<~JS
      (() => {
        const ran = [];
        const seconds = (list) => Math.max(0, ...String(list).split(",").map((time) => {
          const value = parseFloat(time);
          return Number.isNaN(value) ? 0 : (time.trim().endsWith("ms") ? value / 1000 : value);
        }));
        const facts = (element, pseudo) => ({
          tag: element.tagName.toLowerCase(), slot: element.getAttribute("data-slot"),
          classes: element.getAttribute("class") || "", pseudo: pseudo || ""
        });
        const hear = (event) => {
          const target = event.target;
          if (!(target instanceof Element) || ran.length >= 200) return;
          const style = getComputedStyle(target, event.pseudoElement || null);
          const animation = event.type === "animationstart";
          const paused = String(style.animationPlayState).split(",").every((state) => state.trim() === "paused");
          if (animation && paused) return;
          ran.push({
            ...facts(target, event.pseudoElement), kind: animation ? "animation" : "transition",
            what: animation ? event.animationName : event.propertyName, state: "started",
            lasts: seconds(animation ? style.animationDuration : style.transitionDuration)
          });
        };
        document.addEventListener("animationstart", hear, true);
        document.addEventListener("transitionrun", hear, true);
        window.__poetryRan = ran;
        window.__poetryFacts = facts;
      })()
    JS

    # Answers what the page started since it was last asked and what runs
    # now, then stills the page: every animation and transition a
    # stylesheet started is cancelled. A length of -1 is one that never ends.
    STILL_JS = <<~JS
      (() => {
        const facts = window.__poetryFacts || ((element, pseudo) => ({
          tag: element.tagName.toLowerCase(), slot: element.getAttribute("data-slot"),
          classes: element.getAttribute("class") || "", pseudo: pseudo || ""
        }));
        const found = (window.__poetryRan || []).splice(0);
        for (const animation of document.getAnimations()) {
          const effect = animation.effect;
          const target = effect && effect.target;
          const styled = animation instanceof CSSAnimation || animation instanceof CSSTransition;
          if (target && animation.playState === "running") {
            const length = Number(effect.getComputedTiming().activeDuration);
            found.push({
              ...facts(target, effect.pseudoElement),
              kind: animation instanceof CSSAnimation ? "animation" : (styled ? "transition" : "script"),
              what: animation.animationName || animation.transitionProperty || animation.id || "",
              state: "running", lasts: Number.isFinite(length) ? length / 1000 : -1
            });
          }
          if (styled) animation.cancel();
        }
        return found;
      })()
    JS

    # How many animations that end are still running: what a walk waits
    # for after it has opened something. One that never ends (a spinner, a
    # pulse) and one that follows a scroll are not waited for.
    FINITE_JS = <<~JS
      document.getAnimations().filter((animation) => {
        if (animation.playState !== "running" || !animation.effect) return false;
        return Number.isFinite(Number(animation.effect.getComputedTiming().endTime));
      }).length
    JS

    module_function

    # Whether an element with these classes wears a kept kind.
    def kept?(classes)
      KEPT.any? { |kind| classes.to_s.include?(kind) }
    end

    # What a walk fails on, from what STILL_JS answered: one line for each
    # thing that moved and is not of a kept kind, said once however often
    # it was seen. An animation of no length moves nothing and is passed.
    def unexpected(found)
      moved = Array(found).reject { |entry| kept?(entry["classes"]) || entry["lasts"].to_f.zero? }
      moved.map { |entry| line(entry) }.uniq
    end

    # One thing that moved, in words: what, on which element.
    def line(entry)
      "#{entry["kind"]} #{entry["what"]} on #{element(entry)}".squeeze(" ")
    end

    # The element something moved on: its part, or that it has none, then
    # its tag with the first of its classes.
    def element(entry)
      part = entry["slot"] ? %([data-slot="#{entry["slot"]}"]) : "an element with no part name"
      classes = entry["classes"].to_s.split.first(4).join(" ")
      worn = classes.empty? ? "" : %( class="#{classes}")
      "#{part}#{entry["pseudo"]} <#{entry["tag"]}#{worn}>"
    end
  end
end
