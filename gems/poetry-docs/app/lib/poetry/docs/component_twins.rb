# frozen_string_literal: true

module Poetry
  module Docs
    # A component page's markdown twin (the append-.md contract): the
    # component's contract section, written from poetry-ui's committed
    # registry, the one every other docs page reads. The registry is read
    # once and again only when its file changes, and each twin is written
    # once for it, so a component page can say whether it has a twin
    # without building a registry or writing anything.
    #
    # @example
    #   Poetry::Docs::ComponentTwins.key("command-dialog") # => "poetry/ui/command/dialog"
    #   Poetry::Docs::ComponentTwins.text("badge")         # => "## Badge ..."
    module ComponentTwins
      LOCK = Mutex.new
      private_constant :LOCK

      module_function

      # The registry key a page slug names, or nil when no component has it.
      #
      # @param slug [String] the page's slug (command-dialog)
      # @return [String, nil] the key (poetry/ui/command/dialog)
      def key(slug)
        current[:keys][slug.to_s]
      end

      # The twin's markdown, or nil when no component has the slug.
      #
      # @param slug [String] the page's slug
      # @return [String, nil]
      def text(slug)
        state = current
        found = state[:keys][slug.to_s] or return nil

        state[:texts].compute_if_absent(found) do
          Poetry::Core::SkillText.new(registry: state[:registry], families: Poetry::Ui::SKILL_FAMILIES)
                                 .sections([ found ])
        end
      end

      # The committed registry, its keys by slug and the twins written from
      # it, read again when the registry file changes.
      #
      # @return [Hash]
      def current
        stamp = File.mtime(Poetry::Ui.root.join(Poetry::Core::Registry::RELATIVE_PATH))
        LOCK.synchronize do
          @current = nil unless @current && @current[:stamp] == stamp
          @current ||= read(stamp)
        end
      end

      # Reads the committed registry and indexes its keys by page slug
      # (DocsCatalog's slug: poetry/ui/command/dialog is command-dialog).
      #
      # @param stamp [Time] the file's modification time, kept to notice a change
      # @return [Hash]
      def read(stamp)
        registry = Poetry::Core::Registry.committed(Poetry::Ui.root)
        keys = registry.entries.keys.to_h { |key| [ key.split("/")[2..].join("-").tr("_", "-"), key ] }
        { stamp: stamp, registry: registry, keys: keys, texts: Concurrent::Map.new }
      end
    end
  end
end
