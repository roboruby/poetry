# frozen_string_literal: true

# The consumer-app audit: the inventory against the catalog, the paint
# outside the tokens, the check's and the design tier's findings, the
# partials nothing renders, the routes, pages and edges. Writes
# .poetry/audit/{summary,inventory,health,flows}.json and report.html, and
# prints the summary (POETRY_AUDIT_JSON=1 prints the summary as JSON).
# Loaded automatically by the engine (lib/tasks).
namespace :poetry do
  desc "Audit the app: components and axes used, raw colors, font sizes, findings, dead partials, routes and " \
       "edges -> .poetry/audit/ (POETRY_AUDIT_JSON=1 prints the summary as JSON; POETRY_COMPILED_CSS overrides " \
       "the stylesheet the report inlines; DRY_RUN=1 names the reports and writes none)"
  task audit: :environment do
    unless Poetry::Core::CSS::TemplateClasses.available?
      abort "poetry:audit: the herb gem is required to parse templates - " \
            "`bin/rails g poetry:install` adds it to your development group"
    end

    Rails.application.eager_load!
    compiled = ENV["POETRY_COMPILED_CSS"] || Rails.root.join("app/assets/builds/tailwind.css").to_s
    audit = Poetry::Ui::Audit.new(root: Rails.root, catalog: Poetry::Ui::CheckCatalog.build(root: Rails.root),
                                  routes: Poetry::Ui::Audit.routes_from(Rails.application.routes),
                                  compiled_css: compiled, app: Rails.application.class.module_parent_name)
    audit.run
    if Poetry::Ui::DryRun.on?
      # The reports are rewritten on every run: named, never compared.
      names = audit.data.keys.map { |name| "#{name}.json" } + ["report.html"]
      puts audit.summary_text
      names.each do |name|
        puts "poetry:audit: #{Poetry::Ui::DryRun.line(Rails.root.join(Poetry::Ui::Audit::OUTPUT, name), nil,
                                                      root: Rails.root)}"
      end
      next
    end
    files = audit.write

    if ENV["POETRY_AUDIT_JSON"] == "1"
      puts JSON.pretty_generate(audit.data["summary"])
    else
      puts audit.summary_text
      puts "  wrote       #{files.map { |file| file.relative_path_from(Rails.root) }.join(", ")}"
      puts "  the report  open #{files.last.relative_path_from(Rails.root)}" \
           "#{" (no compiled stylesheet at #{compiled}: unstyled)" unless File.exist?(compiled)}"
    end
  end
end
