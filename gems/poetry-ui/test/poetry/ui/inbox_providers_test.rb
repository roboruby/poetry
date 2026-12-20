# frozen_string_literal: true

require "test_helper"

module Poetry
  module Ui
    # The provider table, provider by provider: each address names its
    # provider and opens the inbox that provider documents, and each mail
    # server a provider documents names it. A change to the table is a
    # change to one of these rows, made from the provider's own pages.
    class InboxProvidersTest < Minitest::Test
      ADDRESSES = {
        "jane@gmail.com" => [:gmail, "https://mail.google.com/"],
        "jane@googlemail.com" => [:gmail, "https://mail.google.com/"],
        "jane@outlook.com" => [:outlook, "https://outlook.live.com/"],
        "jane@hotmail.com" => [:outlook, "https://outlook.live.com/"],
        "jane@live.com" => [:outlook, "https://outlook.live.com/"],
        "jane@msn.com" => [:outlook, "https://outlook.live.com/"],
        "jane@outlook.de" => [:outlook, "https://outlook.live.com/"],
        "jane@yahoo.com" => [:yahoo, "https://mail.yahoo.com/"],
        "jane@myyahoo.com" => [:yahoo, "https://mail.yahoo.com/"],
        "jane@yahoo.co.uk" => [:yahoo, "https://mail.yahoo.com/"],
        "jane@ymail.com" => [:yahoo, "https://mail.yahoo.com/"],
        "jane@rocketmail.com" => [:yahoo, "https://mail.yahoo.com/"],
        "jane@aol.com" => [:aol, "https://mail.aol.com/"],
        "jane@verizon.net" => [:aol, "https://mail.aol.com/"],
        "jane@icloud.com" => [:icloud, "https://www.icloud.com/mail"],
        "jane@me.com" => [:icloud, "https://www.icloud.com/mail"],
        "jane@mac.com" => [:icloud, "https://www.icloud.com/mail"],
        "jane@proton.me" => [:proton, "https://mail.proton.me/"],
        "jane@protonmail.com" => [:proton, "https://mail.proton.me/"],
        "jane@pm.me" => [:proton, "https://mail.proton.me/"],
        "jane@protonmail.ch" => [:proton, "https://mail.proton.me/"],
        "jane@fastmail.com" => [:fastmail, "https://app.fastmail.com/"],
        "jane@fastmail.fm" => [:fastmail, "https://app.fastmail.com/"],
        "jane@fastmail.de" => [:fastmail, "https://app.fastmail.com/"],
        "jane@fastmail.us" => [:fastmail, "https://app.fastmail.com/"],
        "jane@zohomail.com" => [:zoho, "https://mail.zoho.com/"],
        "jane@hey.com" => [:hey, "https://app.hey.com/topics/everything"],
        "jane@gmx.com" => [:gmx_com, "https://www.gmx.com/"],
        "jane@gmx.co.uk" => [:gmx_com, "https://www.gmx.com/"],
        "jane@gmx.de" => [:gmx_net, "https://www.gmx.net/"],
        "jane@gmx.net" => [:gmx_net, "https://www.gmx.net/"],
        "jane@mail.com" => [:mail_com, "https://www.mail.com/"],
        "jane@usa.com" => [:mail_com, "https://www.mail.com/"],
        "jane@yandex.com" => [:yandex, "https://mail.yandex.com/"],
        "jane@yandex.ru" => [:yandex, "https://mail.yandex.com/"],
        "jane@ya.ru" => [:yandex, "https://mail.yandex.com/"],
        "jane@tuta.com" => [:tuta, "https://app.tuta.com/"],
        "jane@tutanota.com" => [:tuta, "https://app.tuta.com/"],
        "jane@keemail.me" => [:tuta, "https://app.tuta.com/"],
        "jane@web.de" => [:web_de, "https://web.de/"],
        "jane@email.de" => [:web_de, "https://web.de/"]
      }.freeze

      MAIL_HOSTS = {
        ["smtp.google.com"] => :gmail,
        ["aspmx.l.google.com.", "alt1.aspmx.l.google.com."] => :gmail,
        ["acme-com.mail.protection.outlook.com"] => :microsoft365,
        ["contosotest-com.o-v1.mx.microsoft"] => :microsoft365,
        ["acme-com.mail.eo.outlook.com"] => :microsoft365,
        ["acme-de.mail.protection.outlook.de"] => :microsoft365,
        ["mx01.mail.icloud.com.", "mx02.mail.icloud.com."] => :icloud,
        ["mail.protonmail.ch", "mailsec.protonmail.ch"] => :proton,
        ["in1-smtp.messagingengine.com", "in2-smtp.messagingengine.com"] => :fastmail,
        ["eu1-smtp.messagingengine.com"] => :fastmail,
        ["us2-smtp.messagingengine.com"] => :fastmail,
        ["mx.zoho.com", "mx2.zoho.com", "mx3.zoho.com"] => :zoho,
        ["mx.yandex.net."] => :yandex,
        ["mx.acme.test"] => nil,
        ["google.com.acme.test"] => nil,
        ["mail.protection.outlook.com.acme.test"] => nil
      }.freeze

      def test_each_address_names_its_provider_and_opens_its_inbox
        ADDRESSES.each do |email, (key, href)|
          provider = Inboxes.find(email: email)

          assert_equal key, provider&.key, email
          assert_equal href, provider.href(email: email), email
        end
      end

      def test_each_documented_mail_server_names_its_provider
        MAIL_HOSTS.each do |hosts, key|
          found = Inboxes.by_mail_hosts(hosts)&.key
          key ? assert_equal(key, found, hosts.inspect) : assert_nil(found, hosts.inspect)
        end
      end

      def test_a_company_domain_hosted_by_google_opens_its_workspace_inbox
        assert_equal "https://mail.google.com/a/acme.com", Inboxes[:gmail].href(email: "jane@acme.com")
      end

      def test_a_company_domain_hosted_by_microsoft_opens_outlook_on_the_web
        assert_equal "https://outlook.office.com/", Inboxes[:microsoft365].href(email: "jane@acme.com")
      end

      def test_every_provider_has_a_key_a_name_an_https_inbox_and_its_sources
        assert_equal Inboxes::PROVIDERS.size, Inboxes::PROVIDERS.map(&:key).uniq.size

        Inboxes::PROVIDERS.each do |provider|
          assert_predicate provider.name, :present?, provider.key
          assert_match %r{\Ahttps://}, provider.inbox, provider.key.to_s
          assert_match %r{\Ahttps://}, provider.hosted_inbox, provider.key.to_s if provider.hosted_inbox

          refute_empty provider.sources, provider.key
          provider.sources.each { |source| assert_match %r{\Ahttps://}, source, provider.key.to_s }
          refute_empty provider.domains + provider.mail_hosts, provider.key
        end
      end

      def test_no_domain_belongs_to_two_providers_and_each_is_written_plainly
        domains = Inboxes::PROVIDERS.flat_map(&:domains)

        assert_equal domains.size, domains.uniq.size, domains.tally.select { |_, count| count > 1 }.keys.inspect
        domains.each { |domain| assert_match Inboxes::DOMAIN, domain }
      end

      def test_every_provider_named_is_found_in_the_table
        assert_empty ADDRESSES.values.map(&:first).uniq - Inboxes::PROVIDERS.map(&:key)
        tested = ADDRESSES.values.map(&:first) + MAIL_HOSTS.values.compact

        assert_empty Inboxes::PROVIDERS.map(&:key) - tested, "every provider has a row here"
      end

      def test_every_logo_named_is_in_poetry_simple_icons
        brands = File.expand_path("../../../../poetry-simple_icons/icons/brands.tsv", __dir__)
        skip "poetry-simple_icons is not beside this gem" unless File.exist?(brands)

        names = File.foreach(brands).map { |line| line.split("\t", 2).first }

        Inboxes::PROVIDERS.filter_map(&:icon).each { |icon| assert_includes names, icon.to_s }
      end
    end
  end
end
