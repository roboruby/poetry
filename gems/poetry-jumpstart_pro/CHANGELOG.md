# Changelog

All notable changes to this project are documented here. The format follows
[Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and the project
adheres to [Semantic Versioning](https://semver.org/).

## [0.2.1] - 2026-12-31

### Fixed

- On the billing page the View link of an invoice and of a receipt ends where its word does. Its hidden words ("Invoice", "Receipt") stood straight against it, and the line break after them became an item of the link's flex row, which draws nothing and takes a gap: the link and its focus ring were 4px wider than what they hold. A screen reader hears the same words. An app that installed the views takes the change by running the generator again.
- The installed screens read right to left: the amounts and actions of the accounts, API token and invoice tables stand at the end of their column, the rule beside the billing details at the start of the quote, and the unread dot at the end of its bell. They named the left and the right. Left to right nothing moves; run the installer again to take the new views.
- Arrows that point onward or back turn where text runs right to left: "Read the updates", "About us", "View pricing" and "Read the Docs" on the public pages, the way back from an announcement, and the button under the backup codes. They pointed right (or left) whichever way the page was read. Run the installer again to take the new views.

## [0.2.0] - 2026-12-15

### Changed

- The installed `app/helpers/poetry_jumpstart_pro_helper.rb` passes `poetry_pagination` one argument per line, within RuboCop's argument alignment, so a host's lint stays clean after the install.
- The README links the gem's documentation page.

## [0.1.13] - 2026-10-13

### Changed

- Version bump with the family; no changes in this gem.

## [0.1.12] - 2026-10-07

### Added

- First release. `bin/rails g poetry_jumpstart_pro:install` re-skins a Jumpstart Pro app on Rails 8 authentication with Poetry: seventy-nine view recreations in thirteen categories (auth, shell, accounts, users, api_tokens, notifications, announcements, checkouts, public, dashboard, errors, billing, madmin) install as `app/views` overrides, which Rails resolves ahead of the Jumpstart engine's originals. The checkout processor forms, the Braintree and PayPal payment method forms, the agreement content partials and the mention list stay Jumpstart's.
- The generator runs `poetry:install` when the app has no Poetry yet; reconciles Jumpstart's stylesheets with Poetry's (the forms plugin's class strategy, the primary and background tokens, the bare `a`, `ul` and `ol` rules, and heading, `code` and `kbd` rules that skip Poetry's components); installs `app/helpers/poetry_jumpstart_pro_helper.rb`, the pagination and toast adapters; adds the app stylesheet to Madmin; and updates the selectors in Jumpstart's own sign in, two-factor and pagination tests.
- Jumpstart's untouched development-boot copies of its default views are replaced without a prompt, and an edited copy prompts like any generator conflict. Every step is idempotent, so a re-run after an upgrade is safe.
- Options: `--theme`, `--skip-poetry-install`, `--skip-stylesheets` and `--skip-tests`, beside the usual generator flags.
