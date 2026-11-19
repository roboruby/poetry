# frozen_string_literal: true

namespace :poetry do
  desc "A picture of a page of the running app, to look at what was built " \
       "(bin/rails poetry:screenshot[/orders]; WIDTH= and HEIGHT= size the window)"
  task :screenshot, [:path] do |_task, args|
    require "poetry/core"

    # No boot: the page is asked of the app that is already running.
    size = { width: ENV.fetch("WIDTH", nil), height: ENV.fetch("HEIGHT", nil) }.compact
    shot = Poetry::Core::Screenshot.new(out_dir: File.join(Dir.pwd, "tmp/poetry/screenshots"))
                                   .take(args[:path], **size)
    puts "#{shot.path} (#{shot.url}, #{shot.width}x#{shot.height})"
  rescue Poetry::Core::Screenshot::Error => e
    abort e.message
  end
end
