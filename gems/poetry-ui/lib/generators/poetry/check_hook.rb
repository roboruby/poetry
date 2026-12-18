# frozen_string_literal: true

require "digest"

module Poetry
  module Generators
    # The check hook's names: the script, and where each editor registers
    # it. For the generator that writes them (`poetry:editor`) and for the
    # health check that reads them back (`bin/poetry doctor`), which loads
    # no generator.
    #
    # @api private
    module CheckHook
      # Where the script goes in the app.
      SCRIPT = "bin/poetry-check-hook"
      # The script this version writes.
      TEMPLATE = File.expand_path("editor/templates/poetry-check-hook", __dir__)
      # The scripts earlier versions wrote, by SHA-256, each with the
      # versions that wrote it. An app that holds one of them has not
      # edited its hook: the script is still Poetry's, and this version's
      # replaces it without a question. Anything else that is not this
      # version's script is one the app changed, and is the app's. Two of
      # them were never released: an app built from the 0.2.0 branch
      # before its release holds one. A script that changes again adds
      # the digest it had here.
      EARLIER = {
        "45681cccf74d666b42f750900f8b4c105f2fa8199bca8017dbcf9f7274891399" => "0.0.2 to 0.1.13",
        "ce1d33a9c039f63df7d469ef160653d0de00039bbcb6312c3741af8afc7d847c" => "0.2.0 before its release",
        "08f8145c080c6bc07ab978e69954d1da3b051739163710a09c7ffb4badee6db6" => "0.2.0 before its release",
        "bacd02eb677ef729a72915a5538a446154db2f7ef1ef461780abf695d9ef65b0" => "0.2.0"
      }.freeze
      # Where the hook is registered, by editor: the file, and the two
      # events (after an edit, at a stop).
      HOMES = {
        "claude" => [".claude/settings.json", "Claude Code, PostToolUse on Edit/Write", "Stop"],
        "cursor" => [".cursor/hooks.json", "Cursor, postToolUse on Write", "stop"],
        "codex" => [".codex/hooks.json", "Codex, PostToolUse on apply_patch", "Stop"],
        "gemini" => [".gemini/settings.json", "Gemini CLI, AfterTool on write_file/replace", "AfterAgent"]
      }.freeze
      # The events that are the editor's "about to finish", by editor: what
      # --no-stop-gate leaves out, and takes out of a file that has it.
      STOP_EVENTS = { "claude" => "Stop", "cursor" => "stop", "codex" => "Stop", "gemini" => "AfterAgent" }.freeze

      # What the script at a path is, byte for byte.
      #
      # @param path [String, Pathname] where an app keeps the script
      # @return [Symbol] `:missing`, `:current` (the script this version
      #   writes), `:earlier` (an earlier version's, as that version wrote
      #   it) or `:edited` (anything else)
      def self.state(path)
        return :missing unless File.file?(path)

        text = File.binread(path)
        return :current if text == File.binread(TEMPLATE)

        EARLIER.key?(Digest::SHA256.hexdigest(text)) ? :earlier : :edited
      end

      # The versions that wrote the script at a path.
      #
      # @param path [String, Pathname] where an app keeps the script
      # @return [String, nil] the versions, or nil for a script no earlier version wrote
      def self.written_by(path)
        EARLIER[Digest::SHA256.hexdigest(File.binread(path))] if File.file?(path)
      end
    end
  end
end
