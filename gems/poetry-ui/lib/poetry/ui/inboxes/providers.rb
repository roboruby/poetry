# frozen_string_literal: true

module Poetry
  module Ui
    module Inboxes
      # The providers, each entry from the provider's own help pages (its
      # sources:): the domains its addresses end in, the mail servers a
      # domain it hosts points at, and the address of its web inbox.
      # hosted_inbox: is the inbox for an address on a domain the provider
      # hosts for a company, with {domain} to fill; nil means inbox:.
      # Matched in this order.
      PROVIDERS = [
        Provider.new(
          key: :gmail, name: "Gmail", icon: :gmail,
          domains: %w[gmail.com googlemail.com],
          mail_hosts: ["smtp.google.com", "aspmx*.google.com"],
          inbox: "https://mail.google.com/", hosted_inbox: "https://mail.google.com/a/{domain}",
          sources: [
            "https://support.google.com/mail/answer/10313",
            "https://support.google.com/mail/answer/6593",
            "https://knowledge.workspace.google.com/admin/domains/set-up-mx-records-for-google-workspace",
            "https://knowledge.workspace.google.com/admin/support/troubleshooting/google-workspace-users-cant-sign-in-to-gmail-accounts"
          ]
        ),
        Provider.new(
          key: :outlook, name: "Outlook", icon: nil,
          domains: %w[outlook.com hotmail.com live.com msn.com outlook.de],
          mail_hosts: [],
          inbox: "https://outlook.live.com/", hosted_inbox: nil,
          sources: [
            "https://support.microsoft.com/en-us/outlook/getstarted/what-version-of-outlook-do-i-have",
            "https://support.microsoft.com/en-us/outlook/sender-support-in-outlook-com",
            "https://microsoft.com/en-us/microsoft-365/blog/2013/04/17/outlook-com-gets-two-step-verification-sign-in-by-alias-and-new-international-domains"
          ]
        ),
        Provider.new(
          key: :microsoft365, name: "Outlook", icon: nil,
          domains: [],
          mail_hosts: [
            "*.mail.protection.outlook.com",
            "*.mx.microsoft",
            "*.mail.eo.outlook.com",
            "*.mail.protection.outlook.de"
          ],
          inbox: "https://outlook.office.com/", hosted_inbox: nil,
          sources: [
            "https://support.microsoft.com/en-us/outlook/getstarted/what-version-of-outlook-do-i-have",
            "https://learn.microsoft.com/en-us/microsoft-365/enterprise/external-domain-name-system-records",
            "https://learn.microsoft.com/en-us/exchange/security-and-compliance/how-dane-secures-email"
          ]
        ),
        Provider.new(
          key: :yahoo, name: "Yahoo Mail", icon: nil,
          domains: %w[yahoo.com myyahoo.com yahoo.co.uk yahoo.fr ymail.com rocketmail.com],
          mail_hosts: [],
          inbox: "https://mail.yahoo.com/", hosted_inbox: nil,
          sources: [
            "https://help.yahoo.com/kb/SLN2153.html",
            "https://help.yahoo.com/kb/SLN3407.html",
            "https://help.yahoo.com/kb/SLN36721.html"
          ]
        ),
        Provider.new(
          key: :aol, name: "AOL Mail", icon: nil,
          domains: %w[aol.com verizon.net],
          mail_hosts: [],
          inbox: "https://mail.aol.com/", hosted_inbox: nil,
          sources: [
            "https://help.aol.com/articles/how-do-i-use-other-email-applications-to-send-and-receive-my-aol-mail",
            "https://www.verizon.com/support/residential/email"
          ]
        ),
        Provider.new(
          key: :icloud, name: "iCloud Mail", icon: :icloud,
          domains: %w[icloud.com me.com mac.com],
          mail_hosts: ["mx01.mail.icloud.com", "mx02.mail.icloud.com"],
          inbox: "https://www.icloud.com/mail", hosted_inbox: nil,
          sources: [
            "https://support.apple.com/en-us/118230",
            "https://support.apple.com/guide/icloud/search-filter-and-flag-email-mm6b1a12f9/icloud",
            "https://support.apple.com/102374",
            "https://support.apple.com/en-us/102540"
          ]
        ),
        Provider.new(
          key: :proton, name: "Proton Mail", icon: :protonmail,
          domains: %w[proton.me protonmail.com pm.me protonmail.ch],
          mail_hosts: ["mail.protonmail.ch", "mailsec.protonmail.ch"],
          inbox: "https://mail.proton.me/", hosted_inbox: nil,
          sources: [
            "https://proton.me/support/addresses-and-aliases",
            "https://proton.me/support/search",
            "https://proton.me/support/custom-domain-cloudflare"
          ]
        ),
        Provider.new(
          key: :fastmail, name: "Fastmail", icon: nil,
          domains: %w[fastmail.com fastmail.fm 123mail.org 150mail.com 150ml.com 16mail.com 2-mail.com 4email.net
                      50mail.com airpost.net aliencamel.com allmail.net cluemail.com elitemail.org
                      emailcorner.net emailengine.net emailengine.org emailgroups.net emailplus.org emailuser.net
                      eml.cc f-m.fm fast-email.com fast-mail.org fastem.com fastemailer.com fastest.cc
                      fastimap.com fastmail.ca fastmail.cn fastmail.com.au fastmail.im fastmail.in fastmail.jp
                      fastmail.mx fastmail.net fastmail.org fastmail.to fastmail.tw fastmailbox.net
                      fastmessaging.com fea.st fmailbox.com fmgirl.com fmguy.com foobox.com foobox.net ftml.net
                      hailmail.net imap-mail.com imap.cc imapmail.org immerbox.com immermail.com inoutbox.com
                      internet-e-mail.com internet-mail.org internetemails.net internetmailing.net jetemail.net
                      justemail.net letterboxes.org lifetimeaddress.com mail-central.com mail-page.com mailas.com
                      mailbolt.com mailc.net mailcan.com mailforce.net mailhaven.com mailingaddress.org
                      mailite.com mailmight.com mailnew.com mailsent.net mailservice.ms mailup.net mailworks.org
                      mailzone.com ml1.net mm.st myfastmail.com mymacmail.com nospammail.net onepost.net
                      ownmail.net penguinmail.com permanentmail.com petml.com pobox.com postinbox.com postpro.net
                      proinbox.com promessage.com realemail.net reallyfast.biz reallyfast.info rushpost.com
                      sent.as sent.at sent.com siemprebox.com siempremail.com speedpost.net speedymail.org
                      ssl-mail.com swift-mail.com the-fastest.net the-quickest.com theinternetemail.com
                      veribox.net veryfast.biz veryspeedy.net warpmail.net xsmail.com yepmail.net your-mail.com
                      fastmail.co.uk fastmail.de fastmail.es fastmail.fr fastmail.nl fastmail.se fastmail.uk
                      fmail.co.uk bestmail.us fastemail.us fastmail.us h-mail.us],
          mail_hosts: [
            "in1-smtp.messagingengine.com",
            "in2-smtp.messagingengine.com",
            "eu1-smtp.messagingengine.com",
            "eu2-smtp.messagingengine.com",
            "us1-smtp.messagingengine.com",
            "us2-smtp.messagingengine.com"
          ],
          inbox: "https://app.fastmail.com/", hosted_inbox: nil,
          sources: [
            "https://www.fastmail.com/help/articles/6239365719055",
            "https://www.fastmail.help/hc/en-us/articles/5587361919375-Migration-to-app-fastmail-com",
            "https://www.fastmail.help/hc/en-us/articles/1500000280261",
            "https://www.fastmail.help/hc/en-us/articles/16796454162063-Choosing-your-data-residency"
          ]
        ),
        Provider.new(
          key: :zoho, name: "Zoho Mail", icon: :zoho,
          domains: %w[zohomail.com],
          mail_hosts: ["mx.zoho.com", "mx2.zoho.com", "mx3.zoho.com"],
          inbox: "https://mail.zoho.com/", hosted_inbox: nil,
          sources: [
            "https://www.zoho.com/mail/help/login-to-zoho.html",
            "https://www.zoho.com/mail/help/adminconsole/configure-email-delivery.html"
          ]
        ),
        Provider.new(
          key: :hey, name: "HEY", icon: :hey,
          domains: %w[hey.com],
          mail_hosts: [],
          inbox: "https://app.hey.com/topics/everything", hosted_inbox: nil,
          sources: ["https://www.hey.com/faqs/", "https://help.hey.com/article/903-how-can-i-see-all-my-emails"]
        ),
        Provider.new(
          key: :gmx_com, name: "GMX", icon: :gmx,
          domains: %w[gmx.com gmx.us gmx.co.uk gmx.ca],
          mail_hosts: [],
          inbox: "https://www.gmx.com/", hosted_inbox: nil,
          sources: [
            "https://www.gmx.com/mail/alias-addresses/",
            "https://support.gmx.com/email/organizing-and-searching/search.html"
          ]
        ),
        Provider.new(
          key: :gmx_net, name: "GMX", icon: :gmx,
          domains: %w[gmx.net gmx.de mein.gmx],
          mail_hosts: [],
          inbox: "https://www.gmx.net/", hosted_inbox: nil,
          sources: [
            "https://www.gmx.net/mail/e-mail-adressen/",
            "https://hilfe.gmx.net/email/verwalten-und-suchen/suche.html"
          ]
        ),
        Provider.new(
          key: :mail_com, name: "mail.com", icon: nil,
          domains: %w[mail.com 2trom.com accountant.com acdcfan.com activist.com adexec.com africamail.com
                      alumni.com angelic.com archaeologist.com arcticmail.com artlover.com asia.com atheist.com
                      australiamail.com bartender.net berlin.com bikerider.com birdlover.com boardermail.com
                      brazilmail.com brew-master.com bsdmail.com californiamail.com catlover.com cheerful.com
                      chef.net chemist.com chinamail.com clubmember.org collector.org columnist.com comic.com
                      consultant.com contractor.net counsellor.com cutey.com cyber-wizard.com cyberdude.com
                      cybergal.com cyberservices.com dallasmail.com dbzmail.com diplomats.com disciples.com
                      discofan.com doglover.com doramail.com dr.com dublin.com dutchmail.com elvisfan.com
                      email.com engineer.com englandmail.com europe.com europemail.com execs.com financier.com
                      fireman.net galaxyhit.com gardener.com geologist.com germanymail.com graduate.org
                      graphic-designer.com greenmail.net hackermail.com hairdresser.net hilarious.com
                      hiphopfan.com iname.com innocent.com irelandmail.com israelmail.com italymail.com
                      keromail.com kissfans.com kittymail.com koreamail.com legislator.com linuxmail.org
                      lobbyist.com lovecat.com madonnafan.com marchmail.com metalfan.com mexicomail.com
                      minister.com moscowmail.com munich.com musician.org muslim.com myself.com ninfan.com
                      nonpartisan.com null.net nycmail.com optician.com orthodontist.net pediatrician.com
                      petlover.com photographer.net physicist.net polandmail.com politician.com post.com
                      priest.com programmer.net protestant.com publicist.com ravemail.com realtyagent.com
                      reborn.com reggaefan.com registerednurses.com reincarnate.com religious.com repairman.com
                      safrica.com saintly.com sanfranmail.com scotlandmail.com secretary.net socialworker.net
                      sociologist.com songwriter.net spainmail.com swedenmail.com swissmail.com teachers.org
                      techie.com technologist.com theplate.com therapist.net toke.com toothfairy.com
                      torontomail.com tvstar.com usa.com uymail.com webname.com],
          mail_hosts: [],
          inbox: "https://www.mail.com/", hosted_inbox: nil,
          sources: [
            "https://www.mail.com/mail/domains/",
            "https://support.mail.com/email/organizing-and-searching/search.html"
          ]
        ),
        Provider.new(
          key: :yandex, name: "Yandex Mail", icon: nil,
          domains: %w[yandex.com yandex.ru yandex.by yandex.kz ya.ru],
          mail_hosts: ["mx.yandex.net"],
          inbox: "https://mail.yandex.com/", hosted_inbox: nil,
          sources: [
            "https://yandex.com/support/yandex-360/customers/mail/en/web/preferences/about-sender/additional-addresses",
            "https://yandex.com/support/yandex-360/customers/mail/en/auth",
            "https://yandex.com/support/yandex-360/business/admin/en/domains/dns/mx"
          ]
        ),
        Provider.new(
          key: :tuta, name: "Tuta", icon: :tuta,
          domains: %w[tuta.com tutanota.com tutanota.de tutamail.com tuta.io keemail.me],
          mail_hosts: [],
          inbox: "https://app.tuta.com/", hosted_inbox: nil,
          sources: ["https://tuta.com/support/general", "https://tuta.com/support/howto"]
        ),
        Provider.new(
          key: :web_de, name: "WEB.DE", icon: nil,
          domains: %w[web.de email.de],
          mail_hosts: [],
          inbox: "https://web.de/", hosted_inbox: nil,
          sources: [
            "https://web.de/email/neue-email-adresse/",
            "https://hilfe.web.de/email/einstellungen/absenderadressen.html",
            "https://hilfe.web.de/email/emails-nicht-finden.html"
          ]
        )
      ].freeze
    end
  end
end
