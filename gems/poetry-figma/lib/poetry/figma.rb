# frozen_string_literal: true

require_relative "figma/version"
require_relative "figma/color"
require_relative "figma/css"
require_relative "figma/tokens"
require_relative "figma/overrides"
require_relative "figma/compiler"
require_relative "figma/screen_compiler"
require_relative "figma/plan"
require_relative "figma/capture"
require_relative "figma/bridge"
require_relative "figma/parity"
require_relative "figma/erb"
require_relative "figma/library"
require_relative "figma/fonts"
require_relative "figma/token_pull"
require_relative "figma/component_pull"
require_relative "figma/review"
require_relative "figma/host_stylesheet"
require_relative "figma/host_page"
require_relative "figma/plan_diff"
require_relative "figma/declarations"

module Poetry
  # Poetry in Figma, both ways. The compiler renders each component through
  # the app's real theme in Chrome and writes a build plan of Figma
  # components and variables bound to Poetry's tokens; the plugin under
  # plugin/ applies the plan to a file and reads a file back; the bridge
  # lets an agent drive the plugin on any Figma plan.
  module Figma
    # The gem's root directory.
    #
    # @return [String]
    def self.root
      File.expand_path("../..", __dir__)
    end
  end
end
