# frozen_string_literal: true

# poetry-core, whole: its own code under its loader (core/loader), then the
# framework it renders through (core/framework). An app, and every gem of
# the family, loads it through this file.
#
# A process that reads and never renders requires `poetry/core/standalone`
# first. From then on this file adds nothing to it.

require_relative "core/loader"
require_relative "core/framework" unless Poetry::Core.standalone?
