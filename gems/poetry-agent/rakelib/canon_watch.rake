# frozen_string_literal: true

# The upstream watch through CanonAgent (see rakelib/canon_watch.rb). Like
# the checkout watch, neither task joins the default gate: asking the
# registry is a human cadence and needs the network. A test holds
# canon.json to the manifests it is written from.
namespace :upstream do
  gem_root = File.expand_path("..", __dir__)
  watch_path = File.join(gem_root, "config/upstream_watch.json")
  canon_path = File.join(gem_root, "canon.json")

  desc "Ask CanonAgent what became of the pinned protocols (FORMAT=markdown prints the registry's own report)"
  task :canon do
    require_relative "canon_watch"
    canon = Poetry::Agent::CanonWatch

    abort "no pins at #{canon_path} - run rake upstream:canon:pin first" unless File.exist?(canon_path)
    manifest = JSON.parse(File.read(canon_path))
    endpoint = ENV.fetch("CANON_URL", canon::ENDPOINT)
    begin
      if ENV["FORMAT"] == "markdown"
        puts canon.check(manifest, endpoint: endpoint, markdown: true)
      else
        puts canon.summarize(canon.check(manifest, endpoint: endpoint))
      end
    rescue canon::Error => e
      abort "upstream:canon: #{e.message}"
    end
  end

  namespace :canon do
    desc "Write canon.json from the watch and vendoring manifests (CURSOR=c_... records the check acted on)"
    task :pin do
      require_relative "canon_watch"
      canon = Poetry::Agent::CanonWatch

      abort "no manifest at #{watch_path} - run rake upstream:pin first" unless File.exist?(watch_path)
      held = File.exist?(canon_path) ? JSON.parse(File.read(canon_path))["cursor"] : nil
      cursor = ENV.fetch("CURSOR", held)
      abort "CURSOR=#{cursor} is not a cursor (c_ and digits)" unless cursor.nil? || cursor.match?(canon::CURSOR)

      manifest = canon.manifest(JSON.parse(File.read(watch_path)), gem_root: gem_root, cursor: cursor)
      File.write(canon_path, "#{JSON.pretty_generate(manifest)}\n")
      files = manifest["pins"].sum { |pin| pin.fetch("files", {}).size }
      tokens = manifest["pins"].sum { |pin| pin.fetch("tokens", {}).values.sum(&:size) }
      puts "upstream:canon:pin: #{manifest["pins"].size} pins, #{files} files, #{tokens} tokens, " \
           "#{cursor ? "cursor #{cursor}" : "no cursor yet"} -> #{canon_path}"
    end
  end
end
