# frozen_string_literal: true

require "erb"
require "resolv"

module Poetry
  module Ui
    # The webmail providers an inbox link can name (poetry_inbox_link), as
    # data: the domains each serves, the mail servers a domain points at
    # when the provider hosts it, and the address of its web inbox, each
    # taken from the provider's own help pages. No provider documents an
    # address that opens a search, so none is kept. An address names its
    # provider by its domain; {find} with provider: :auto also reads the
    # domain's MX records, once, with a short timeout and a cache.
    #
    # @example
    #   Poetry::Ui::Inboxes.find(email: "jane@gmail.com").href(email: "jane@gmail.com")
    #   # => "https://mail.google.com/"
    module Inboxes
      # How long one MX lookup may take, in seconds.
      TIMEOUT = 1.0
      # How long an MX answer is kept, in seconds.
      CACHE_TTL = 3600
      # The most domains whose MX answer is kept at once.
      CACHE_SIZE = 1_000
      # What a domain must look like before it is looked up.
      DOMAIN = /\A(?=.{1,253}\z)[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?(?:\.[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?)+\z/

      # One webmail provider. mail_hosts: are host names or patterns with a
      # * ("*.mail.protection.outlook.com"). hosted_inbox: is the inbox for
      # an address on a domain the provider hosts, with {domain} to fill;
      # nil means inbox:. sources: are the provider's pages each fact is from.
      Provider = Data.define(:key, :name, :icon, :domains, :mail_hosts, :inbox, :hosted_inbox, :sources) do
        # The address of this provider's web inbox for the recipient: its
        # own inbox for an address on one of its domains, the hosted inbox
        # for one on a domain it hosts.
        #
        # @param email [String] the address the email went to
        # @return [String]
        def href(email:)
          domain = email.to_s.strip.rpartition("@").last.downcase
          return inbox if hosted_inbox.nil? || domains.include?(domain)

          hosted_inbox.gsub("{domain}") { ERB::Util.url_encode(domain) }
        end

        # Whether one of these MX hosts is this provider's.
        #
        # @param hosts [Array<String>] a domain's MX hosts, lowercase, no trailing dot
        # @return [Boolean]
        def hosts?(hosts)
          mail_hosts.any? { |pattern| hosts.any? { |host| File.fnmatch?(pattern, host, File::FNM_CASEFOLD) } }
        end
      end

      class << self
        # The provider with this key, or nil.
        #
        # @param key [Symbol, String]
        # @return [Provider, nil]
        def [](key)
          PROVIDERS.find { |provider| provider.key == key.to_sym }
        end

        # The provider for an address: by key when provider: names one, by
        # the address's domain otherwise, and with provider: :auto by the
        # domain's mail servers when the domain names none.
        #
        # @param email [String] the address the email went to
        # @param provider [Symbol, nil] nil, :auto or a provider's key
        # @return [Provider, nil]
        def find(email:, provider: nil)
          return self[provider] unless provider.nil? || provider.to_sym == :auto

          domain = domain_of(email) or return nil
          by_domain(domain) || (by_mail_hosts(mail_hosts(domain)) if provider == :auto)
        end

        # The provider that serves addresses on this domain, or nil.
        #
        # @param domain [String]
        # @return [Provider, nil]
        def by_domain(domain)
          domain = domain.to_s.downcase
          PROVIDERS.find { |provider| provider.domains.include?(domain) }
        end

        # The provider whose mail servers one of these hosts is, or nil.
        #
        # @param hosts [Array<String>] a domain's MX hosts
        # @return [Provider, nil]
        def by_mail_hosts(hosts)
          hosts = hosts.map { |host| host.to_s.downcase.delete_suffix(".") }
          PROVIDERS.find { |provider| provider.hosts?(hosts) }
        end

        # The MX hosts of a domain, looked up once and kept for CACHE_TTL
        # seconds; [] when the lookup fails, times out or the domain is not
        # one.
        #
        # @param domain [String]
        # @return [Array<String>]
        def mail_hosts(domain)
          domain = domain.to_s.downcase
          return [] unless domain.match?(DOMAIN)

          cached(domain) { mail_host_lookup.call(domain) }
        end

        # The lookup mail_hosts runs: a callable from a domain to its MX
        # hosts. Tests set one; nil restores DNS.
        attr_writer :mail_host_lookup

        # The lookup in use: the one a test set, else DNS.
        #
        # @return [#call]
        def mail_host_lookup
          @mail_host_lookup || method(:dns_mail_hosts)
        end

        # Forgets every kept MX answer.
        def clear_cache
          lock.synchronize { cache.clear }
        end

        # The bare address in a sender as mailers write it: "Acme
        # <hello@acme.com>" is hello@acme.com; a bare address is itself.
        #
        # @param sender [String, nil]
        # @return [String, nil]
        def address(sender)
          text = sender.to_s.strip
          return nil if text.empty?

          text[/<([^<>\s]+@[^<>\s]+)>\s*\z/, 1] || text
        end

        private

        # The domain of an address, lowercase, or nil when it has none.
        def domain_of(email)
          domain = email.to_s.strip.rpartition("@").last.downcase
          domain.empty? || !email.to_s.include?("@") ? nil : domain
        end

        # The domain's MX hosts from DNS, giving up after TIMEOUT; [] on any
        # failure, so a lookup never breaks a render.
        def dns_mail_hosts(domain)
          Resolv::DNS.open do |dns|
            dns.timeouts = TIMEOUT
            dns.getresources(domain, Resolv::DNS::Resource::IN::MX).map { |record| record.exchange.to_s }
          end
        rescue Resolv::ResolvError, Resolv::ResolvTimeout, SocketError, SystemCallError, IOError
          []
        end

        # The kept answer for a domain while it is younger than CACHE_TTL,
        # else the block's, kept; the oldest answers go first past CACHE_SIZE.
        def cached(domain)
          now = Process.clock_gettime(Process::CLOCK_MONOTONIC)
          hit = lock.synchronize { cache[domain] }
          return hit.last if hit && now - hit.first < CACHE_TTL

          hosts = Array(yield).map(&:to_s).freeze
          lock.synchronize do
            cache.delete(cache.keys.first) while cache.size >= CACHE_SIZE
            cache[domain] = [now, hosts]
          end
          hosts
        end

        # The kept answers, domain => [when, hosts], oldest first.
        def cache = (@cache ||= {})

        # The lock the kept answers are read and written under.
        def lock = (@lock ||= Mutex.new)
      end
    end
  end
end

require_relative "inboxes/providers"
