# frozen_string_literal: true

# Every result carries the command that reads it, so this file needs the
# command line's name for itself. The MCP server's own executable loads no
# command line, and it reads this file too.
require "poetry/core/cli"

module Poetry
  module Agent
    module MCP
      # One ranked list over everything the server can name: components,
      # blocks, recipes, the written guidance and icons. What
      # `bin/poetry search` answers with ({Server#search}). Each result
      # carries the line that reads it, so a search is never a dead end.
      #
      # The words are matched as written and as the names here that answer
      # to them: someone who types "modal" or "snackbar" is asking for the
      # dialog and the toast ({ALSO}). A word nothing here holds is read as
      # the name nearest it, so a slip of the hand still finds its
      # component ({#reading}). The ranking is lexical and fixed: a name
      # outranks a word in a description, and a tie is settled by kind,
      # then by name, so the same words always give the same list.
      #
      # @example
      #   server.search.find("modal confirm delete").first.run # => "bin/poetry show alert_dialog"
      #
      # @api private
      class Search
        # One thing found.
        #
        # @!attribute kind
        #   What it is: component, block, recipe, guide or icon.
        #   @return [String]
        # @!attribute name
        #   Its name, as the command that reads it takes it.
        #   @return [String]
        # @!attribute summary
        #   One line on what it is.
        #   @return [String]
        # @!attribute run
        #   The line that reads it.
        #   @return [String]
        # @!attribute score
        #   How well it answers the words; higher is better.
        #   @return [Integer]
        Result = Struct.new(:kind, :name, :summary, :run, :score, keyword_init: true) do
          # The result as the JSON answer carries it.
          #
          # @return [Hash{String => Object}]
          def to_h
            { "kind" => kind, "name" => name, "summary" => summary, "run" => run, "score" => score }
          end
        end

        # How many results an answer holds unless told otherwise.
        LIMIT = 10
        # What a result can be, in the order a tie between scores is settled.
        KINDS = %w[component block recipe guide icon].freeze
        # The most icons an answer names, on its one line for them:
        # `icons` is the command that searches them.
        ICONS = 3
        # Words too common in a request to mean anything in a search.
        NOISE = %w[the and for with that this add use show make need want how component].freeze

        # Everyday words for a thing, each with the names here that answer
        # to it. A test holds every name to a component or a block the
        # bundle's registry has.
        ALSO = {
          "modal" => %w[dialog alert_dialog sheet], "popup" => %w[dialog popover], "lightbox" => %w[dialog],
          "confirm" => %w[alert_dialog], "confirmation" => %w[alert_dialog],
          "offcanvas" => %w[sheet drawer], "slideover" => %w[sheet], "flyout" => %w[sheet popover],
          "snackbar" => %w[toast], "notification" => %w[toast alert], "flash" => %w[toast alert],
          "banner" => %w[alert], "callout" => %w[alert], "error" => %w[alert],
          "dropdown" => %w[dropdown_menu select], "menu" => %w[dropdown_menu menubar context_menu navigation_menu],
          "listbox" => %w[select], "picker" => %w[select date_picker], "typeahead" => %w[combobox autocomplete],
          "autosuggest" => %w[autocomplete combobox], "datepicker" => %w[date_picker calendar],
          "date" => %w[date_picker date_field calendar], "time" => %w[time_field date_time_field],
          "toggle" => %w[switch toggle toggle_group], "radio" => %w[radio_group],
          "chip" => %w[badge tag_group], "tag" => %w[tag_group badge], "pill" => %w[badge], "status" => %w[badge],
          "loader" => %w[spinner skeleton], "loading" => %w[spinner skeleton progress],
          "placeholder" => %w[skeleton empty], "progressbar" => %w[progress], "gauge" => %w[meter],
          "kpi" => %w[stat], "metric" => %w[stat sparkline], "number" => %w[stat number_field],
          "navbar" => %w[navigation_menu top-nav], "nav" => %w[navigation_menu sidebar breadcrumb top-nav],
          "breadcrumbs" => %w[breadcrumb], "pager" => %w[pagination], "paging" => %w[pagination],
          "collapse" => %w[collapsible accordion], "expander" => %w[collapsible accordion],
          "disclosure" => %w[collapsible], "faq" => %w[accordion], "grid" => %w[data_table table],
          "datagrid" => %w[data_table], "list" => %w[item data_table], "row" => %w[item table],
          "hint" => %w[tooltip hover_card], "wizard" => %w[stepper], "steps" => %w[stepper],
          "onboarding" => %w[stepper], "palette" => %w[command command_dialog], "spotlight" => %w[command_dialog],
          "search" => %w[search_field command combobox], "upload" => %w[file_input attachment],
          "dropzone" => %w[file_input], "otp" => %w[input_otp], "pin" => %w[input_otp],
          "password" => %w[sensitive_input input], "secret" => %w[sensitive_input],
          "code" => %w[code_block], "snippet" => %w[code_block clipboard_text], "copy" => %w[clipboard_text],
          "divider" => %w[separator], "rule" => %w[separator], "shortcut" => %w[kbd], "hotkey" => %w[kbd],
          "slideshow" => %w[carousel], "gallery" => %w[carousel], "splitter" => %w[resizable],
          "treeview" => %w[tree], "feed" => %w[timeline], "activity" => %w[timeline], "history" => %w[timeline],
          "chat" => %w[bubble message composer chat], "prompt" => %w[composer], "range" => %w[slider],
          "quantity" => %w[number_field], "counter" => %w[number_field], "survey" => %w[questionnaire],
          "settings" => %w[section-card], "delete" => %w[destructive-panel alert_dialog],
          "danger" => %w[destructive-panel], "plans" => %w[pricing], "layout" => %w[app-shell sidebar],
          "header" => %w[page-header top-nav], "avatar" => %w[avatar], "profile" => %w[avatar hover_card]
        }.freeze

        # A search over one server's catalog.
        #
        # @param components [Array<Hash>] each component as `{"name", "summary"}`
        # @param blocks [Hash{String => Hash}] the blocks by name
        # @param recipes [Array<Hash>] the recipes' summaries
        # @param icons [Poetry::Core::Icons::Finder, nil] the active icon set's finder
        # @param guides [#call] a zero-arg callable returning the guidance
        #   files by skill (`{"poetry" => {"SKILL.md" => text}}`), asked the
        #   first time a search needs them
        def initialize(components:, blocks:, recipes:, icons:, guides:)
          @components = components
          @blocks = blocks
          @recipes = recipes
          @icons = icons
          @guides = guides
        end

        # Everything that answers the words, best first.
        #
        # @param query [String] the words
        # @param kind [String, nil] one of {KINDS}, to list that kind alone
        # @return [Array<Result>]
        def find(query, kind: nil)
          words = reading(query).values
          return [] if words.empty?

          found = components(words) + blocks(words) + recipes(words) + guides(words) + icons(query)
          found.select { |result| result.score.positive? && (kind.nil? || result.kind == kind) }
               .sort_by { |result| [-result.score, KINDS.index(result.kind), result.name] }
        end

        # The words a query is searched by, each beside the word as it was
        # written. They differ where nothing here holds the written word
        # and a name is near it ("buton" is read as "button").
        #
        # @param query [String] the words
        # @return [Hash{String => String}] the word written => the word searched
        def reading(query)
          words_of(query).to_h { |word| [word, known.include?(word) ? word : nearest(word)] }
        end

        # The components and blocks a single word most likely names, by
        # their names alone: what a command offers when the name it was
        # given is none.
        #
        # @param word [String] the name that was asked for
        # @param limit [Integer] how many to offer at most
        # @return [Array<Result>]
        def named(word, limit: 3)
          asked = word.to_s.tr("_-", "  ")
          words = reading(asked).values
          find(asked).select do |result|
            %w[component block].include?(result.kind) && name_score(result.name, words).positive?
          end.first(limit)
        end

        private

        # The words of a text that can mean something: lower case, a
        # trailing s dropped, the common ones left out.
        def words_of(text)
          text.to_s.downcase.scan(/[a-z0-9][a-z0-9-]+/).map { |word| stem(word) }.uniq - NOISE
        end

        # A word as a search reads it: without a trailing s, past three letters.
        def stem(word) = word.length > 3 ? word.delete_suffix("s") : word

        # The everyday words, as a search reads a word.
        def also = (@also ||= ALSO.transform_keys { |word| stem(word) })

        # Every word something here holds: the parts of its names, the
        # everyday words, and the words of its summaries, keywords and
        # headings. A word outside it is the only kind read as another.
        def known
          @known ||= begin
            texts = @components.flat_map { |component| [component["name"].tr("_", " "), component["summary"]] }
            texts += @blocks.flat_map do |name, block|
              [name.tr("-", " "), block["title"], block["description"], *Array(block["keywords"])]
            end
            texts += @recipes.flat_map { |recipe| recipe.values_at("name", "title", "description") }
            texts += guide_files.flat_map { |guide| [guide[:file], guide[:title], guide[:headings]] }
            (words_of(texts.join(" ")) + also.keys).to_set
          end
        end

        # Each file of the written guidance, read once: its name, its title,
        # the headings that are not a component's own section (those are
        # the components), and how long it is. A file a family's index
        # names is passed over: it holds one component or one block, which
        # a search finds as what it is, and the index beside the folder is
        # read.
        def guide_files
          @guide_files ||= @guides.call.flat_map do |skill, files|
            files.reject { |path, _text| member_file?(path, files) }.map do |path, text|
              lines = text.to_s.lines
              { skill: skill, path: path, file: File.basename(path, ".md").tr("-_", "  "), size: text.to_s.size,
                title: lines.grep(/\A# /).first.to_s.delete_prefix("# ").strip,
                headings: lines.grep(/\A##+ /).reject { |line| line.include?("`") }.join(" ") }
            end
          end
        end

        # Whether a file of a skill is a component's or a block's own: in
        # a folder with a file of the folder's name beside it
        # (references/forms/button.md beside references/forms.md). The
        # form builder's rules sit in such a folder and are neither, so
        # their file is read.
        def member_file?(path, files)
          files.key?("#{File.dirname(path)}.md") &&
            File.basename(path, ".md") != Poetry::Core::SkillText::BUILDER_FILE
        end

        # The part of a name nearest a word nothing here holds, or the word
        # itself. Only a slip of the hand is read as another word: the same
        # first letter and the same length, give or take a letter. "uptime"
        # is not "time".
        def nearest(word)
          return word unless defined?(DidYouMean::SpellChecker)

          @parts ||= (@components.flat_map { |component| component["name"].split("_") } +
                      @blocks.keys.flat_map { |name| name.split("-") }).map { |part| stem(part) }.uniq
          near = DidYouMean::SpellChecker.new(dictionary: @parts).correct(word).first
          near && near[0] == word[0] && (near.size - word.size).abs <= 1 ? near : word
        end

        # A name's score against the words: each part of it that was asked
        # for, the whole of it, and each everyday word that stands for it.
        def name_score(name, words)
          parts = name.split(/[_-]/).map { |part| stem(part) }
          hits = parts.count { |part| words.include?(part) }
          score = hits * 4
          score += 4 if hits == parts.size
          score + (words.count { |word| also.fetch(word, []).include?(name) } * 5)
        end

        # How many of the words a text holds.
        def text_score(text, words)
          held = words_of(text)
          words.count { |word| held.include?(word) }
        end

        # Each component, scored by its name and its one-line summary.
        def components(words)
          @components.map do |component|
            name = component.fetch("name")
            Result.new(kind: "component", name: name, summary: component["summary"].to_s,
                       run: "#{Poetry::Core::CLI::RUNNER} show #{name}",
                       score: name_score(name, words) + text_score(component["summary"], words))
          end
        end

        # Each block, scored by its name, its keywords, its title and its description.
        def blocks(words)
          @blocks.map do |name, block|
            keywords = Array(block["keywords"]).map { |keyword| stem(keyword.to_s.downcase) }
            score = name_score(name, words) + (words.count { |word| keywords.include?(word) } * 3) +
                    text_score("#{block["title"]} #{block["description"]}", words)
            Result.new(kind: "block", name: name, summary: "#{block["title"]} (a whole section, with its source)",
                       score: score, run: "#{Poetry::Core::CLI::RUNNER} show #{name} --block")
          end
        end

        # Each recipe, scored by its name, its title and its description.
        def recipes(words)
          @recipes.map do |recipe|
            name = recipe.fetch("name")
            written = "#{recipe["title"]} #{recipe["description"]}"
            Result.new(kind: "recipe", name: name, summary: "#{name}: #{recipe["title"]}",
                       run: "#{Poetry::Core::CLI::RUNNER} list recipes",
                       score: name_score(name, words) + text_score(written, words))
          end
        end

        # The written guidance, each file by its name, its title and its
        # headings. The summary says how long the file is.
        def guides(words)
          guide_files.map do |guide|
            file = guide[:path] == "SKILL.md" ? "" : " --file #{guide[:path]}"
            size = guide[:size].to_s.gsub(/(\d)(?=(\d{3})+\z)/) { "#{Regexp.last_match(1)}," }
            Result.new(kind: "guide", name: "#{guide[:skill]}/#{guide[:path]}",
                       summary: "#{guide[:title]} (#{size} characters)",
                       run: "#{Poetry::Core::CLI::RUNNER} guide #{guide[:skill]}#{file}",
                       score: (text_score(guide[:file], words) * 3) +
                              text_score("#{guide[:title]} #{guide[:headings]}", words))
          end
        end

        # The icons the set files under the words, as one result after
        # everything else: the best few by name, and the call that draws
        # the first.
        def icons(query)
          names = @icons ? @icons.find(query.to_s, limit: ICONS).map { |match| match[:name].to_s } : []
          return [] if names.empty?

          [Result.new(kind: "icon", name: names.first, score: 1,
                      summary: "#{names.join(", ")} - poetry_icon(name: #{names.first.to_sym.inspect})",
                      run: "#{Poetry::Core::CLI::RUNNER} icons #{query.to_s.strip}")]
        end
      end
    end
  end
end
