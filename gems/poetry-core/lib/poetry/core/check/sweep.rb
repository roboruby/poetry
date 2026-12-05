# frozen_string_literal: true

module Poetry
  module Core
    module Check
      # One run of the check over an app's files: the run `bin/rails
      # poetry:check`, `bin/poetry check` and the MCP server's check tool
      # all make, so the three cannot find different things in one file.
      #
      # A caller hands over what it knows of the app. One that booted it
      # (the rake task) has the catalog built from the loaded classes and
      # knows which compiler the app renders with. One that did not (the
      # command line, the MCP server) has the catalog built from the
      # committed files ({Catalog.committed}). The sweep is the same.
      #
      # A run reads the named files, or the app's templates and Ruby when
      # none is named. Set against a revision it marks the warnings a file
      # already held there ({Since}). A run of the whole app adds the
      # findings that belong to no one template: the component templates
      # the gems ship, the names the app's stylesheets share with Poetry's
      # tokens, and the committed registry and controllers manifest gone
      # stale.
      #
      # @example The whole app, set against the last commit
      #   sweep = Sweep.new(root: Rails.root, catalog: catalog, compile: Compile.tier)
      #   sweep.run(since: "HEAD").errors
      #
      # @api private
      class Sweep
        # What a run reads in an app when no file is named: its templates,
        # and its Ruby for the icons it declares.
        PATTERNS = ["app/{views,components}/**/*.html.erb", "app/**/*.rb"].freeze

        # What a run found.
        #
        # @!attribute findings
        #   Every finding of the run, the known warnings among them.
        #   @return [Array<Finding>]
        # @!attribute files
        #   The files the run read, absolute.
        #   @return [Array<String>]
        # @!attribute revision
        #   The revision the run was set against, where it was set against one.
        #   @return [String, nil]
        Result = Struct.new(:findings, :files, :revision, keyword_init: true) do
          # The findings a report lists: all but the warnings already known.
          #
          # @return [Array<Finding>]
          def listed
            findings.reject(&:known)
          end

          # How many errors the run found.
          #
          # @return [Integer]
          def errors
            findings.count { |finding| finding.severity == :error }
          end

          # How many warnings the run lists.
          #
          # @return [Integer]
          def warnings
            listed.size - errors
          end

          # How many warnings were there at the revision and are not listed.
          #
          # @return [Integer]
          def known
            findings.count(&:known)
          end

          # Whether the run found no error.
          #
          # @return [Boolean]
          def passed?
            errors.zero?
          end
        end

        class << self
          # The files a list of paths names in an app. A path is read from
          # the app's root (an absolute one is taken as it is); one that is
          # no file is read as a glob.
          #
          # @param root [String, Pathname] the app root
          # @param paths [Array<String>, nil] paths and globs; nil is the default sweep
          # @return [Array(Array<String>, Array<String>)] the files, absolute
          #   and unique, then the paths that named nothing
          def files(root:, paths: nil)
            root = Pathname.new(root).expand_path
            unmatched = []
            files = (paths || PATTERNS).flat_map do |path|
              # No file's name holds a NUL byte, and the file system raises when asked for one.
              if path.to_s.include?("\0")
                unmatched << path.to_s
                next []
              end

              full = root.join(path.to_s).to_s
              next [full] if paths && File.file?(full)

              Dir.glob(full).tap { |found| unmatched << path.to_s if found.empty? }
            end
            [files.uniq, unmatched]
          end

          # The files among these that are outside the app.
          #
          # @param root [String, Pathname] the app root
          # @param files [Array<String>] absolute paths
          # @return [Array<String>]
          def outside(root:, files:)
            root = Pathname.new(root).expand_path
            files.reject { |file| File.expand_path(file).start_with?("#{root}/") }
          end
        end

        # A sweep of one app.
        #
        # @param root [String, Pathname] the app root
        # @param catalog [Catalog] what the app's templates are checked against
        # @param compile [Compile, nil] the compile tier, or nil to leave it out
        # @param shipped [Array<String, Pathname>, #call] the roots of the
        #   gems whose component templates a run of the whole app compiles,
        #   or a zero-arg callable returning them, asked only by such a run
        # @param live [Boolean] whether the caller booted the app, so the
        #   committed registry can be held against the loaded classes
        # @param tiers [Array<#call>] the findings of the whole app that a
        #   gem above poetry-core owns: each is handed the app's root and
        #   returns findings (poetry-ui's is the one about its reset
        #   floor, so the sweep names no gem)
        def initialize(root:, catalog:, compile: nil, shipped: [], live: false, tiers: [])
          @root = Pathname.new(root).expand_path
          @compile = compile
          @shipped = shipped
          @live = live
          @tiers = tiers
          @runner = Runner.new(catalog, compile: compile)
        end

        # The files a list of paths names in this app ({Sweep.files}).
        #
        # @param paths [Array<String>, nil] paths and globs; nil is the default sweep
        # @return [Array(Array<String>, Array<String>)] the files, then the paths that named nothing
        def expand(paths = nil)
          self.class.files(root: @root, paths: paths)
        end

        # One run.
        #
        # @param files [Array<String>, nil] the files to read, absolute
        #   ({#expand}); nil is the default sweep
        # @param since [String, nil] a revision to set the run against
        #   (HEAD, main, a commit): a warning a file already held there is
        #   marked known. Errors never are
        # @param changed [Boolean] read only the files changed since the
        #   revision (HEAD unless one is named) and the ones git does not
        #   track yet
        # @param design [Boolean] add the taste tier's warnings
        # @param app [Boolean] add the findings of the whole app. Left out
        #   of a run that read no file, so "nothing changed" stays empty
        # @return [Result]
        # @raise [ArgumentError] for a revision that is not one
        def run(files: nil, since: nil, changed: false, design: false, app: true)
          files ||= expand.first
          revision = since.to_s.strip
          earlier = Since.new(root: @root, revision: revision.empty? ? "HEAD" : revision) if changed || !revision.empty?
          files = earlier.changed(files) if changed
          return Result.new(findings: [], files: [], revision: earlier&.revision) if files.empty?

          findings = read(files, @root, design)
          unless revision.empty?
            earlier.earlier(files) do |earlier_root, earlier_files|
              earlier.mark(findings, read(earlier_files, earlier_root, design), earlier_root: earlier_root)
            end
          end
          findings += whole_app(design) if app
          Result.new(findings: findings, files: files, revision: earlier&.revision)
        end

        private

        # What a set of files holds, read from a root: the mechanical
        # findings and, on request, the taste tier's (design-slop warnings
        # in the same vocabulary). One reader for the files as they are and
        # for the files as an earlier revision had them. The taste tier
        # parses templates: the Ruby files in the sweep are the declaration
        # tier's, and a mailer's template is not a page (no stylesheet, no
        # tokens).
        def read(files, root, design)
          found = @runner.run(files, root: root)
          return found unless design

          pages = files.grep(/\.erb\z/).reject { |file| Check.mail_template?(file, root: root) }
          found + pages.flat_map { |file| DesignLint.lint(File.read(file), file: file) }
        end

        # The findings that belong to the app and to no one file read.
        def whole_app(design)
          found = []
          found += @compile.scan(shipped) if @compile
          found += design_nudge if design
          found += token_collisions
          found += registry_state
          found += @tiers.flat_map { |tier| tier.call(@root) }
          found + manifest_state
        end

        # The gems' roots, the app's own left out: its component templates
        # are among the files a run reads.
        def shipped
          roots = @shipped.respond_to?(:call) ? @shipped.call : @shipped
          roots.map { |one| Pathname.new(one) }.reject { |one| one.to_s == @root.to_s }
        end

        # The taste tier's nudge about the stock theme fires only for a
        # FOREIGN DESIGN.md (a brand waiting to be applied): poetry's own
        # export IS the current state.
        def design_nudge
          design_md = @root.join("DESIGN.md")
          foreign = design_md.exist? && DesignMd.parse(design_md.read)["theme"].nil?
          DesignLint.lint_dom(
            doc: nil,
            context: { design_md_present: foreign,
                       overrides_present: @root.join("app/assets/tailwind/poetry/design-overrides.css").exist? }
          )
        end

        # The shared-name tier: every poetry token name or theme key the
        # app's own stylesheets declare. Poetry's values are defaults, so
        # the host's win inside poetry's components too - a warning that
        # says which, and what the role paints, so a name that means
        # something else here is a decision and not a surprise. The
        # installer prints the same report.
        def token_collisions
          CSS::TokenCollisions.scan(root: @root).collisions.map do |collision|
            Finding.new(rule: "token-collision", severity: :warning,
                        message: "#{collision.name} is yours, so it wins inside poetry's " \
                                 "components too - poetry uses it for #{collision.role}",
                        file: collision.path, line: collision.line)
          end
        end

        # The committed app registry (poetry:registry): a file that is not
        # a registry, and, where the caller booted the app, one the live
        # classes no longer match - stale means the boot-free surfaces
        # describe components the app no longer has, or miss new ones.
        # Missing is not a finding (opt-in).
        def registry_state
          if Registry.invalid_at?(@root)
            [Finding.new(
              rule: "registry-invalid", severity: :warning, file: Registry::RELATIVE_PATH,
              message: "the committed app registry is not a registry file (empty, malformed, or the wrong shape) - " \
                       "run `bin/rails poetry:registry` to rewrite it; until then the boot-free surfaces ignore it"
            )]
          elsif @live && HostComponents.committed_state(root: @root) == :stale
            [Finding.new(
              rule: "registry-stale", severity: :warning, file: Registry::RELATIVE_PATH,
              message: "the committed app registry no longer matches app/components - run " \
                       "`bin/rails poetry:registry` and commit (poetry:verify fails on this)"
            )]
          else
            []
          end
        end

        # The app's controllers manifest (poetry:stimulus:manifest) against
        # the sources: stale means validation runs against controllers the
        # app no longer has. Missing is not a finding (opt-in).
        def manifest_state
          return [] unless Stimulus::HostManifest.state(root: @root) == :stale

          [Finding.new(
            rule: "manifest-stale", severity: :warning, file: Stimulus::HostManifest::RELATIVE_PATH,
            message: "the app's controllers manifest no longer matches app/javascript/controllers - run " \
                     "`bin/rails poetry:stimulus:manifest` and commit (poetry:verify fails on this)"
          )]
        end
      end
    end
  end
end
