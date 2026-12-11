require "test_helper"

# The newsletter client (Poetry::Docs::Beehiiv): where its key and
# publication come from, and the one request a subscription makes. The
# network is swapped for a recorder; nothing leaves the machine.
class BeehiivTest < ActiveSupport::TestCase
  Beehiiv = Poetry::Docs::Beehiiv

  # Net::HTTP as far as the client uses it: the settings it is given and
  # the request it sends, answered with a set response.
  class Connection
    attr_reader :host, :port, :sent
    attr_accessor :use_ssl, :open_timeout, :read_timeout

    def initialize(host, port, response)
      @host = host
      @port = port
      @response = response
    end

    def request(request)
      @sent = request
      @response
    end
  end

  setup { configure(nil, nil) }
  teardown { configure(nil, nil) }

  test "the key and the publication come from the config, then the environment, and the publication has a default" do
    with_env("BEEHIIV_API_KEY" => nil, "BEEHIIV_PUBLICATION_ID" => nil) do
      assert_equal [ nil, false, Beehiiv::PUBLICATION_ID ], [ Beehiiv.api_key, Beehiiv.configured?, Beehiiv.publication_id ]
    end
    with_env("BEEHIIV_API_KEY" => "env-key", "BEEHIIV_PUBLICATION_ID" => "pub_env") do
      assert_equal [ "env-key", true, "pub_env" ], [ Beehiiv.api_key, Beehiiv.configured?, Beehiiv.publication_id ]
      configure("config-key", "pub_config")

      assert_equal [ "config-key", "pub_config" ], [ Beehiiv.api_key, Beehiiv.publication_id ]
      assert_equal "https://api.beehiiv.com/v2/publications/pub_config/subscriptions", Beehiiv.endpoint.to_s
    end
  end

  test "a subscription posts the address to the publication over TLS, with short timeouts" do
    configure("test-key", "pub_test")
    result, connection = through(Net::HTTPCreated.new("1.1", "201", "Created")) do
      Beehiiv.subscribe(email: "ada@example.test", referring_site: "https://poetryui.com/pricing")
    end

    assert result
    assert_equal [ "api.beehiiv.com", 443, true, 5, 5 ],
                 [ connection.host, connection.port, connection.use_ssl, connection.open_timeout, connection.read_timeout ]
    assert_equal [ "POST", "/v2/publications/pub_test/subscriptions", "application/json", "Bearer test-key" ],
                 [ connection.sent.method, connection.sent.path, connection.sent["Content-Type"], connection.sent["Authorization"] ]
    assert_equal({ "email" => "ada@example.test", "reactivate_existing" => true, "send_welcome_email" => true,
                   "utm_source" => "poetryui.com", "utm_medium" => "website", "utm_campaign" => "landing_subscribe_dialog",
                   "referring_site" => "https://poetryui.com/pricing" }, JSON.parse(connection.sent.body))
  end

  test "a subscription without a referring site leaves it out, and one beehiiv refuses is an error naming its status" do
    configure("test-key", nil)
    error, connection = through(Net::HTTPUnprocessableEntity.new("1.1", "422", "Unprocessable")) do
      assert_raises(Beehiiv::Error) { Beehiiv.subscribe(email: "ada@example.test") }
    end

    assert_equal "beehiiv responded 422", error.message
    refute JSON.parse(connection.sent.body).key?("referring_site")
  end

  test "a subscription with no key is refused before any request" do
    with_env("BEEHIIV_API_KEY" => nil) do
      _error, connection = through(Net::HTTPCreated.new("1.1", "201", "Created")) do
        assert_raises(Beehiiv::Error) { Beehiiv.subscribe(email: "ada@example.test") }
      end

      assert_nil connection
    end
  end

  private

  def configure(key, publication)
    Poetry::Docs.config.beehiiv_api_key = key
    Poetry::Docs.config.beehiiv_publication_id = publication
  end

  # Runs the block with each connection the client opens answered with
  # +response+; gives back what the block returned and the last connection.
  def through(response)
    made = nil
    original = Net::HTTP.method(:new)
    Net::HTTP.define_singleton_method(:new) { |host, port| made = Connection.new(host, port, response) }
    [ yield, made ]
  ensure
    Net::HTTP.define_singleton_method(:new, original)
  end

  def with_env(values)
    kept = values.keys.to_h { |key| [ key, ENV.fetch(key, nil) ] }
    values.each { |key, value| ENV[key] = value }
    yield
  ensure
    kept.each { |key, value| ENV[key] = value }
  end
end
