# frozen_string_literal: true

# The framework poetry-core renders through, required by `poetry/core`
# after the loader is set up: the option types, ViewComponent, the class
# merger and the Rails engine. A standalone process (poetry/core/standalone)
# never loads this file.

require "active_support/concern"
require "active_model/type/symbol"
require "active_model/type/list"
require "active_model/type/html_safe_string"

ActiveModel::Type.register(:symbol, ActiveModel::Type::Symbol)
ActiveModel::Type.register(:list, ActiveModel::Type::List)

require "view_component"
require "tailwind_merge"

Poetry::Core.framework!

require_relative "engine"
