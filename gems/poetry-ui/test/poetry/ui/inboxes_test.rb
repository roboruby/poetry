# frozen_string_literal: true

require "test_helper"

module Poetry
  module Ui
    # The mechanics every entry in the provider table rides on: which
    # inbox an address opens, how a domain's mail servers are matched,
    # read and kept, and how a sender is read. The table itself is tested
    # provider by provider in inbox_providers_test.rb.
    class InboxesTest < Minitest::Test
      def setup
        Inboxes.clear_cache
        @lookups = []
        Inboxes.mail_host_lookup = lambda do |domain|
          @lookups << domain
          { "acme.test" => ["aspmx.l.google.com."], "corp.test" => ["corp-test.mail.protection.outlook.com"],
            "own.test" => ["mx.own.test"] }.fetch(domain, [])
        end
      end

      def teardown
        Inboxes.mail_host_lookup = nil
        Inboxes.clear_cache
      end

      # Runs the block with object.name answered by the callable, then puts
      # the original back.
      def replacing(object, name, callable)
        original = object.method(name)
        object.singleton_class.define_method(name, &callable)
        yield
      ensure
        object.singleton_class.define_method(name, original)
      end

      def provider(**)
        Inboxes::Provider.new(key: :test, name: "Test Mail", icon: nil, domains: ["test.example"],
                              mail_hosts: ["mx.test.example", "*.hosted.test.example"],
                              inbox: "https://mail.test.example/", hosted_inbox: "https://mail.test.example/a/{domain}",
                              sources: [], **)
      end

      def test_an_address_on_the_providers_own_domain_opens_its_inbox
        assert_equal "https://mail.test.example/", provider.href(email: "jane@test.example")
        assert_equal "https://mail.test.example/", provider.href(email: " Jane@TEST.example ")
      end

      def test_an_address_on_a_domain_it_hosts_opens_the_hosted_inbox
        assert_equal "https://mail.test.example/a/acme.test", provider.href(email: "jane@acme.test")
      end

      def test_without_a_hosted_inbox_every_address_opens_the_inbox
        assert_equal "https://mail.test.example/", provider(hosted_inbox: nil).href(email: "jane@acme.test")
      end

      def test_the_domain_cannot_break_out_of_the_hosted_inbox_address
        assert_equal "https://mail.test.example/a/x%2Fy%3Fz%3D1%23", provider.href(email: "jane@x/y?z=1#")
      end

      def test_a_mail_host_matches_by_name_or_by_pattern
        assert provider.hosts?(["mx.test.example"])
        assert provider.hosts?(["other.test", "acme-test.hosted.test.example"])
        refute provider.hosts?(["mx.test.example.evil", "hosted.test.example.evil"])
        refute provider.hosts?([])
      end

      def test_a_sender_as_mailers_write_it_is_read_for_its_address
        assert_equal "hello@acme.com", Inboxes.address("Acme <hello@acme.com>")
        assert_equal "hello@acme.com", Inboxes.address(%("Acme, Inc." <hello@acme.com>))
        assert_equal "hello@acme.com", Inboxes.address(" hello@acme.com ")
        assert_nil Inboxes.address("")
        assert_nil Inboxes.address(nil)
      end

      def test_auto_reads_the_mail_servers_only_when_the_domain_names_no_provider
        assert_equal :gmail, Inboxes.find(email: "jane@acme.test", provider: :auto)&.key
        assert_equal :microsoft365, Inboxes.find(email: "jane@corp.test", provider: :auto)&.key
        assert_nil Inboxes.find(email: "jane@own.test", provider: :auto)
        assert_equal :gmail, Inboxes.find(email: "jane@gmail.com", provider: :auto)&.key
        assert_equal %w[acme.test corp.test own.test], @lookups
      end

      def test_without_auto_no_mail_servers_are_read
        Inboxes.find(email: "jane@acme.test")

        assert_empty @lookups
      end

      def test_a_domains_mail_servers_are_read_once_and_kept
        2.times { Inboxes.mail_hosts("acme.test") }
        Inboxes.mail_hosts("ACME.test")

        assert_equal ["acme.test"], @lookups
      end

      def test_a_kept_answer_is_read_again_once_it_is_old
        Inboxes.mail_hosts("acme.test")
        clock = Process.clock_gettime(Process::CLOCK_MONOTONIC) + Inboxes::CACHE_TTL + 1
        replacing(Process, :clock_gettime, ->(*) { clock }) { Inboxes.mail_hosts("acme.test") }

        assert_equal %w[acme.test acme.test], @lookups
      end

      def test_something_that_is_not_a_domain_is_never_looked_up
        ["", "-bad.test", "no_dots", "a..b", "x" * 300].each { |domain| assert_empty Inboxes.mail_hosts(domain) }
        assert_nil Inboxes.find(email: "not an address", provider: :auto)
        assert_empty @lookups
      end

      def test_a_failed_lookup_is_no_mail_servers
        Inboxes.mail_host_lookup = nil
        failing = Object.new
        failing.define_singleton_method(:timeouts=) { |_| nil }
        failing.define_singleton_method(:getresources) { |*| raise Resolv::ResolvError, "no answer" }

        replacing(Resolv::DNS, :open, ->(*, &block) { block.call(failing) }) do
          assert_empty Inboxes.mail_hosts("acme.test")
        end
      end

      def test_the_dns_lookup_gives_up_after_the_timeout
        Inboxes.mail_host_lookup = nil
        seen = nil
        dns = Object.new
        dns.define_singleton_method(:timeouts=) { |value| seen = value }
        dns.define_singleton_method(:getresources) { |*| [] }
        replacing(Resolv::DNS, :open, ->(*, &block) { block.call(dns) }) { Inboxes.mail_hosts("acme.test") }

        assert_equal Inboxes::TIMEOUT, seen
      end

      def test_the_cache_holds_at_most_its_size
        Inboxes.mail_host_lookup = ->(_) { [] }
        (Inboxes::CACHE_SIZE + 5).times { |index| Inboxes.mail_hosts("d#{index}.test") }

        assert_equal Inboxes::CACHE_SIZE, Inboxes.send(:cache).size
        refute Inboxes.send(:cache).key?("d0.test")
      end
    end
  end
end
