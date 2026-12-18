# poetry blocks - vetted composed screens

Blocks are the DEFAULT starting point for a screen, not a
fallback: the MCP `compose` tool routes a brief to the right one
automatically (call it first); this file lists the same catalog,
one line a block, and `references/blocks/<name>.md` holds a block
with its full source. `bin/rails g poetry:block <name>` copies one
into app/views/blocks/ as source the app owns. Blocks carry the
composed patterns - containment, status color-coding, page
furniture, realistic content - so a screen starts composed, not
blank. The sample content is meant to be replaced.

- action-bar: Action bar - Bulk actions over a selectable table: a selection-driven floating bar with the live count, the actions, and clear - shown while rows are selected, Escape clears, focus never steals. [composes: button, data_table, icon]
- app-shell: App shell - The frame every screen composes into: an icon-collapsible sidebar with grouped nav, badges and a user footer, plus a topbar with breadcrumb that answers the collapsed state, and a stat-card content grid. [composes: avatar, breadcrumb, button, card, icon, separator, sidebar]
- chat: Chat - A conversation with an assistant: a titled panel, a transcript that follows the newest message (the person's bubbles, the assistant's steps and typeset replies), a welcome with suggested prompts while the transcript is empty, and a composer whose Send the server turns into Stop while a reply runs. [composes: bubble, button, composer, icon, markdown, message, message_scroller, trace, typeset]
- dashboard: Dashboard - An overview screen's content: a header with its period and export, a row of boxed headline numbers each with its change, a records table with owner, status, progress and due date, and a recent-activity feed with the person behind each event. [composes: avatar, badge, button, card, icon, link, progress, sparkline, stat, table]
- data-index: Data index - A contained records screen: title bar with primary action, search-and-filter toolbar, status-badged table with a totals footer, and a result count paired with pagination. [composes: badge, button, button_group, icon, input_group, label, native_select, pagination, table]
- destructive-panel: Destructive panel - A guarded destructive action: heading and consequences in plain language, a severity-tinted alert with the blast radius, and a cancel/confirm action pair. [composes: alert, alert_dialog, button, icon]
- page-header: Page header - The furniture a screen opens with: breadcrumb trail, page title with supporting description, and a right-aligned action group over a grounding rule. [composes: breadcrumb, button, icon, separator]
- pricing: Pricing - A public pricing section: a headline, three plans with monthly prices and feature lists (the recommended one on the inverted primary surface), an enterprise contact band, and billing questions with the first answer open. [composes: accordion, badge, button, card, icon]
- section-card: Section card - A contained content section: header row with title, supporting description and a status badge, body copy with a feature list, and a footer pairing meta text with a call-to-action. [composes: badge, card, icon, link]
- stepper: Stepper - A multi-step flow header: numbered step indicators with connectors and completed/current/upcoming states over the current step's panel with back/continue actions. [composes: button, card, icon]
- top-nav: Top nav - A site navigation bar: brand mark, a products dropdown of rich title-and-description links, direct destinations, and the log-in / sign-up action pair. [composes: button, icon, link, navigation_menu]
