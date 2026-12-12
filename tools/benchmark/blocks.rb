# frozen_string_literal: true

# The runner bin/benchmark starts in each tree's gems/poetry-ui, under that
# tree's bundle (compare.rb). It boots the gem's test app, renders each
# block template warm, and writes to the --json file each block's median
# time, the objects one render allocates and the size of what it rendered.
# The time is the process's own CPU time: on a machine other work shares,
# the wall clock counts the time another process ran.
#
#   bundle exec ruby tools/benchmark/blocks.rb --json out.json [--renders 20] [--only REGEXP]
require "json"
require "optparse"

options = { renders: 20 }
OptionParser.new do |parser|
  parser.on("--json FILE") { |value| options[:json] = value }
  parser.on("--renders N", Integer) { |value| options[:renders] = value }
  parser.on("--only REGEXP") { |value| options[:only] = Regexp.new(value) }
end.parse!(ARGV)

ENV["RAILS_ENV"] ||= "test"
ENV["COVERAGE"] ||= "0"
require File.expand_path("test/dummy/config/environment", Dir.pwd)
Rails.application.eager_load!

clock = -> { Process.clock_gettime(Process::CLOCK_PROCESS_CPUTIME_ID) }
render = ->(source) { ApplicationController.render(inline: source, layout: nil) }
templates = Dir.glob(Poetry::Ui.root.join("lib/generators/poetry/block/templates", "*.html.erb").to_s)
blocks = templates.filter_map do |path|
  name = File.basename(path, ".html.erb")
  next if options[:only] && !name.match?(options[:only])

  source = File.read(path)
  # Ten first, so YJIT has compiled what the timed renders run.
  10.times { render.call(source) }
  GC.start
  allocated = GC.stat(:total_allocated_objects)
  times = Array.new(options[:renders]) do
    started = clock.call
    render.call(source)
    clock.call - started
  end
  objects = (GC.stat(:total_allocated_objects) - allocated) / options[:renders]
  [name, { "ms" => times.sort[times.size / 2] * 1000, "objects" => objects, "bytes" => render.call(source).bytesize }]
end
yjit = defined?(RubyVM::YJIT) ? RubyVM::YJIT.enabled? : false
File.write(options.fetch(:json), JSON.generate("ruby" => RUBY_VERSION, "yjit" => yjit, "blocks" => blocks.to_h))
