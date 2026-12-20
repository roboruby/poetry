# inbox_link - poetry foundations components

Contracts generated from the registry. `RULE` lines are constraints,
not suggestions. Options are keywords; content is the block.

## inbox_link (`poetry_inbox_link`)

A link to the inbox an email just went to, with a line naming its sender.

Class: Poetry::Ui::InboxLink::Component - BEM block `poetry-ui-inbox_link`.
- `variant:` (symbol) - one of button|inline, default "button", required - :button is a full-width button for a card; :inline is a link for a banner or a sentence.
- `email:` (string) - required - The address the email went to; its domain names the provider.
- `fallback:` (string) - The line shown when no inbox can be named; defaults to one that names the sender.
- `from:` (string) - The address the email was sent from, named under the link; "Acme <hello@acme.com>" reads as hello@acme.com.
- `label:` (string) - The link's text; defaults to "Open" and the provider's name.
- `provider:` (symbol) - one of auto|gmail|outlook|microsoft365|yahoo|aol|icloud|proton|fastmail|zoho|hey|gmx_com|gmx_net|mail_com|yandex|tuta|web_de - nil names the provider from the address; :auto also reads the domain's mail servers; a provider's key (:gmail, :outlook) names that one.
- PART `inbox-link` - The root - data-provider names the provider found, and is absent when none was | states: data-variant=button|inline (always - the resolved variant); data-provider=gmail|outlook|microsoft365|yahoo|aol|icloud|proton|fastmail|zoho|hey|gmx_com|gmx_net|mail_com|yandex|tuta|web_de (when a provider was named - its key)
- PART `inbox-link-hint` - The line under the link naming the sender - renders when from: is given
- PART `inbox-link-fallback` - The plain line rendered when no inbox can be named, before the sender's address to copy
- RULE: Put poetry_inbox_link on every page that says "check your email": after sign-up, a password reset, an email confirmation or a sign-in link (the notice pages Rails' authentication generator and Devise render).
- RULE: email: is the address the message went to; from: is the address it was sent from, named in the line under the link so the message can be found (pass the mailer's own, such as ApplicationMailer.default[:from]).
- RULE: The link opens the provider's inbox, never a search: no provider documents a search address.
- RULE: provider: :auto also reads the domain's mail servers (one DNS lookup, cached), so a company address hosted by Google or Microsoft gets a link; leave it out to decide from the address alone.
- RULE: Where no inbox can be named it renders a plain line and the sender's address to copy: keep it on the page rather than hiding the step.
- RULE: The link opens a new tab and says so to assistive technology; never add target or rel by hand.
