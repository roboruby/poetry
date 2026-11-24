# frozen_string_literal: true

require "json"
require_relative "../lib/poetry/agent/upstream_watch"

module Poetry
  module Agent
    # The upstream watch's second reader: CanonAgent (canonagent.com), a
    # public registry of the agent protocols that records what changes in
    # them. Where {UpstreamWatch} diffs local checkouts, this asks the
    # registry. The pins Poetry already keeps (the watch manifest's files
    # and tokens, the vendoring manifests' files, and the revision of each
    # protocol the gem implements) are written out as `canon.json`, and
    # `rake upstream:canon` posts that file to the registry's pin check,
    # which answers what became of each pin and what was published since
    # the manifest's cursor. It needs no checkout and reads history a
    # checkout does not hold. It cannot see a file the registry does not
    # watch, and the answer names each one, so the checkout watch stays
    # the reader of those. Like the watch it is an alarm, not a gate: it
    # lives with the rake tasks, the gem does not ship it, and no test
    # reaches the network.
    #
    # @api private
    module CanonWatch
      module_function

      # The registry could not be asked, or refused the manifest.
      class Error < StandardError; end

      # Where a pin manifest is checked.
      ENDPOINT = "https://canonagent.com/api/v1/pins/check"

      # The schema `canon.json` follows.
      SCHEMA = "https://canonagent.com/schemas/canon-1.json"

      # The registry's entry for each protocol, the revision of it the gem
      # implements (`track: "head"` for a living document), and where
      # Poetry's file and token pins for it come from: a tree of the watch
      # manifest or a vendoring manifest ({UpstreamWatch::TREES},
      # {UpstreamWatch::VENDORED}).
      PINS = [
        { spec: "ag-ui", revision: "1.0", tree: "ag-ui" },
        { spec: "webmcp", track: "head", tree: "webmcp" },
        { spec: "mcp", revision: "2026-07-28" },
        { spec: "a2ui", revision: "v1.0", vendored: "A2UI" },
        { spec: "mcp-apps", revision: "2026-01-26", vendored: "ext-apps" }
      ].freeze

      # A cursor as the registry writes one.
      CURSOR = /\Ac_\d{1,18}\z/

      # The impacts a report lists one by one; the rest are counted.
      LISTED = %w[breaking behavioral].freeze

      # How many paths or changes a report names before it counts the rest.
      SHOWN = 8

      # Poetry's pins in the registry's `canon.json` form.
      #
      # @param watch [Hash] the upstream watch manifest (`config/upstream_watch.json`)
      # @param gem_root [String] the gem's directory, where the vendoring manifests are
      # @param cursor [String, nil] the cursor of the last check acted on
      # @return [Hash]
      def manifest(watch, gem_root:, cursor: nil)
        pins = PINS.map do |pin|
          files, tokens = sources(pin, watch, gem_root)
          { "spec" => pin[:spec], "revision" => pin[:revision], "track" => pin[:track],
            "files" => (files unless files.empty?), "tokens" => (tokens unless tokens.empty?) }.compact
        end
        { "$schema" => SCHEMA, "canon" => 1, "cursor" => cursor, "pins" => pins }.compact
      end

      # One protocol's file digests and tokens, from where Poetry pins them.
      #
      # @param pin [Hash] one of {PINS}
      # @param watch [Hash] the upstream watch manifest
      # @param gem_root [String] the gem's directory
      # @return [Array(Hash, Hash)] files by path with their digests, and tokens by file
      def sources(pin, watch, gem_root)
        if pin[:tree]
          tree = watch.fetch(pin[:tree], {})
          [digests(tree.fetch("files", {})), tree.fetch("tokens", {})]
        elsif pin[:vendored]
          sums = File.join(gem_root, UpstreamWatch::VENDORED.fetch(pin[:vendored])[:sums])
          [digests(File.readlines(sums, chomp: true).to_h { |line| line.split("  ", 2).reverse }), {}]
        else
          [{}, {}]
        end
      end

      # Hexadecimal SHA-256 sums in the form the registry reads.
      #
      # @param files [Hash{String => String}] sums by path
      # @return [Hash{String => String}]
      def digests(files)
        files.transform_values { |sum| "sha256:#{sum}" }
      end

      # Asks the registry what became of a manifest's pins.
      #
      # @param manifest [Hash] a {manifest}
      # @param endpoint [String] the pin check's address
      # @param markdown [Boolean] ask for the registry's own report, written for a coding agent
      # @param transport [#call] posts a body with headers and answers a status and a body; the network by default
      # @return [Hash, String] the answer parsed, or the report's text
      # @raise [Error] when the registry cannot be reached, refuses the manifest or answers something unreadable
      def check(manifest, endpoint: ENDPOINT, markdown: false, transport: method(:post))
        headers = { "Content-Type" => "application/json", "User-Agent" => "poetry-agent upstream watch",
                    "Accept" => markdown ? "text/markdown" : "application/json" }
        status, body = transport.call(endpoint, JSON.generate(manifest), headers)
        raise Error, "the pin check answered #{status}: #{refusal(body)}" unless status == 200

        markdown ? body : JSON.parse(body)
      rescue JSON::ParserError
        raise Error, "the pin check answered something that is not JSON"
      end

      # Posts a body over HTTP.
      #
      # @param endpoint [String] the address
      # @param body [String] what to send
      # @param headers [Hash] the request's headers
      # @return [Array(Integer, String)] the status and the body
      # @raise [Error] when the address cannot be reached
      def post(endpoint, body, headers)
        require "net/http"
        require "openssl"

        uri = URI(endpoint)
        http = Net::HTTP.new(uri.host, uri.port)
        http.use_ssl = uri.scheme == "https"
        http.open_timeout = 10
        http.read_timeout = 30
        response = http.post(uri.request_uri, body, headers)
        [response.code.to_i, response.body.to_s.dup.force_encoding(Encoding::UTF_8)]
      rescue SystemCallError, SocketError, IOError, Timeout::Error, OpenSSL::SSL::SSLError => e
        raise Error, "#{endpoint} could not be reached (#{e.class}: #{e.message})"
      end

      # What a refusal says, in a line.
      #
      # @param body [String] the refusal's body
      # @return [String]
      def refusal(body)
        said = JSON.parse(body)
        found = Array(said["errors"]).map { |error| "#{error["at"]} #{error["message"]}".strip }
        [said["message"], *found].compact.join("; ")
      rescue JSON::ParserError, TypeError
        body.to_s[0, 200]
      end

      # Whether an answered pin reports drift: a revision that is no longer
      # the current one, or that was edited again since the cursor, a pinned
      # file that changed, or a token that is gone. A file the registry does
      # not watch is a gap in what it can see, not drift; and a revision
      # edited after its release stays so for good, so that alone is said
      # on its line and is drift only while such an edit is among the
      # changes answered.
      #
      # @param pin [Hash] one pin of an answer
      # @return [Boolean]
      def drift?(pin)
        return true if pin["state"]

        revision = pin["revision"] || {}
        %w[superseded unknown].include?(revision["state"]) || edited_since?(pin) ||
          states(pin["files"]).key?("changed") || states(pin["tokens"]).key?("absent")
      end

      # Whether a pinned revision was edited after its release in the changes answered.
      #
      # @param pin [Hash] one pin of an answer
      # @return [Boolean]
      def edited_since?(pin)
        pin.dig("revision", "edited_after_release") == true &&
          Array(pin.dig("events", "items")).any? { |event| event["kind"] == "edit_after_release" }
      end

      # An answer's files or tokens, grouped by what the registry found.
      #
      # @param entries [Array<Hash>, nil] the files or the tokens of a pin
      # @return [Hash{String => Array<Hash>}]
      def states(entries)
        Array(entries).group_by { |entry| entry["state"] }
      end

      # The report for an answer, a few lines a pin.
      #
      # @param answer [Hash] a {check} result
      # @return [String]
      def summarize(answer)
        pins = Array(answer["pins"])
        since = answer["since"] ? "changes published after #{answer["since"]}" : "no cursor yet, so the newest changes"
        lines = ["canon: #{pins.size} pins checked at #{answer["cursor"]} (#{since}); " \
                 "#{pins.count { |pin| drift?(pin) }} with drift"]
        pins.each { |pin| lines.concat(pin_lines(pin)) }
        lines << "canon: when this is acted on, rake upstream:canon:pin CURSOR=#{answer["cursor"]}"
        lines.join("\n")
      end

      # One pin's lines of a report.
      #
      # @param pin [Hash] one pin of an answer
      # @return [Array<String>]
      def pin_lines(pin)
        return ["#{pin["spec"]}: not checked, #{pin["message"]}"] if pin["state"]

        lines = ["#{pin["spec"]} (#{pin["name"]}): #{drift?(pin) ? "drift" : "no drift"}"]
        lines << revision_line(pin["revision"]) if pin["revision"]
        lines << track_line(pin["track"]) if pin["track"]
        lines.concat(file_lines(pin["files"]), token_lines(pin["tokens"]), event_lines(pin["events"]))
      end

      # What became of a pinned revision.
      #
      # @param revision [Hash] a pin's revision, as answered
      # @return [String]
      def revision_line(revision)
        state = revision["state"]
        state = "superseded by #{revision.dig("superseded_by", "label")}" if revision["superseded_by"]
        state = "unknown to the registry (it knows #{Array(revision["known"]).join(", ")})" if state == "unknown"
        edited = revision["edited_after_release"] == true ? ", edited after its release" : ""
        "  revision #{revision["pinned"]}: #{state}#{edited}"
      end

      # Where a living document stands.
      #
      # @param track [Hash] a pin's track, as answered
      # @return [String]
      def track_line(track)
        newest = track.dig("newest_revision", "label") || track["latest"]
        "  following the head#{"; newest labelled revision #{newest}" if newest}"
      end

      # What became of the pinned files: the changed ones by name, the rest counted.
      #
      # @param files [Array<Hash>, nil] a pin's files, as answered
      # @return [Array<String>]
      def file_lines(files)
        found = states(files)
        return [] if found.empty?

        counts = found.map { |state, entries| "#{entries.size} #{state.tr("_", " ")}" }.join(", ")
        changed = Array(found["changed"]).first(SHOWN).map do |file|
          "    changed #{file["changed_at"].to_s[0, 10]} #{file["path"]} #{file.dig("diff", "html")}".rstrip
        end
        ["  files: #{counts}", *changed, *more(found["changed"]), *unwatched(found["not_watched"])]
      end

      # What became of the pinned tokens: the missing ones by name, the rest
      # counted (a token's unwatched file is named once, with the files).
      #
      # @param tokens [Array<Hash>, nil] a pin's tokens, as answered
      # @return [Array<String>]
      def token_lines(tokens)
        found = states(tokens)
        return [] if found.empty?

        counts = found.map { |state, entries| "#{entries.size} #{state.tr("_", " ")}" }.join(", ")
        absent = Array(found["absent"]).map { |token| "    gone from #{token["path"]}: #{token["token"]}" }
        ["  tokens: #{counts}", *absent]
      end

      # The files the registry does not watch, which the checkout watch still reads.
      #
      # @param entries [Array<Hash>, nil] the files or tokens answered `not_watched`
      # @return [Array<String>]
      def unwatched(entries)
        paths = Array(entries).map { |entry| entry["path"] }.uniq
        return [] if paths.empty?

        ["    not watched by the registry: #{paths.first(SHOWN).join(", ")}" \
         "#{" and #{paths.size - SHOWN} more" if paths.size > SHOWN}"]
      end

      # A line for what a list left out.
      #
      # @param entries [Array, nil] the whole list
      # @return [Array<String>]
      def more(entries)
        rest = Array(entries).size - SHOWN
        rest.positive? ? ["    and #{rest} more"] : []
      end

      # The changes published for a pin: counted by impact, the breaking
      # and behavioural ones by name.
      #
      # @param events [Hash, nil] a pin's events, as answered
      # @return [Array<String>]
      def event_lines(events)
        items = Array(events && events["items"])
        return [] if items.empty?

        counts = items.group_by { |event| event["impact"] }.map { |impact, held| "#{held.size} #{impact}" }.join(", ")
        shown = items.size < events["total"].to_i ? "the newest #{items.size} of #{events["total"]}" : items.size.to_s
        listed = items.select { |event| LISTED.include?(event["impact"]) }
        listed = listed.sort_by { |event| event["occurred_at"].to_s }.reverse
        named = listed.first(SHOWN).map do |event|
          "    #{event["occurred_at"].to_s[0,
                                           10]} #{event["impact"]}: #{event["title"]} #{event.dig("urls",
                                                                                                  "html")}".rstrip
        end
        ["  changes: #{shown} (#{counts})", *named, *more(listed)]
      end
    end
  end
end
