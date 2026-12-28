# frozen_string_literal: true

require "strscan"

module PoetryMotion
  # The utilities whose animation stays under reduced motion: what says
  # work is going on, and what follows the scroll. An element that wears
  # one is spared by the rule in poetry-core's tokens/aliases.css, and the
  # motion gate does not count what it runs.
  KEPT = %w[animate-spin animate-pulse animate-caret-blink scroll-fade].freeze

  # The rule in poetry-core's tokens/aliases.css that stills every named
  # part for a person who asked for reduced motion, as a stylesheet has to
  # hold it: css:verify_reduced_motion asks this of a compiled build, plain
  # and minified, and test/poetry/ui/motion_rule_test.rb of the source.
  #
  # Whole is both forms (the system's preference unless <html> says
  # data-motion="full", and data-motion="reduce" whatever the system
  # says), each stilling a part and its three pseudo-elements, each
  # sparing the kinds the motion gate spares ({PoetryMotion::KEPT}),
  # outside every layer and with nothing marked important. Outside every
  # layer is how it beats the theme and the utilities; nothing important
  # is how an app's own rule beats it.
  module Rule
    # A quoted string of a stylesheet, from just past its opening quote.
    STRINGS = { '"' => /(?:[^"\\]|\\.)*"/m, "'" => /(?:[^'\\]|\\.)*'/m }.freeze
    # A part, and the three pseudo-elements stilled with it.
    PSEUDOS = ["", ":before", ":after", ":backdrop"].freeze
    # Each form: the selector that says when it holds, and the at-rules
    # that have to be around it, these and no other.
    FORMS = {
      "under the system's preference" => [":where(:root:not([data-motion=full]))",
                                          ["@media(prefers-reduced-motion:reduce)"]],
      'under data-motion="reduce"' => [":where(:root[data-motion=reduce])", []]
    }.freeze

    # Poetry's own variants for motion: the preference each is for, the
    # page's word that switches the system's form off, and the word that
    # switches the variant on by itself.
    VARIANTS = { "motion-off" => %w[reduce full reduce], "motion-on" => %w[no-preference reduce full] }.freeze

    # What has to be said of the shimmer beside the vendored utility, which
    # stops itself under the system's preference alone: the at-rules around
    # each rule, its selector, and what it says of the animation.
    SHIMMER = {
      "running under data-motion=\"full\"" => [["@media(prefers-reduced-motion:reduce)"],
                                               ":where(:root[data-motion=full],:root[data-motion=full]*).shimmer",
                                               "animation:tw-shimmer"],
      "stopped under data-motion=\"reduce\"" => [[],
                                                 ":where(:root[data-motion=reduce],:root[data-motion=reduce]*).shimmer",
                                                 "animation:none"],
      "running under data-motion=\"full\" past the vendored stop outside every layer" => [
        ["@media(prefers-reduced-motion:reduce)"], ":where(:root[data-motion=full]).shimmer", "animation:revert-layer"
      ]
    }.freeze

    module_function

    # What is missing of the rule in a stylesheet: empty when it is whole,
    # else "transitions" or "animations" with the form that lacks them. The
    # stylesheet is read with its whitespace and quotes dropped and one
    # colon before a pseudo-element, so a minified build reads the same.
    def missing(css)
      found = rules(css).map do |around, selector, body|
        [around.map { |rule| squeeze(rule) }, selectors(squeeze(selector)), squeeze(body).split(";").sort]
      end
      kept = KEPT.map { |kind| "[class*=#{kind}]" }.join(",")
      parts = { "transitions" => [":where([data-slot])", %w[scroll-behavior:auto transition:none]],
                "animations" => [":where([data-slot]:not(#{kept}))", ["animation:none"]] }

      FORMS.flat_map do |form, (scope, around)|
        parts.filter_map do |what, (part, declarations)|
          wanted = PSEUDOS.map { |pseudo| "#{scope}#{part}#{pseudo}" }
          whole = found.any? { |at, list, said| at == around && said == declarations && (wanted - list).empty? }
          "#{what} #{form}" unless whole
        end
      end
    end

    # What is missing of the motion variants tokens/aliases.css defines: empty
    # when a compiled build of {VARIANTS} holds each in both its forms, the
    # system's under a page that does not say otherwise and the page's own,
    # whatever the system says.
    def variants_missing(css)
      found = rules(css).flat_map do |around, selector, _|
        media = around.map { |rule| squeeze(rule) }.grep(/\A@media/)
        selectors(squeeze(selector)).map { |one| [media, one] }
      end
      VARIANTS.flat_map do |name, (preference, unless_page, page)|
        { "the system's" => [["@media(prefers-reduced-motion:#{preference})"],
                             ":root:not([data-motion=#{unless_page}])"],
          "the page's" => [[], ":root[data-motion=#{page}]"] }.filter_map do |form, (media, scope)|
          "#{name}: in #{form} form" unless found.include?([media, ":where(#{scope},#{scope}*).#{name}\\:hidden"])
        end
      end
    end

    # What is missing of the shimmer's own two answers to data-motion, in a
    # compiled build that holds the plain class: empty when all are there.
    def shimmer_missing(css)
      found = rules(css).map do |around, selector, body|
        [around.map { |rule| squeeze(rule) }.grep(/\A@media/), selectors(squeeze(selector)), squeeze(body)]
      end
      SHIMMER.filter_map do |what, (media, selector, said)|
        what unless found.any? { |at, list, body| at == media && list.include?(selector) && body.include?(said) }
      end
    end

    # Every style rule of a stylesheet as [the at-rules around it, its
    # selector, its declarations], comments dropped. The rules inside
    # @media, @layer, @supports and @container are read with that at-rule
    # around them; what any other at-rule holds (keyframes, a property) is
    # no style rule, and a rule nested in another stays in its parent's text.
    def rules(css, around = [])
      scanner = StringScanner.new(around.empty? ? css.gsub(%r{/\*.*?\*/}m, "") : css)
      found = []
      while (prelude = prelude(scanner))
        body = body(scanner)
        if !prelude.start_with?("@") then found << [around, prelude, body]
        elsif prelude.match?(/\A@(media|layer|supports|container)\b/)
          found.concat(rules(body, around + [prelude]))
        end
      end
      found
    end

    # A selector list split at the commas that part its selectors, not at
    # the ones inside :not(a, b).
    def selectors(list)
      depth = 0
      list.each_char.with_object([+""]) do |char, found|
        depth += 1 if char == "("
        depth -= 1 if char == ")"
        char == "," && depth.zero? ? found << +"" : found.last << char
      end
    end

    # Text with what a minifier is free to change taken out.
    def squeeze(text) = text.gsub(/\s+/, "").delete(%("')).gsub("::", ":")

    # The selector, or the at-rule, of the next block: what stands before
    # its opening brace. A statement that ends in a semicolon holds no
    # block and is passed over. nil when no block is left.
    def prelude(scanner)
      read(scanner) do |char, text|
        next text.strip if char == "{"

        text.clear
        nil
      end
    end

    # The text of the block the scanner has just entered, to the brace
    # that closes it, the blocks inside it included.
    def body(scanner)
      depth = 1
      inside = read(scanner) do |char, text|
        depth += 1 if char == "{"
        depth -= 1 if char == "}"
        next text if depth.zero?

        text << char
        nil
      end
      inside or raise ArgumentError, "a block of the stylesheet never closes"
    end

    # Reads on from where the scanner is, a run of plain text at a time,
    # and hands the block each character that means something: a brace, a
    # semicolon. A string and an escaped character (a class name escapes
    # its brackets and its quotes) are text, whatever they hold.
    def read(scanner)
      text = +""
      until scanner.eos?
        text << scanner.scan(/[^{};"'\\]*/)
        char = scanner.getch or break
        case char
        when "\\" then text << char << scanner.getch.to_s
        when '"', "'" then text << char << scanner.scan(STRINGS.fetch(char)).to_s
        else
          done = yield(char, text)
          return done unless done.nil?
        end
      end
      nil
    end
  end
end
