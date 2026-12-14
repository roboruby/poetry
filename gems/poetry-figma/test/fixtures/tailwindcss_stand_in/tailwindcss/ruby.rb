# frozen_string_literal: true

# Stands in for tailwindcss-ruby in poetry-figma's tests (host_stylesheet_test.rb): its executable is bin/tailwindcss
# beside this folder, which writes what it was given after the folder it ran in.
module Tailwindcss
  module Ruby
    def self.executable = File.expand_path("../bin/tailwindcss", __dir__)
  end
end
