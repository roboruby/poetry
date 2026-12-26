# frozen_string_literal: true

require_relative "motion_rule"

# The motion gate's table and its judgement, in plain Ruby that needs no
# browser: test/poetry/ui/motion_rows_test.rb holds both. The gate's driver
# is rakelib/support/motion_gate.rb, and the rows are the files under
# rakelib/support/motion, one for each family of components, so two
# changes that add rows never meet in one file.
#
# A row names one thing a component does that could move, and the gate
# holds it in each state a person can be in:
#
#   preference  the system asks for reduced motion
#   motion      it does not
#   forced      it does not, and the app says data-motion="reduce" on <html>
#   kept        it does, and the app says data-motion="full" on <html>
#
# Under the preference and when forced, nothing a row names moves. With
# motion and when kept, it moves as designed: a row that could not move
# at all would hold under the preference whatever the styles said, so
# every row is seen to move where motion is allowed.
#
# There are three kinds of row.
#
#   opens     a part that comes and goes: a dialog, a popup, a panel. The
#             gate opens it and closes it again, and reads the page's own
#             frames and events, never a clock.
#   declares  a part whose movement is one declaration that is always
#             there: a thumb, a chevron, a fill. The gate reads what the
#             browser computed for it.
#   keeps     a part that says work is going on, or follows the scroll,
#             and goes on doing so under the preference: one that wears
#             a kept kind (PoetryMotion::KEPT, beside the rule's check
#             in motion_rule.rb), which the gate does not count either.
module PoetryMotion
  # Each state: the preference the browser is told, what <html> says in
  # data-motion, whether the page has to be still, and how a failure in it
  # is introduced.
  STATES = {
    preference: { media: "reduce", form: nil, still: true, label: "under the preference" },
    motion: { media: "no-preference", form: nil, still: false, label: "with motion" },
    forced: { media: "no-preference", form: "reduce", still: true,
              label: 'with motion and data-motion="reduce"' },
    kept: { media: "reduce", form: "full", still: false,
            label: 'under the preference and data-motion="full"' }
  }.freeze

  # One row of the table. What each field means is said where the family
  # block's methods take it.
  Row = Struct.new(:family, :kind, :name, :page, :part, :states, :open, :close, :before, :viewport,
                   :entry, :exit, :moves, :pseudo, :runs, keyword_init: true) do
    # The row as the gate prints it.
    def title = "#{family}: #{name}"

    # The page's address: a preview example unless the row gives a path.
    def url = page.start_with?("/") ? page : "/previews/poetry/ui/#{page}"
  end

  # What a family's file says its rows with.
  class Family
    # A family that adds its rows to the list given.
    def initialize(name, rows)
      @name = name
      @rows = rows
    end

    # A part that comes and goes. page: a preview example ("dialog/default")
    # or a path. part: the selector of the element that is shown and taken
    # away again. open: and close: are steps, each [kind, what]:
    # [:press, selector], [:hover, selector], [:context, selector] (the
    # secondary button), [:key, :escape], [:away] (the pointer leaves) and,
    # for open: alone, [:arrival], a part the page shows as it arrives.
    # before: steps taken first, a menu that has to be open for its
    # submenu. viewport: [width, height] when the default window will not do.
    #
    # entry: and exit: say what the part runs with motion on: the name of a
    # keyframe animation ("enter"), { transition: "height" } for a
    # transition of that property, or nil where none is designed, which is
    # held too. motion: false leaves the states with motion to a later row.
    # forms: names the data-motion states the row is held in as well.
    def opens(name, page:, part:, open:, close:, before: [], viewport: nil, entry: nil, exit: nil,
              motion: true, forms: [])
      moving = STATES.keys.reject { |state| STATES[state][:still] }
      states = [:preference, (:motion if motion), *forms].compact
      states -= moving unless motion
      add(kind: :opens, name: name, page: page, part: part, states: states, open: open, close: close,
          before: before, viewport: viewport, entry: entry, exit: exit)
    end

    # A part whose movement is a declaration that is always there. moves: a
    # property its transition names with motion on ("transform", "all"), or
    # the name of its animation. pseudo: "::after" reads that pseudo-element.
    # states: where a part's own classes decide one of the states for it.
    def declares(name, page:, part:, moves:, pseudo: nil, viewport: nil, states: STATES.keys)
      add(kind: :declares, name: name, page: page, part: part, states: states, moves: moves,
          pseudo: pseudo, viewport: viewport)
    end

    # A part that goes on running an animation in every state. runs: the
    # animation's name, on the part or on anything inside it. before: steps
    # taken first, where it only runs once something has focus
    # ([:focus, selector] gives it). states: where a part runs it in some
    # states and something else in the others.
    def keeps(name, page:, part:, runs:, before: [], states: STATES.keys)
      add(kind: :keeps, name: name, page: page, part: part, states: states, runs: runs, before: before)
    end

    private

    def add(**fields)
      row = Row.new(family: @name, **fields)
      raise ArgumentError, "two rows are named #{row.title}" if @rows.any? { |other| other.title == row.title }

      @rows << row
    end
  end

  # Every row said so far, in the order the families said them.
  def self.rows = @rows ||= []

  # Says a family's rows: the block runs with the methods of {Family}.
  def self.family(name, &) = Family.new(name, rows).instance_eval(&)

  # Loads every family under rakelib/support/motion, once, in name order.
  def self.load_families!
    Dir[File.join(__dir__, "motion", "*.rb")].each { |file| require file }
    rows
  end

  # The rows a filter keeps: each word of a comma-separated list is looked
  # for in a row's "family: name". No filter keeps them all.
  def self.only(filter, from: rows)
    words = filter.to_s.split(",").map(&:strip).reject(&:empty?)
    return from if words.empty?

    from.select { |row| words.any? { |word| row.title.include?(word) } }
  end

  # The judgement. Each method answers the list of what was wrong with
  # what the gate read, empty when the row held; nothing here reads a clock.
  module Verdict
    # The events that say an animation or a transition began.
    STARTS = %w[animationstart transitionrun].freeze

    module_function

    # A watched visit that had to be still. No named part ran a transition
    # or an animation, bar the kept kinds; every frame that drew the part
    # open, once its starting style was off, drew it where it rests; and
    # no frame drew it after it was told to close.
    def still(watch)
      frames = watch.fetch("frames")
      complaints = []
      ran = watch.fetch("events").select { |event| event["slot"] && !event["kept"] }
      unless ran.empty?
        seen = ran.map { |event| "#{event["type"]} of #{event["what"]} on #{event["slot"]}#{event["pseudo"]}" }
        complaints << "#{ran.size} transition or animation events on named parts (#{sample(seen)})"
      end
      complaints.concat(at_rest(frames))
      held = frames.count { |frame| frame["closed"] }
      complaints << "it was drawn on #{held} frames after it was told to close" if held.positive?
      complaints
    end

    # A watched visit with motion allowed: the part ran the entry and the
    # exit its row names, each once, whole and for the length its style
    # declares, and none where the row names none. What its pseudo-elements
    # ran is the part's own too, and is not read here.
    def moved(watch, entry:, exit:)
      own = watch.fetch("events").select { |event| event["own"] && event["pseudo"].empty? }
      ran(own.select { |event| event["phase"] == "open" }, entry, "entry") +
        ran(own.select { |event| event["phase"] == "close" }, exit, "exit")
    end

    # What a browser computed for a part that has to be still: no
    # transition that lasts, and no animation.
    def declares_none(reading)
      return ["the part is not in the page"] unless reading["found"]

      complaints = []
      if reading["seconds"].positive? && reading["property"] != "none"
        complaints << "it declares a transition of #{reading["property"]} over #{reading["seconds"]}s"
      end
      complaints << "it declares the animation #{reading["animation"]}" unless reading["animation"] == "none"
      complaints
    end

    # What a browser computed for a part where motion is allowed: the
    # transition or the animation its row names.
    def declares_motion(reading, moves)
      return ["the part is not in the page"] unless reading["found"]

      properties = reading["property"].split(/,\s*/)
      transition = reading["seconds"].positive? && (properties.include?(moves) || properties.include?("all"))
      return [] if transition || reading["animation"].split(/,\s*/).include?(moves)

      ["it declares no #{moves} (transition of #{reading["property"]} over #{reading["seconds"]}s, " \
       "animation #{reading["animation"]}): the row would hold whatever the styles said"]
    end

    # The animations a part has: the one its row names is among them and
    # running. One that follows a scroll is finished at the scroll's end
    # and idle where nothing scrolls, and is kept in any state.
    def keeps(animations, runs)
      running = animations.select { |animation| animation["state"] == "running" || animation["scroll"] }
      return [] if running.any? { |animation| animation["name"] == runs }

      now = animations.map { |animation| "#{animation["name"]} #{animation["state"]}" }
      ["its #{runs} animation is not running (#{now.empty? ? "nothing is" : sample(now)})"]
    end

    # Every frame that drew the part open, once its starting style was off,
    # against the last of them, where it rests.
    def at_rest(frames)
      drawn = frames.select { |frame| frame["open"] && !frame["starting"] }
      return ["no frame drew it open without its starting style"] if drawn.empty?

      rest = drawn.last
      far = drawn.max_by { |frame| distance(frame, rest) }
      faint = drawn.max_by { |frame| (frame["opacity"] - rest["opacity"]).abs }
      complaints = []
      if distance(far, rest) > 0.5
        complaints << "it was drawn #{distance(far, rest).round(1)}px from rest after its starting frames"
      end
      fade = (faint["opacity"] - rest["opacity"]).abs
      complaints << "it was drawn at #{faint["opacity"].round(2)} of its opacity at rest" if fade > 0.01
      complaints
    end

    # One phase of a part's own events against what its row names.
    def ran(events, designed, phase)
      started = events.select { |event| STARTS.include?(event["type"]) }
      if designed.nil?
        return [] if started.empty?

        return ["an #{phase} ran where none is designed (#{sample(started.map { |event| event["what"] })})"]
      end

      kind, what = designed.is_a?(Hash) ? ["transition", designed.fetch(:transition)] : ["animation", designed]
      whole(events.select { |event| event["type"].start_with?(kind) && event["what"] == what },
            "its #{phase}, the #{kind} #{kind == "transition" ? "of #{what}" : what},")
    end

    # One animation or one transition, from the event that starts it to
    # the event that ends it.
    def whole(events, what)
      start = events.find { |event| STARTS.include?(event["type"]) }
      finish = events.find { |event| event["type"].end_with?("end") }
      return ["#{what} never started"] unless start
      return ["#{what} was cut short"] if events.any? { |event| event["type"].end_with?("cancel") }
      return ["#{what} never ended"] unless finish
      return [] if (finish["elapsed"] - start["declared"]).abs < 0.002

      ["#{what} ran #{finish["elapsed"].round(3)}s of the #{start["declared"]}s it declares"]
    end

    # How far one frame's box is from another's, in px: the largest of the
    # four differences, so a part that grows counts as one that travels.
    def distance(frame, other)
      %w[top left width height].map { |side| (frame[side] - other[side]).abs }.max
    end

    # The first few of a list, each once, for a message.
    def sample(list)
      kinds = list.uniq
      kinds.first(4).join(", ") + (kinds.size > 4 ? ", and #{kinds.size - 4} more kinds" : "")
    end
  end
end
