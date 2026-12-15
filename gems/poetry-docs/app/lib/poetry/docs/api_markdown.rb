# frozen_string_literal: true

# Renders YARD docstrings (markdown-flavored prose) as HTML for the /api
# pages. Deliberately tiny: the docstrings use a narrow subset - paragraphs,
# `code` spans, **bold**, "- " lists, fenced code blocks, and YARD's
# indented code (lines indented two spaces or more after an empty line) -
# and everything is escaped first, so no markdown gem and no raw HTML
# pass-through.
module Poetry
  module Docs
    module ApiMarkdown
      PRE = "<pre class=\"rounded-md border bg-muted/50 p-3 font-mono text-xs overflow-x-auto\"><code>"

      module_function

      def render(text)
        return "".html_safe if text.blank?

        blocks = []
        fence = nil
        code = nil
        list = nil
        para = nil
        after_empty = true # the text's start reads as after an empty line

        flush = lambda do
          blocks << "<ul class=\"list-disc pl-5 flex flex-col gap-1\">#{list.join}</ul>" if list
          blocks << "<p>#{inline(para.join(' '))}</p>" if para
          list = nil
          para = nil
        end

        text.each_line do |raw|
          line = raw.rstrip
          # An indented block runs on through empty lines while the lines
          # after them stay indented.
          if code && (line.empty? || indented?(line))
            code << line
            next
          end
          if code
            blocks << pre(dedent(code))
            code = nil
          end

          if fence
            if line.strip.start_with?("```")
              blocks << pre(fence.join("\n"))
              fence = nil
            else
              fence << line
            end
          elsif line.strip.start_with?("```")
            flush.call
            fence = []
          elsif after_empty && indented?(line) && !line.strip.start_with?("- ")
            # Nothing to flush: the empty line before it ended any
            # paragraph or list, and the text has none at its start.
            code = [ line ]
          elsif line.strip.start_with?("- ")
            blocks << "<p>#{inline(para.join(' '))}</p>" if para
            para = nil
            (list ||= []) << "<li>#{inline(line.strip.delete_prefix('- '))}</li>"
          elsif line.strip.empty?
            flush.call
          else
            blocks << "<ul class=\"list-disc pl-5 flex flex-col gap-1\">#{list.join}</ul>" if list
            list = nil
            (para ||= []) << line.strip
          end
          after_empty = line.strip.empty?
        end
        blocks << pre(fence.join("\n")) if fence
        blocks << pre(dedent(code)) if code
        flush.call

        blocks.join("\n").html_safe
      end

      # Escaped text -> code spans + bold. Order matters: escape first, then
      # substitute on the escaped string.
      def inline(text)
        out = ERB::Util.html_escape(text).to_s
        out = out.gsub(/`([^`]+)`/) { "<code class=\"font-mono text-[0.8em] text-foreground\">#{Regexp.last_match(1)}</code>" }
        out.gsub(/\*\*([^*]+)\*\*/) { "<strong>#{Regexp.last_match(1)}</strong>" }
      end

      def indented?(line) = line.match?(/\A {2,}\S/)

      # An indented block's lines without the indent they share, and
      # without the empty lines it ends on (taken off the lines it is
      # given: render drops the block once it is written).
      def dedent(lines)
        lines.pop while lines.last&.empty?
        indent = lines.reject(&:empty?).map { |line| line[/\A */].size }.min
        lines.map { |line| line[indent..].to_s }.join("\n")
      end

      def pre(source) = "#{PRE}#{ERB::Util.html_escape(source)}</code></pre>"
    end
  end
end
