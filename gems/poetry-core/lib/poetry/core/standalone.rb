# frozen_string_literal: true

# poetry-core standing alone, for a process that reads and never renders:
# its own code under its loader, with none of the framework it renders
# through. Required first, it makes every later `require "poetry/core"`
# stop at the same place, so the entry file of an icon gem (which requires
# poetry/core) registers its set without bringing in Rails.
#
#   require "poetry/core/standalone"
#   require "poetry/lucide"
#   Poetry::Core::Registry.gem_roots(app_root: Dir.pwd)
#
# What is reachable: the registries, the check, the icon sets, the
# controller manifests, the token and design readers. What is not: a
# component class, a helper, a preview, the engine. A file under lib/ that
# needs a piece of the framework requires that piece itself.
#
# In a process where the framework side is loaded already, requiring this
# changes nothing (Poetry::Core.standalone? stays false).

require_relative "loader"

Poetry::Core.standalone!
