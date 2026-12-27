# frozen_string_literal: true

module Visual
  # Gives a page axe, the way every accessibility walk does before it audits.
  #
  # The source goes to the page by the browser's own command. The session's
  # execute_script reads a script word by word in Ruby before it sends it,
  # to find what it returns and what it names: nothing for a line, half a
  # second of a processor for axe's 600 KB, on every page of a walk.
  module Axe
    # A page that axe did not load on.
    class Unloaded < StandardError; end

    module_function

    # The axe.min.js bundled with axe-core-api.
    def source
      require "axe/configuration"
      ::Axe::Configuration.instance.jslib
    end

    # Loads axe on the page the session has open, unless it is there.
    def give(session)
      return if session.evaluate_script("typeof window.axe !== 'undefined'")

      wrong = session.driver.browser.page.command("Runtime.evaluate", expression: source)["exceptionDetails"]
      return unless wrong

      raise Unloaded, "axe did not load: #{wrong.dig("exception", "description").to_s.lines.first.to_s.strip}"
    end
  end
end
