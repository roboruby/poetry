# frozen_string_literal: true

# The agent tools' registrar is poetry-agent's controller, which this gem's
# manifest does not hold. A test that renders a component with `webmcp:`
# puts a stand-in entry in the catalog for the block.
module WebmcpRegistrar
  # @yield with the registrar in the Stimulus manifest's catalog
  # @return [Object] the block's value
  def with_registrar_manifest
    catalog = Poetry::Core::Stimulus::Manifest.catalog
    registrar = Poetry::Core::Concerns::AgentTools::WEBMCP_CONTROLLER
    had = catalog.key?(registrar)
    catalog[registrar] ||= {
      "targets" => [],
      "values" => { "name" => { "type" => "String" }, "tools" => { "type" => "Array" },
                    "budget" => { "type" => "Number", "default" => 20 } },
      "classes" => [], "methods" => %w[connect disconnect register unregister], "events" => []
    }
    yield
  ensure
    catalog.delete(registrar) unless had
  end
end
