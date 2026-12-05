# frozen_string_literal: true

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
    end
  end
end
