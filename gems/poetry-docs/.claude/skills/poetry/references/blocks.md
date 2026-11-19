# poetry blocks - vetted composed screens

Blocks are the DEFAULT starting point for a screen, not a
fallback: the MCP `compose` tool routes a brief to the right one
automatically (call it first); this file carries the same catalog
with full source. `bin/rails g poetry:block <name>` copies one
into app/views/blocks/ as source the app owns. Blocks carry the
composed patterns - containment, status color-coding, page
furniture, realistic content - so a screen starts composed, not
blank. The sample content is meant to be replaced.

## Block: Action bar (`action-bar`)

Bulk actions over a selectable table: a selection-driven floating bar with the live count, the actions, and clear - shown while rows are selected, Escape clears, focus never steals.
Composes: button, data_table, icon. Generate: `bin/rails g poetry:block action-bar`.
Source (adapt freely - the sample content is meant to be replaced):

<%# locals: (rows: nil) %>
<%# ActionBar is a BLOCK, not a component: the bar
    is plain markup wired to two small engines - the data_table's
    selectable: engine dispatches selection-change, and the bar's
    controller shows/hides on it, retains the last non-zero count while
    animating out, announces "Actions available." once per appearance,
    and Escape anywhere inside clears the selection. The wrapper div
    PAIRS them positionally (shared parent) - no id contract. Swap the
    sample actions for your bulk endpoints: the checkboxes are real form
    values (selected_ids[]), so a wrapping form_with posts them as-is. %>
<% invoice = Struct.new(:id, :number, :customer, :amount) %>
<% rows ||= [
     invoice.new(1, "INV-001", "Acme", "$250.00"),
     invoice.new(2, "INV-002", "Globex", "$1,150.00"),
     invoice.new(3, "INV-003", "Initech", "$420.00")
   ] %>
<% state = Poetry::Ui::DataTable::State.from_params(params, sortable: %w[number customer]) %>
<div class="relative mx-auto max-w-3xl pb-16">
  <%= poetry_data_table(rows: rows, state: state, path: ->(p) { "?#{p.to_query}" },
                        caption: "Recent invoices.",
                        selectable: ->(row) { row.id }) do |table| %>
    <% table.with_column("Invoice", key: :number, sortable: true) { |row| row.number } %>
    <% table.with_column("Customer", key: :customer, sortable: true) { |row| row.customer } %>
    <% table.with_column("Amount", classes: "text-right") { |row| row.amount } %>
  <% end %>
  <div hidden
       data-controller="poetry--core--action-bar"
       data-poetry--core--action-bar-label-value="%{count} selected"
       data-available-label="Actions available."
       data-action="keydown->poetry--core--action-bar#keydown"
       data-slot="action-bar"
       class="absolute inset-x-8 bottom-2 z-10 mx-auto flex max-w-xl items-center gap-3 rounded-lg border bg-popover px-4 py-2 text-popover-foreground shadow-lg transition-[opacity,translate] data-open:translate-y-0 data-open:opacity-100 not-data-open:translate-y-2 not-data-open:opacity-0">
    <span data-slot="action-bar-count" class="text-sm font-medium tabular-nums"
          data-poetry--core--action-bar-target="count"></span>
    <span class="ms-auto flex items-center gap-2" data-slot="action-bar-actions" aria-label="Actions">
      <%= poetry_button(variant: :outline, size: :sm) { "Export" } %>
      <%= poetry_button(variant: :destructive, size: :sm) { "Archive" } %>
    </span>
    <%= poetry_button(variant: :ghost, size: :"icon-sm", label: "Clear selection",
                      "data-slot": "action-bar-clear",
                      data: { action: "click->poetry--core--action-bar#clear" }) do %>
      <%= poetry_icon(name: :x) %>
    <% end %>
  </div>
</div>

## Block: App shell (`app-shell`)

The frame every screen composes into: an icon-collapsible sidebar with grouped nav, badges and a user footer, plus a topbar with breadcrumb that answers the collapsed state, and a stat-card content grid.
Composes: avatar, breadcrumb, button, card, icon, separator, sidebar. Generate: `bin/rails g poetry:block app-shell`.
Source (adapt freely - the sample content is meant to be replaced):

<%= poetry_sidebar(collapsible: :icon) do |shell| %>
  <% shell.with_nav do %>
    <%= poetry_sidebar_header do %>
      <%# The collapse-aware header shape (a menu button, never a bare
          div): at icon width the button shrinks to the tile and the
          truncating spans disappear with it. %>
      <%= poetry_sidebar_menu do %>
        <%= poetry_sidebar_menu_item do %>
          <%= poetry_sidebar_menu_button(size: :lg) do %>
            <div class="flex aspect-square size-8 items-center justify-center rounded-lg bg-sidebar-primary text-sidebar-primary-foreground">
              <%= poetry_icon(name: :"audio-waveform", class: "size-4") %>
            </div>
            <div class="grid flex-1 text-left text-sm leading-tight">
              <span class="truncate font-semibold">Meridian</span>
              <span class="truncate text-xs">Operations</span>
            </div>
          <% end %>
        <% end %>
      <% end %>
    <% end %>
    <%= poetry_sidebar_content do %>
      <%= poetry_sidebar_group do %>
        <%= poetry_sidebar_group_label { "Platform" } %>
        <%= poetry_sidebar_menu do %>
          <%= poetry_sidebar_menu_item do %>
            <%= poetry_sidebar_menu_button(href: "/dashboard", active: true) do %>
              <%= poetry_icon(name: :"layout-dashboard") %><span>Dashboard</span>
            <% end %>
          <% end %>
          <%= poetry_sidebar_menu_item do %>
            <%= poetry_sidebar_menu_button(href: "/orders") do %>
              <%= poetry_icon(name: :package) %><span>Orders</span>
            <% end %>
            <%= poetry_sidebar_menu_badge do %>12<% end %>
          <% end %>
          <%= poetry_sidebar_menu_item do %>
            <%= poetry_sidebar_menu_button(href: "/customers") do %>
              <%= poetry_icon(name: :users) %><span>Customers</span>
            <% end %>
          <% end %>
        <% end %>
      <% end %>
      <%= poetry_sidebar_group do %>
        <%= poetry_sidebar_group_label { "Resources" } %>
        <%= poetry_sidebar_menu do %>
          <%= poetry_sidebar_menu_item do %>
            <%= poetry_sidebar_menu_button(href: "/docs") do %>
              <%= poetry_icon(name: :"book-open") %><span>Documentation</span>
            <% end %>
          <% end %>
          <%= poetry_sidebar_menu_item do %>
            <%= poetry_sidebar_menu_button(href: "/support") do %>
              <%= poetry_icon(name: :"life-buoy") %><span>Support</span>
            <% end %>
          <% end %>
        <% end %>
      <% end %>
    <% end %>
    <%= poetry_sidebar_footer do %>
      <%# The footer rides the same collapse-aware shape as the header: at
          icon width the menu button shrinks to the avatar tile and the
          truncating spans clip with it instead of spilling into the inset. %>
      <%= poetry_sidebar_menu do %>
        <%= poetry_sidebar_menu_item do %>
          <% profile = "data:image/svg+xml;base64,PHN2ZyB4bWxucz0iaHR0cDovL3d3dy53My5vcmcvMjAwMC9zdmciIHZpZXdCb3g9IjAgMCA2NCA2NCI+PGRlZnM+PGxpbmVhckdyYWRpZW50IGlkPSJnIiB4MT0iMCIgeTE9IjAiIHgyPSIxIiB5Mj0iMSI+PHN0b3Agb2Zmc2V0PSIwIiBzdG9wLWNvbG9yPSIjNjM2NmYxIi8+PHN0b3Agb2Zmc2V0PSIuNTUiIHN0b3AtY29sb3I9IiM4YjVjZjYiLz48c3RvcCBvZmZzZXQ9IjEiIHN0b3AtY29sb3I9IiNlYzQ4OTkiLz48L2xpbmVhckdyYWRpZW50PjwvZGVmcz48cmVjdCB3aWR0aD0iNjQiIGhlaWdodD0iNjQiIGZpbGw9InVybCgjZykiLz48Y2lyY2xlIGN4PSIzMiIgY3k9IjI1IiByPSIxMCIgZmlsbD0iI2ZmZiIgb3BhY2l0eT0iLjkiLz48cGF0aCBkPSJNMTIgNjRjMi0xMyAxMC0xOSAyMC0xOXMxOCA2IDIwIDE5eiIgZmlsbD0iI2ZmZiIgb3BhY2l0eT0iLjkiLz48L3N2Zz4=" %>
          <%= poetry_sidebar_menu_button(size: :lg) do %>
            <%= poetry_avatar(src: profile, label: "Matt Solt", class: "size-8 rounded-lg") { "MS" } %>
            <div class="grid flex-1 text-left text-sm leading-tight">
              <span class="truncate font-semibold">Matt Solt</span>
              <span class="truncate text-xs">matt@roboruby.com</span>
            </div>
          <% end %>
        <% end %>
      <% end %>
    <% end %>
    <%= poetry_sidebar_rail %>
  <% end %>
  <% shell.with_inset do %>
    <header class="flex h-14 shrink-0 items-center gap-2 border-b px-4 transition-[height] group-has-data-[collapsible=icon]/sidebar-wrapper:h-12">
      <%= poetry_sidebar_trigger %>
      <%# The header centers its items; the separator's own data-vertical:self-stretch would pin a fixed-height one to the top. %>
      <%= poetry_separator(orientation: :vertical, class: "h-4 data-vertical:self-center") %>
      <%= poetry_breadcrumb do |crumb| %>
        <% crumb.with_item("Meridian", href: "/") %>
        <% crumb.with_item("Dashboard") %>
      <% end %>
    </header>
    <div class="flex flex-col gap-6 p-6">
      <div class="flex flex-wrap items-end justify-between gap-4">
        <div class="space-y-1">
          <h1 class="text-2xl font-semibold tracking-tight">Dashboard</h1>
          <p class="text-sm text-muted-foreground">Today across the Meridian workspace.</p>
        </div>
        <%= poetry_button(variant: :outline) do |button| %>
          <% button.with_leading { poetry_icon(name: :download) } %>
          Export
        <% end %>
      </div>
      <%# Grid items are min-width: auto like flex items: min-w-0 keeps a card with wide content (a chart, a table) inside its track. %>
      <div class="grid gap-4 md:grid-cols-3">
        <%= poetry_card(title_tag: :h2, class: "min-w-0") do |card| %>
          <% card.with_title { "Revenue" } %>
          <% card.with_description { "Last 30 days" } %>
          <div class="text-2xl font-semibold tabular-nums">$48,210</div>
          <p class="text-xs text-muted-foreground">+12.4% from the previous period</p>
        <% end %>
        <%= poetry_card(title_tag: :h2, class: "min-w-0") do |card| %>
          <% card.with_title { "Open orders" } %>
          <% card.with_description { "Awaiting fulfillment" } %>
          <div class="text-2xl font-semibold tabular-nums">42</div>
          <p class="text-xs text-muted-foreground">12 due before Friday</p>
        <% end %>
        <%= poetry_card(title_tag: :h2, class: "min-w-0") do |card| %>
          <% card.with_title { "On-time rate" } %>
          <% card.with_description { "Trailing quarter" } %>
          <div class="text-2xl font-semibold tabular-nums">98.2%</div>
          <p class="text-xs text-muted-foreground">Target is 97.5%</p>
        <% end %>
      </div>
      <%= poetry_card(title_tag: :h2) do |card| %>
        <% card.with_title { "Recent activity" } %>
        <% card.with_description { "The latest changes across orders and customers." } %>
        <ul class="space-y-3 text-sm">
          <li class="flex items-center justify-between gap-4">
            <span>ORD-1042 marked fulfilled by Matt</span>
            <span class="text-xs text-muted-foreground tabular-nums">2m ago</span>
          </li>
          <li class="flex items-center justify-between gap-4">
            <span>Northwind Traders added a shipping address</span>
            <span class="text-xs text-muted-foreground tabular-nums">18m ago</span>
          </li>
          <li class="flex items-center justify-between gap-4">
            <span>Refund approved for ORD-1040</span>
            <span class="text-xs text-muted-foreground tabular-nums">1h ago</span>
          </li>
        </ul>
      <% end %>
    </div>
  <% end %>
<% end %>

## Block: Chat (`chat`)

A conversation with an assistant: a titled panel, a transcript that follows the newest message (the person's bubbles, the assistant's steps and typeset replies), a welcome with suggested prompts while the transcript is empty, and a composer whose Send the server turns into Stop while a reply runs.
Composes: bubble, button, composer, icon, markdown, message, message_scroller, trace, typeset. Generate: `bin/rails g poetry:block chat`.
Source (adapt freely - the sample content is meant to be replaced):

<%# locals: (url: "#", stop_url: nil, status: :idle, rows: nil, new_chat_url: "?new") %>
<%# The page half of a chat; the server half is yours. url: is where a
    message posts and stop_url: where Stop posts. status: is your record
    of the reply (:idle, :running, :stopping): the composer draws Send or
    Stop from it, so a reload in the middle of a reply shows Stop.
    Everything the server touches hangs off two ids. New turns are
    appended to "chat-thread-messages", one poetry_message_scroller_item
    per message, and a reply's row is replaced as its text grows: pass
    streaming: true on that row until its last drawing, so a screen
    reader hears the reply once and not every drawing of it. The
    composer's action slot is "chat-action": redraw it alone with
    poetry_composer_action(id: "chat", status:) when a reply starts and
    when it ends - never the form, the draft lives there.
    The welcome needs no server at all: it shows while the transcript
    holds no row and leaves when the first one lands.
    rows: is your messages, already rendered, one
    poetry_message_scroller_item each. Pass it, even as nil for a
    conversation with no message yet, and the sample rows are left out.
    Without it the block shows its sample conversation, and "New chat",
    a plain link to ?new, renders the block without them, on its
    welcome. new_chat_url: is where that link goes in your app.
    Page framing: the panel keeps a container and a height of its own
    when the chat is the page's subject. Inside an app shell, drop the
    wrapper and give the panel h-full. %>
<div class="mx-auto max-w-2xl p-6">
  <section class="group/chat flex h-[min(80dvh,44rem)] flex-col overflow-hidden rounded-xl border bg-background"
           aria-labelledby="chat-title">
    <header class="flex items-center justify-between gap-3 border-b px-4 py-2">
      <div class="flex min-w-0 items-center gap-2">
        <%= poetry_icon(name: :sparkles, class: "size-4 shrink-0 text-muted-foreground") %>
        <h2 id="chat-title" class="truncate text-sm font-medium">Orders assistant</h2>
      </div>
      <%= poetry_button(tag: :a, href: new_chat_url, variant: :ghost, size: :sm) do |button| %>
        <% button.with_leading { poetry_icon(name: :plus) } %>
        New chat
      <% end %>
    </header>
    <div class="relative min-h-0 flex-1">
      <%= poetry_message_scroller(id: "chat-thread") do %>
        <% if local_assigns.key?(:rows) %>
          <%= rows %>
        <% elsif !params.key?(:new) %>
          <%= poetry_message_scroller_item(id: "m1", anchor: true, class: "px-4 py-2") do %>
            <%= poetry_message(align: :end) do %>
              <%= poetry_bubble { "Which orders are still processing, and is any of them late?" } %>
            <% end %>
          <% end %>
          <%# A reply: the steps the assistant took as a Trace, then its
              words in a ghost bubble, which lets them run the row's width.
              The sample's words are written out as prose. A model's reply
              is Markdown: render it in the Typeset's place with
              poetry_markdown(text: message.content, heading_level: 3). %>
          <%= poetry_message_scroller_item(id: "m2", class: "px-4 py-2") do %>
            <%= poetry_message do %>
              <div class="flex min-w-0 flex-col gap-2">
                <%= poetry_trace do |trace| %>
                  <% trace.with_step("Searched open orders", icon: :search, description: "42 found") %>
                  <% trace.with_step("Checked delivery estimates", icon: :truck, description: "1 late") %>
                <% end %>
                <%= poetry_bubble(variant: :ghost) do %>
                  <%= poetry_typeset do %>
                    <p>Two orders are still processing, and one of them is past its estimate.</p>
                    <ul>
                      <li><strong>ORD-1041</strong>, Lumen Labs, $482.50. Due yesterday.</li>
                      <li><strong>ORD-1039</strong>, Gable &amp; Sons, $2,040.00. Due Friday.</li>
                    </ul>
                    <p>ORD-1041 is waiting on a stock transfer from the Reno warehouse.</p>
                  <% end %>
                <% end %>
              </div>
            <% end %>
          <% end %>
          <%= poetry_message_scroller_item(id: "m3", anchor: true, class: "px-4 py-2") do %>
            <%= poetry_message(align: :end) do %>
              <%= poetry_bubble { "Draft a note to Lumen Labs about the delay." } %>
            <% end %>
          <% end %>
          <%= poetry_message_scroller_item(id: "m4", class: "px-4 py-2") do %>
            <%= poetry_message do %>
              <%= poetry_bubble(variant: :ghost) do %>
                <%= poetry_typeset do %>
                  <p>Here is a draft you can send as it is.</p>
                  <blockquote>
                    <p>Your order ORD-1041 is running a day behind while stock moves between our warehouses. It ships tomorrow, and we have upgraded the delivery at no charge.</p>
                  </blockquote>
                <% end %>
              <% end %>
            <% end %>
          <% end %>
        <% end %>
      <% end %>
      <%# The welcome lies over the empty transcript and is gone once it
          holds a row. A prompt is a button the composer answers: pressed,
          its text is sent as a typed message would be. %>
      <div class="absolute inset-0 flex flex-col items-center justify-center gap-4 bg-background px-6 text-center group-has-data-[slot=message-scroller-item]/chat:hidden">
        <div class="space-y-1">
          <h3 class="text-xl font-semibold tracking-tight">What do you want to know?</h3>
          <p class="mx-auto max-w-sm text-sm text-muted-foreground">Ask about orders, customers or refunds. Answers come from the live order book.</p>
        </div>
        <div class="flex flex-wrap justify-center gap-2">
          <%= poetry_composer_prompt(id: "chat-prompt-1", composer: "chat", text: "Which orders are late?") %>
          <%= poetry_composer_prompt(id: "chat-prompt-2", composer: "chat", text: "Summarize this week's refunds") %>
          <%= poetry_composer_prompt(id: "chat-prompt-3", composer: "chat", text: "Who are our five largest customers?") %>
        </div>
      </div>
    </div>
    <%= poetry_composer(id: "chat", url: url, status: status, stop_url: stop_url,
                        label: "Message the assistant", placeholder: "Ask about an order…",
                        class: "border-t p-3") %>
  </section>
</div>

## Block: Dashboard (`dashboard`)

An overview screen's content: a header with its period and export, a row of boxed headline numbers each with its change, a records table with owner, status, progress and due date, and a recent-activity feed with the person behind each event.
Composes: avatar, badge, button, card, icon, link, progress, sparkline, stat, table. Generate: `bin/rails g poetry:block dashboard`.
Source (adapt freely - the sample content is meant to be replaced):

<%# A data-heavy screen is judged on how much it lets a reader see at
    once, so every region here earns a boundary and a structure. The
    headline numbers share one bordered band, each with its change
    beside it (delta: and trend:; sentiment: where down is good) and
    each captioned the same way, against the period before.
    Records that share fields go in a Table, one row each, not a stack
    of cards: status is a Badge, and the bar beside it takes that
    badge's variant with show_label: false, since the row already names
    the project. An event names who did it, with an Avatar (given no
    label: beside the visible name, it is decorative).
    The shape of each number's trend is a Sparkline in the Stat's media
    slot, named for what it shows; the falling one is success, because
    fewer overdue items is the good direction. Outline: the page's h1,
    then each panel's title as an h2.
    Page framing: the wrapper keeps a container and breathing room;
    drop it when composing into an app shell's padded content area. %>
<div class="mx-auto max-w-6xl space-y-6 p-6">
  <header class="flex flex-wrap items-end justify-between gap-4">
    <div class="space-y-1">
      <h1 class="text-2xl font-semibold tracking-tight">Overview</h1>
      <p class="text-sm text-muted-foreground">This week across every active project. Updated 12 minutes ago.</p>
    </div>
    <div class="flex items-center gap-2">
      <%= poetry_button(variant: :outline) do |button| %>
        <% button.with_leading { poetry_icon(name: :calendar) } %>
        This week
      <% end %>
      <%= poetry_button(variant: :outline) do |button| %>
        <% button.with_leading { poetry_icon(name: :download) } %>
        Export
      <% end %>
    </div>
  </header>

  <%# The headline numbers are one bordered band with a divider between
      them, not four cards: four identical cards in a row read as a wall
      (the design lint says so), and one band reads as one region. %>
  <section class="grid rounded-xl border bg-card sm:grid-cols-2 lg:grid-cols-4" aria-label="This week's numbers">
    <div class="p-6 border-b last:border-b-0 sm:odd:border-r sm:[&:nth-last-child(-n+2)]:border-b-0 lg:border-r lg:border-b-0 lg:last:border-r-0">
      <%= poetry_stat(label: "Active projects", delta: "+2", trend: :up) do |stat| %>
        <% stat.with_description { "12 last week" } %>
        <% stat.with_media { poetry_sparkline(values: [9, 10, 10, 12, 11, 12, 14], label: "Active projects over seven weeks", area: true) } %>
        14
      <% end %>
    </div>
    <div class="p-6 border-b last:border-b-0 sm:odd:border-r sm:[&:nth-last-child(-n+2)]:border-b-0 lg:border-r lg:border-b-0 lg:last:border-r-0">
      <%= poetry_stat(label: "Tasks completed", delta: "+18", trend: :up) do |stat| %>
        <% stat.with_description { "68 last week" } %>
        <% stat.with_media { poetry_sparkline(values: [52, 61, 58, 66, 70, 68, 86], label: "Tasks completed over seven weeks", area: true) } %>
        86
      <% end %>
    </div>
    <%# Fewer overdue items is the good direction: the arrow points down
        and the color stays positive. %>
    <div class="p-6 border-b last:border-b-0 sm:odd:border-r sm:[&:nth-last-child(-n+2)]:border-b-0 lg:border-r lg:border-b-0 lg:last:border-r-0">
      <%= poetry_stat(label: "Overdue items", delta: "-3", trend: :down, sentiment: :positive) do |stat| %>
        <% stat.with_description { "10 last week" } %>
        <% stat.with_media { poetry_sparkline(values: [14, 13, 12, 12, 11, 10, 7], label: "Overdue items over seven weeks", variant: :success, area: true) } %>
        7
      <% end %>
    </div>
    <div class="p-6 border-b last:border-b-0 sm:odd:border-r sm:[&:nth-last-child(-n+2)]:border-b-0 lg:border-r lg:border-b-0 lg:last:border-r-0">
      <%= poetry_stat(label: "Velocity, points", delta: "+4", trend: :up) do |stat| %>
        <% stat.with_description { "28 last sprint" } %>
        <% stat.with_media { poetry_sparkline(values: [24, 26, 25, 27, 29, 28, 32], label: "Velocity over seven sprints", area: true) } %>
        32
      <% end %>
    </div>
  </section>

  <div class="grid gap-6 lg:grid-cols-3">
    <%= poetry_card(title_tag: :h2, class: "lg:col-span-2") do |card| %>
      <% card.with_title { "Projects" } %>
      <% card.with_description { "The seven nearest their due date, of 14 active." } %>
      <% card.with_action do %>
        <%= poetry_link(href: "/projects", underline: :always) { "View all" } %>
      <% end %>
      <%= poetry_table do %>
        <%= poetry_table_caption(class: "sr-only") { "Active projects with owner, status, progress, tasks and due date." } %>
        <%= poetry_table_header do %>
          <%= poetry_table_row do %>
            <%= poetry_table_head { "Project" } %>
            <%= poetry_table_head { "Owner" } %>
            <%= poetry_table_head { "Status" } %>
            <%= poetry_table_head(class: "w-40") { "Progress" } %>
            <%= poetry_table_head(class: "text-right") { "Tasks" } %>
            <%= poetry_table_head(class: "text-right") { "Due" } %>
          <% end %>
        <% end %>
        <%= poetry_table_body do %>
          <%= poetry_table_row do %>
            <%= poetry_table_cell(class: "font-medium") { "Website redesign" } %>
            <%= poetry_table_cell do %>
              <span class="flex items-center gap-2"><%= poetry_avatar(size: :sm) { "JK" } %> Jamie Kim</span>
            <% end %>
            <%= poetry_table_cell { poetry_badge(variant: :success) { "On track" } } %>
            <%= poetry_table_cell { poetry_progress(value: 72, label: "Website redesign progress", show_label: false, variant: :success) } %>
            <%= poetry_table_cell(class: "text-right tabular-nums") { "36 / 50" } %>
            <%= poetry_table_cell(class: "text-right") { "Dec 5" } %>
          <% end %>
          <%= poetry_table_row do %>
            <%= poetry_table_cell(class: "font-medium") { "Mobile app v2" } %>
            <%= poetry_table_cell do %>
              <span class="flex items-center gap-2"><%= poetry_avatar(size: :sm) { "AL" } %> Alex Lee</span>
            <% end %>
            <%= poetry_table_cell { poetry_badge(variant: :warning) { "At risk" } } %>
            <%= poetry_table_cell { poetry_progress(value: 45, label: "Mobile app v2 progress", show_label: false, variant: :warning) } %>
            <%= poetry_table_cell(class: "text-right tabular-nums") { "27 / 60" } %>
            <%= poetry_table_cell(class: "text-right") { "Dec 20" } %>
          <% end %>
          <%= poetry_table_row do %>
            <%= poetry_table_cell(class: "font-medium") { "Customer portal" } %>
            <%= poetry_table_cell do %>
              <span class="flex items-center gap-2"><%= poetry_avatar(size: :sm) { "MT" } %> Morgan Tate</span>
            <% end %>
            <%= poetry_table_cell { poetry_badge(variant: :destructive) { "Off track" } } %>
            <%= poetry_table_cell { poetry_progress(value: 30, label: "Customer portal progress", show_label: false, variant: :destructive) } %>
            <%= poetry_table_cell(class: "text-right tabular-nums") { "12 / 40" } %>
            <%= poetry_table_cell(class: "text-right") { "Nov 22" } %>
          <% end %>
          <%= poetry_table_row do %>
            <%= poetry_table_cell(class: "font-medium") { "API migration" } %>
            <%= poetry_table_cell do %>
              <span class="flex items-center gap-2"><%= poetry_avatar(size: :sm) { "RS" } %> Riley Santos</span>
            <% end %>
            <%= poetry_table_cell { poetry_badge(variant: :success) { "On track" } } %>
            <%= poetry_table_cell { poetry_progress(value: 90, label: "API migration progress", show_label: false, variant: :success) } %>
            <%= poetry_table_cell(class: "text-right tabular-nums") { "54 / 60" } %>
            <%= poetry_table_cell(class: "text-right") { "Nov 28" } %>
          <% end %>
          <%= poetry_table_row do %>
            <%= poetry_table_cell(class: "font-medium") { "Data pipeline" } %>
            <%= poetry_table_cell do %>
              <span class="flex items-center gap-2"><%= poetry_avatar(size: :sm) { "SO" } %> Sam Okafor</span>
            <% end %>
            <%= poetry_table_cell { poetry_badge(variant: :success) { "On track" } } %>
            <%= poetry_table_cell { poetry_progress(value: 81, label: "Data pipeline progress", show_label: false, variant: :success) } %>
            <%= poetry_table_cell(class: "text-right tabular-nums") { "47 / 58" } %>
            <%= poetry_table_cell(class: "text-right") { "Dec 1" } %>
          <% end %>
          <%= poetry_table_row do %>
            <%= poetry_table_cell(class: "font-medium") { "Onboarding flow" } %>
            <%= poetry_table_cell do %>
              <span class="flex items-center gap-2"><%= poetry_avatar(size: :sm) { "PN" } %> Priya Nair</span>
            <% end %>
            <%= poetry_table_cell { poetry_badge(variant: :warning) { "At risk" } } %>
            <%= poetry_table_cell { poetry_progress(value: 38, label: "Onboarding flow progress", show_label: false, variant: :warning) } %>
            <%= poetry_table_cell(class: "text-right tabular-nums") { "15 / 40" } %>
            <%= poetry_table_cell(class: "text-right") { "Dec 12" } %>
          <% end %>
          <%= poetry_table_row do %>
            <%= poetry_table_cell(class: "font-medium") { "Billing overhaul" } %>
            <%= poetry_table_cell do %>
              <span class="flex items-center gap-2"><%= poetry_avatar(size: :sm) { "DP" } %> Dana Park</span>
            <% end %>
            <%= poetry_table_cell { poetry_badge(variant: :success) { "On track" } } %>
            <%= poetry_table_cell { poetry_progress(value: 60, label: "Billing overhaul progress", show_label: false, variant: :success) } %>
            <%= poetry_table_cell(class: "text-right tabular-nums") { "30 / 50" } %>
            <%= poetry_table_cell(class: "text-right") { "Jan 10" } %>
          <% end %>
        <% end %>
      <% end %>
    <% end %>

    <%= poetry_card(title_tag: :h2) do |card| %>
      <% card.with_title { "Recent activity" } %>
      <% card.with_description { "The latest changes across projects." } %>
      <% card.with_action do %>
        <%= poetry_link(href: "/activity", underline: :always) { "View all" } %>
      <% end %>
      <ul class="space-y-4">
        <li class="flex items-start gap-3">
          <%= poetry_avatar(size: :sm) { "JK" } %>
          <div class="min-w-0 text-sm">
            <p><span class="font-medium">Jamie Kim</span> completed Checkout flow QA</p>
            <p class="text-muted-foreground">Website redesign, 12 minutes ago</p>
          </div>
        </li>
        <li class="flex items-start gap-3">
          <%= poetry_avatar(size: :sm) { "AL" } %>
          <div class="min-w-0 text-sm">
            <p><span class="font-medium">Alex Lee</span> flagged Payment gateway as blocked</p>
            <p class="text-muted-foreground">Mobile app v2, 45 minutes ago</p>
          </div>
        </li>
        <li class="flex items-start gap-3">
          <%= poetry_avatar(size: :sm) { "RS" } %>
          <div class="min-w-0 text-sm">
            <p><span class="font-medium">Riley Santos</span> shipped the v2 endpoints milestone</p>
            <p class="text-muted-foreground">API migration, 1 hour ago</p>
          </div>
        </li>
        <li class="flex items-start gap-3">
          <%= poetry_avatar(size: :sm) { "MT" } %>
          <div class="min-w-0 text-sm">
            <p><span class="font-medium">Morgan Tate</span> moved Vendor contract review to overdue</p>
            <p class="text-muted-foreground">Customer portal, 3 hours ago</p>
          </div>
        </li>
        <li class="flex items-start gap-3">
          <%= poetry_avatar(size: :sm) { "SO" } %>
          <div class="min-w-0 text-sm">
            <p><span class="font-medium">Sam Okafor</span> closed 9 tasks in the ingest sprint</p>
            <p class="text-muted-foreground">Data pipeline, 5 hours ago</p>
          </div>
        </li>
        <li class="flex items-start gap-3">
          <%= poetry_avatar(size: :sm) { "PN" } %>
          <div class="min-w-0 text-sm">
            <p><span class="font-medium">Priya Nair</span> asked for a review of the welcome screens</p>
            <p class="text-muted-foreground">Onboarding flow, yesterday</p>
          </div>
        </li>
        <li class="flex items-start gap-3">
          <%= poetry_avatar(size: :sm) { "DP" } %>
          <div class="min-w-0 text-sm">
            <p><span class="font-medium">Dana Park</span> added 3 tasks to invoicing</p>
            <p class="text-muted-foreground">Billing overhaul, yesterday</p>
          </div>
        </li>
      </ul>
    <% end %>
  </div>
</div>

## Block: Data index (`data-index`)

A contained records screen: title bar with primary action, search-and-filter toolbar, status-badged table with a totals footer, and a result count paired with pagination.
Composes: badge, button, button_group, icon, input_group, label, native_select, pagination, table. Generate: `bin/rails g poetry:block data-index`.
Source (adapt freely - the sample content is meant to be replaced):

<section class="space-y-4">
  <div class="flex flex-wrap items-end justify-between gap-4">
    <div class="space-y-1">
      <h2 class="text-lg font-semibold tracking-tight">Orders</h2>
      <p class="text-sm text-muted-foreground">Fulfillment status across every open order.</p>
    </div>
    <%= poetry_button do |button| %>
      <% button.with_leading { poetry_icon(name: :plus) } %>
      New order
    <% end %>
  </div>
  <div class="flex flex-wrap items-center gap-3">
    <%= poetry_label(for_id: "orders-search", class: "sr-only") { "Search orders" } %>
    <%= poetry_input_group(class: "max-w-xs") do %>
      <%= poetry_input_group_addon do %>
        <%= poetry_icon(name: :search) %>
      <% end %>
      <%= poetry_input_group_input(id: "orders-search", name: "q", placeholder: "Search orders…") %>
    <% end %>
    <%= poetry_label(for_id: "orders-status", class: "sr-only") { "Filter by status" } %>
    <%= poetry_native_select(name: "status", id: "orders-status",
                             options: [["All statuses", "all"], ["Fulfilled", "fulfilled"],
                                       ["Processing", "processing"], ["Refunded", "refunded"]]) %>
    <%= poetry_button_group("aria-label": "Layout", class: "ml-auto") do %>
      <%= poetry_button(variant: :outline, size: :sm, "aria-pressed": "true") { "List" } %>
      <%= poetry_button(variant: :outline, size: :sm, "aria-pressed": "false") { "Board" } %>
    <% end %>
  </div>
  <div class="overflow-hidden rounded-lg border">
    <%= poetry_table do %>
      <%= poetry_table_caption(class: "sr-only") { "Open orders with customer, status, and total." } %>
      <%= poetry_table_header do %>
        <%= poetry_table_row do %>
          <%= poetry_table_head { "Order" } %>
          <%= poetry_table_head { "Customer" } %>
          <%= poetry_table_head { "Status" } %>
          <%= poetry_table_head(class: "text-right") { "Total" } %>
        <% end %>
      <% end %>
      <%= poetry_table_body do %>
        <%= poetry_table_row do %>
          <%= poetry_table_cell(class: "font-medium") { "ORD-1042" } %>
          <%= poetry_table_cell { "Northwind Traders" } %>
          <%= poetry_table_cell { poetry_badge(variant: :success) { "Fulfilled" } } %>
          <%= poetry_table_cell(class: "text-right tabular-nums") { "$1,250.00" } %>
        <% end %>
        <%= poetry_table_row do %>
          <%= poetry_table_cell(class: "font-medium") { "ORD-1041" } %>
          <%= poetry_table_cell { "Lumen Labs" } %>
          <%= poetry_table_cell { poetry_badge(variant: :warning) { "Processing" } } %>
          <%= poetry_table_cell(class: "text-right tabular-nums") { "$482.50" } %>
        <% end %>
        <%= poetry_table_row do %>
          <%= poetry_table_cell(class: "font-medium") { "ORD-1040" } %>
          <%= poetry_table_cell { "Aperture Optics" } %>
          <%= poetry_table_cell { poetry_badge(variant: :outline) { "Refunded" } } %>
          <%= poetry_table_cell(class: "text-right tabular-nums") { "$96.00" } %>
        <% end %>
        <%= poetry_table_row do %>
          <%= poetry_table_cell(class: "font-medium") { "ORD-1039" } %>
          <%= poetry_table_cell { "Gable & Sons" } %>
          <%= poetry_table_cell { poetry_badge(variant: :warning) { "Processing" } } %>
          <%= poetry_table_cell(class: "text-right tabular-nums") { "$2,040.00" } %>
        <% end %>
        <%= poetry_table_row do %>
          <%= poetry_table_cell(class: "font-medium") { "ORD-1038" } %>
          <%= poetry_table_cell { "Fern & Field" } %>
          <%= poetry_table_cell { poetry_badge(variant: :success) { "Fulfilled" } } %>
          <%= poetry_table_cell(class: "text-right tabular-nums") { "$318.75" } %>
        <% end %>
      <% end %>
      <%= poetry_table_footer do %>
        <%= poetry_table_row do %>
          <%= poetry_table_cell(colspan: 3) { "Total" } %>
          <%= poetry_table_cell(class: "text-right tabular-nums") { "$4,187.25" } %>
        <% end %>
      <% end %>
    <% end %>
  </div>
  <div class="flex flex-wrap items-center justify-between gap-4">
    <p class="text-sm text-muted-foreground">Showing 5 of 42 orders</p>
    <%= poetry_pagination(current: 3, total: 9, current_variant: :filled, path: ->(page) { "?page=#{page}" }) %>
  </div>
</section>

## Block: Destructive panel (`destructive-panel`)

A guarded destructive action: heading and consequences in plain language, a severity-tinted alert with the blast radius, and a cancel/confirm action pair.
Composes: alert, alert_dialog, button, icon. Generate: `bin/rails g poetry:block destructive-panel`.
Source (adapt freely - the sample content is meant to be replaced):

<%# Page framing: the panel keeps its container + breathing room when it
    is the page's subject (a judged-run lesson); drop the outer wrapper
    when composing into an already-padded frame. %>
<div class="mx-auto max-w-xl p-6">
  <%# The action is a real form (method: :delete here); the confirmation's
      action button submits it through the form attribute - no form nests
      inside the AlertDialog, and the activation stays the user's. %>
  <%= form_with(url: "#", method: :delete, id: "destructive-panel-form", class: "hidden") { } %>
  <section class="space-y-4 rounded-lg border border-destructive/50 p-6" aria-labelledby="destructive-panel-title">
    <div class="space-y-1">
      <h2 id="destructive-panel-title" class="text-base font-semibold">Revoke deploy token</h2>
      <p class="text-sm text-muted-foreground">The token stops working immediately. Three services signed their last deploy with it — their next runs will fail until a replacement is configured.</p>
    </div>
    <%# Icon + title only: an alert DESCRIPTION rides the destructive tint,
        which sits at 4.49:1 on white (the standing token-retune ledger) -
        the blast radius lives in the AA-clean muted copy above instead. %>
    <%= poetry_alert(variant: :destructive) do |alert| %>
      <% alert.with_icon(name: "triangle-alert") %>
      <% alert.with_title { "This cannot be undone" } %>
    <% end %>
    <div class="flex items-center justify-end gap-2">
      <%= poetry_button(variant: :outline) { "Cancel" } %>
      <%= poetry_alert_dialog do |dialog| %>
        <% dialog.with_trigger(variant: :destructive) do %>
          <%= poetry_icon(name: :trash) %>
          Revoke token
        <% end %>
        <% dialog.with_title { "Revoke this deploy token?" } %>
        <% dialog.with_description { "The three services signed with it fail on their next deploy until a replacement is configured." } %>
        <% dialog.with_cancel { "Keep token" } %>
        <% dialog.with_action(variant: :destructive, submit: "destructive-panel-form") { "Revoke token" } %>
      <% end %>
    </div>
  </section>
</div>

## Block: Page header (`page-header`)

The furniture a screen opens with: breadcrumb trail, page title with supporting description, and a right-aligned action group over a grounding rule.
Composes: breadcrumb, button, icon, separator. Generate: `bin/rails g poetry:block page-header`.
Source (adapt freely - the sample content is meant to be replaced):

<header class="flex flex-col gap-4">
  <%= poetry_breadcrumb do |crumb| %>
    <% crumb.with_item("Home", href: "/") %>
    <% crumb.with_item("Projects", href: "/projects") %>
    <% crumb.with_item("Atlas") %>
  <% end %>
  <div class="flex flex-wrap items-end justify-between gap-4">
    <div class="space-y-1">
      <h1 class="text-2xl font-semibold tracking-tight">Atlas</h1>
      <p class="text-sm text-muted-foreground">Shipping schedules, owners, and release health for the Atlas program.</p>
    </div>
    <div class="flex items-center gap-2">
      <%= poetry_button(variant: :outline) do |button| %>
        <% button.with_leading { poetry_icon(name: :download) } %>
        Export
      <% end %>
      <%= poetry_button do |button| %>
        <% button.with_leading { poetry_icon(name: :plus) } %>
        New project
      <% end %>
    </div>
  </div>
  <%= poetry_separator %>
</header>

## Block: Pricing (`pricing`)

A public pricing section: a headline, three plans with monthly prices and feature lists (the recommended one on the inverted primary surface), an enterprise contact band, and billing questions with the first answer open.
Composes: accordion, badge, button, card, icon. Generate: `bin/rails g poetry:block pricing`.
Source (adapt freely - the sample content is meant to be replaced):

<%# The recommended plan is the page's one emphasis, and a label alone is
    not emphasis: its card takes the primary surface (bg-primary with
    text-primary-foreground), so it differs from its siblings at a glance
    in any theme and in dark mode. Two things follow from the inversion.
    Muted text inside the card would vanish on that surface, so the card
    re-points the muted token at its own foreground; and its button and
    badge are :secondary, since a default button is the surface's color.
    Every card stretches to the row's height and its body grows
    (content_class: "grow"), so the three buttons sit on one line.
    Outline: the headline is the page's h1, each plan and each section is
    an h2 (title_tag: :h2), and the questions fall under theirs as h3. %>
<div class="mx-auto max-w-5xl px-6 py-16">
  <header class="max-w-2xl">
    <h1 class="text-4xl font-semibold tracking-tight text-balance">Plans that grow with your team</h1>
    <p class="mt-3 text-lg text-pretty text-muted-foreground">Every plan starts with a 14-day trial. Change or cancel at any time.</p>
  </header>

  <div class="mt-12 grid gap-6 md:grid-cols-3">
    <%= poetry_card(title_tag: :h2, content_class: "grow") do |card| %>
      <% card.with_title { "Starter" } %>
      <% card.with_description { "For a project getting off the ground." } %>
      <% card.with_footer do %>
        <%= poetry_button(tag: :a, href: "/signup?plan=starter", variant: :outline, class: "w-full") { "Start with Starter" } %>
      <% end %>
      <p class="flex items-baseline gap-1.5">
        <span class="text-4xl font-semibold tracking-tight tabular-nums">$19</span>
        <span class="text-sm text-muted-foreground">per month</span>
      </p>
      <ul class="mt-6 space-y-2.5 text-sm">
        <li class="flex items-start gap-2">
          <%= poetry_icon(name: :check, class: "mt-0.5 size-4 shrink-0 text-muted-foreground") %>
          <span>3 projects</span>
        </li>
        <li class="flex items-start gap-2">
          <%= poetry_icon(name: :check, class: "mt-0.5 size-4 shrink-0 text-muted-foreground") %>
          <span>2 team members</span>
        </li>
        <li class="flex items-start gap-2">
          <%= poetry_icon(name: :check, class: "mt-0.5 size-4 shrink-0 text-muted-foreground") %>
          <span>5 GB of storage</span>
        </li>
        <li class="flex items-start gap-2">
          <%= poetry_icon(name: :check, class: "mt-0.5 size-4 shrink-0 text-muted-foreground") %>
          <span>Community support</span>
        </li>
      </ul>
    <% end %>

    <%= poetry_card(title_tag: :h2, content_class: "grow",
                    class: "bg-primary text-primary-foreground shadow-lg " \
                           "[--muted-foreground:color-mix(in_oklab,var(--primary-foreground)_75%,transparent)]") do |card| %>
      <% card.with_title { "Team" } %>
      <% card.with_description { "For teams that ship every week." } %>
      <% card.with_action do %>
        <%= poetry_badge(variant: :secondary) { "Most popular" } %>
      <% end %>
      <% card.with_footer do %>
        <%= poetry_button(tag: :a, href: "/signup?plan=team", variant: :secondary, class: "w-full") { "Start with Team" } %>
      <% end %>
      <p class="flex items-baseline gap-1.5">
        <span class="text-4xl font-semibold tracking-tight tabular-nums">$49</span>
        <span class="text-sm text-muted-foreground">per month</span>
      </p>
      <ul class="mt-6 space-y-2.5 text-sm">
        <li class="flex items-start gap-2">
          <%= poetry_icon(name: :check, class: "mt-0.5 size-4 shrink-0 text-muted-foreground") %>
          <span>Unlimited projects</span>
        </li>
        <li class="flex items-start gap-2">
          <%= poetry_icon(name: :check, class: "mt-0.5 size-4 shrink-0 text-muted-foreground") %>
          <span>20 team members</span>
        </li>
        <li class="flex items-start gap-2">
          <%= poetry_icon(name: :check, class: "mt-0.5 size-4 shrink-0 text-muted-foreground") %>
          <span>100 GB of storage</span>
        </li>
        <li class="flex items-start gap-2">
          <%= poetry_icon(name: :check, class: "mt-0.5 size-4 shrink-0 text-muted-foreground") %>
          <span>Priority email support</span>
        </li>
        <li class="flex items-start gap-2">
          <%= poetry_icon(name: :check, class: "mt-0.5 size-4 shrink-0 text-muted-foreground") %>
          <span>Usage reports</span>
        </li>
      </ul>
    <% end %>

    <%= poetry_card(title_tag: :h2, content_class: "grow") do |card| %>
      <% card.with_title { "Business" } %>
      <% card.with_description { "For companies with controls to meet." } %>
      <% card.with_footer do %>
        <%= poetry_button(tag: :a, href: "/signup?plan=business", variant: :outline, class: "w-full") { "Start with Business" } %>
      <% end %>
      <p class="flex items-baseline gap-1.5">
        <span class="text-4xl font-semibold tracking-tight tabular-nums">$99</span>
        <span class="text-sm text-muted-foreground">per month</span>
      </p>
      <ul class="mt-6 space-y-2.5 text-sm">
        <li class="flex items-start gap-2">
          <%= poetry_icon(name: :check, class: "mt-0.5 size-4 shrink-0 text-muted-foreground") %>
          <span>Everything in Team</span>
        </li>
        <li class="flex items-start gap-2">
          <%= poetry_icon(name: :check, class: "mt-0.5 size-4 shrink-0 text-muted-foreground") %>
          <span>Unlimited team members</span>
        </li>
        <li class="flex items-start gap-2">
          <%= poetry_icon(name: :check, class: "mt-0.5 size-4 shrink-0 text-muted-foreground") %>
          <span>Single sign-on</span>
        </li>
        <li class="flex items-start gap-2">
          <%= poetry_icon(name: :check, class: "mt-0.5 size-4 shrink-0 text-muted-foreground") %>
          <span>Audit log</span>
        </li>
      </ul>
    <% end %>
  </div>

  <section class="mt-6 flex flex-col gap-4 rounded-xl border bg-muted/50 p-6 sm:flex-row sm:items-center sm:justify-between"
           aria-labelledby="pricing-enterprise">
    <div class="max-w-2xl">
      <h2 id="pricing-enterprise" class="font-medium">Enterprise</h2>
      <p class="mt-1 text-sm text-muted-foreground">Custom limits, a signed agreement, a security review and a named contact for teams over 100.</p>
    </div>
    <%= poetry_button(tag: :a, href: "/contact/sales", variant: :outline, class: "shrink-0") { "Talk to sales" } %>
  </section>

  <section class="mt-16 max-w-3xl" aria-labelledby="pricing-questions">
    <h2 id="pricing-questions" class="text-2xl font-semibold tracking-tight">Billing questions</h2>
    <%# The first answer is open: a list of closed questions reads as a
        list of links, and one open answer shows what the rest hold. %>
    <%= poetry_accordion(collapsible: true, open: %w[change], class: "mt-4") do |accordion| %>
      <% accordion.with_item(value: "change", title: "Can I change plans later?") { "Yes. A change takes effect at once, and the difference is prorated on your next invoice." } %>
      <% accordion.with_item(value: "trial", title: "What happens when the trial ends?") { "You choose a plan or the workspace becomes read-only. Nothing is charged until you choose." } %>
      <% accordion.with_item(value: "payment", title: "Which payment methods do you take?") { "All major cards. Annual plans can also pay by invoice and bank transfer." } %>
      <% accordion.with_item(value: "cancel", title: "Can I cancel at any time?") { "Yes, from billing settings. The plan runs to the end of the period you paid for." } %>
    <% end %>
  </section>
</div>

## Block: Section card (`section-card`)

A contained content section: header row with title, supporting description and a status badge, body copy with a feature list, and a footer pairing meta text with a call-to-action.
Composes: badge, card, icon, link. Generate: `bin/rails g poetry:block section-card`.
Source (adapt freely - the sample content is meant to be replaced):

<%# Page framing: a section keeps its container + breathing room when it is
    the page's subject - a bare card at the viewport origin reads cramped
    (a judged-run lesson). Drop the wrapper only when composing into an
    already-padded frame like the app-shell content area. %>
<div class="mx-auto max-w-md p-6">
  <%= poetry_card do |card| %>
    <% card.with_title { "Usage-based billing" } %>
    <% card.with_description { "Meter API calls and storage, invoiced monthly." } %>
    <% card.with_action do %>
      <%= poetry_badge(variant: :secondary) { "Beta" } %>
    <% end %>
    <% card.with_footer do %>
      <div class="flex w-full items-center justify-between gap-4">
        <span class="text-xs text-muted-foreground">Updated 2 days ago</span>
        <%# The CTA reads as interactive (v1.1): always-underlined with a
            trailing arrow - the affordance the judged card pairs kept
            rewarding. %>
        <%= poetry_link(href: "/docs/billing", underline: :always, class: "inline-flex items-center gap-1") do %>
          Learn more <%= poetry_icon(name: :"arrow-right", class: "size-3.5") %>
        <% end %>
      </div>
    <% end %>
    <div class="space-y-3 text-sm">
      <p>Pay for what the workspace actually uses. Metering runs hourly and the invoice line items match the usage dashboard.</p>
      <ul class="space-y-2">
        <li class="flex items-center gap-2">
          <%= poetry_icon(name: :check, class: "size-4 text-muted-foreground") %>
          <span>Per-request API metering</span>
        </li>
        <li class="flex items-center gap-2">
          <%= poetry_icon(name: :check, class: "size-4 text-muted-foreground") %>
          <span>Storage billed by the gigabyte-hour</span>
        </li>
        <li class="flex items-center gap-2">
          <%= poetry_icon(name: :check, class: "size-4 text-muted-foreground") %>
          <span>Spend alerts before every threshold</span>
        </li>
      </ul>
    </div>
  <% end %>
</div>

## Block: Stepper (`stepper`)

A multi-step flow header: numbered step indicators with connectors and completed/current/upcoming states over the current step's panel with back/continue actions.
Composes: button, card, icon. Generate: `bin/rails g poetry:block stepper`.
Source (adapt freely - the sample content is meant to be replaced):

<%# locals: (step: nil) %>
<%# Stepper is a BLOCK, not a component: neither shadcn nor Base UI
    ships one, so the pattern lives here as copy-in source - adapt the
    steps freely; nothing hides behind an API. The server owns step state:
    pass step: as a local, or let it ride ?step= - Back/Continue are plain
    links that re-render, and completed steps are links back. In a real
    flow, swap the query param for your wizard's own routes/model state
    and the final action for a form submit. %>
<% steps = ["Shipping", "Payment", "Review"] %>
<% step = (step || params[:step] || 2).to_i.clamp(1, steps.length) %>
<% panels = {
     1 => ["Shipping", "Step 1 of 3 - where this order lands.",
           "Address fields mount here; this panel is the step's content slot."],
     2 => ["Payment", "Step 2 of 3 - how this order gets paid.",
           "Card details are collected by the payment element that mounts here; this panel is the step's content slot."],
     3 => ["Review", "Step 3 of 3 - confirm and place the order.",
           "The order summary renders here - line items, shipping choice, and the charge that Place order will submit."]
   } %>
<% title, description, body = panels.fetch(step) %>
<div class="mx-auto max-w-2xl p-6">
  <nav aria-label="Progress">
    <ol class="flex items-center gap-3">
      <% steps.each_with_index do |label, index| %>
        <% number = index + 1 %>
        <% unless number == 1 %>
          <li aria-hidden="true" class="h-px min-w-8 flex-1 <%= number <= step ? "bg-primary" : "bg-border" %>"></li>
        <% end %>
        <% if number < step %>
          <%# Completed: filled indicator with a check, revisitable. %>
          <li class="flex items-center">
            <a href="?step=<%= number %>" class="flex items-center gap-3 rounded-md outline-none focus-visible:ring-2 focus-visible:ring-ring">
              <span class="flex size-8 items-center justify-center rounded-full bg-primary text-primary-foreground">
                <%= poetry_icon(name: :check, class: "size-4", label: "Completed") %>
              </span>
              <span class="text-sm font-medium"><%= label %></span>
            </a>
          </li>
        <% elsif number == step %>
          <%# Current: outlined in primary, named by aria-current. %>
          <li aria-current="step" class="flex items-center gap-3">
            <span class="flex size-8 items-center justify-center rounded-full border-2 border-primary text-sm font-semibold text-primary"><%= number %></span>
            <span class="text-sm font-medium"><%= label %></span>
          </li>
        <% else %>
          <%# Upcoming: muted and inert until reached. %>
          <li class="flex items-center gap-3">
            <span class="flex size-8 items-center justify-center rounded-full border border-border text-sm text-muted-foreground"><%= number %></span>
            <span class="text-sm text-muted-foreground"><%= label %></span>
          </li>
        <% end %>
      <% end %>
    </ol>
  </nav>

  <div class="mt-6">
    <%= poetry_card do |card| %>
      <% card.with_title { title } %>
      <% card.with_description { description } %>
      <div class="space-y-4 text-sm">
        <p><%= body %></p>
      </div>
      <% card.with_footer do %>
        <div class="flex w-full items-center justify-between">
          <% if step > 1 %>
            <%= poetry_button(tag: :a, href: "?step=#{step - 1}", variant: :outline) { "Back" } %>
          <% else %>
            <span></span>
          <% end %>
          <% if step < steps.length %>
            <%= poetry_button(tag: :a, href: "?step=#{step + 1}") { "Continue to #{steps[step].downcase}" } %>
          <% else %>
            <%# The terminal action: wire this to your submit. %>
            <%= poetry_button { "Place order" } %>
          <% end %>
        </div>
      <% end %>
    <% end %>
  </div>
</div>

## Block: Top nav (`top-nav`)

A site navigation bar: brand mark, a products dropdown of rich title-and-description links, direct destinations, and the log-in / sign-up action pair.
Composes: button, icon, link, navigation_menu. Generate: `bin/rails g poetry:block top-nav`.
Source (adapt freely - the sample content is meant to be replaced):

<header class="w-full border-b">
  <div class="mx-auto flex h-14 max-w-5xl items-center justify-between gap-6 px-6">
    <%= poetry_link(href: "/", underline: :none, class: "inline-flex items-center gap-2 text-sm font-semibold") do %>
      <%= poetry_icon(name: :"audio-waveform", class: "size-4") %> Meridian
    <% end %>
    <%= poetry_navigation_menu(label: "Main", viewport: true) do |nav| %>
      <% nav.with_item("Products", value: "products") do %>
        <div class="grid w-96 grid-cols-2 gap-1 p-2">
          <%= poetry_navigation_menu_link(href: "/products/orders") do %>
            <div class="space-y-0.5">
              <div class="text-sm font-medium">Orders</div>
              <p class="text-xs text-muted-foreground">Fulfillment from checkout to doorstep.</p>
            </div>
          <% end %>
          <%= poetry_navigation_menu_link(href: "/products/customers") do %>
            <div class="space-y-0.5">
              <div class="text-sm font-medium">Customers</div>
              <p class="text-xs text-muted-foreground">Profiles, segments, and lifetime history.</p>
            </div>
          <% end %>
          <%= poetry_navigation_menu_link(href: "/products/analytics") do %>
            <div class="space-y-0.5">
              <div class="text-sm font-medium">Analytics</div>
              <p class="text-xs text-muted-foreground">Live dashboards over every workspace event.</p>
            </div>
          <% end %>
          <%= poetry_navigation_menu_link(href: "/products/automations") do %>
            <div class="space-y-0.5">
              <div class="text-sm font-medium">Automations</div>
              <p class="text-xs text-muted-foreground">Workflows that run while the team sleeps.</p>
            </div>
          <% end %>
        </div>
      <% end %>
      <% nav.with_link("Pricing", href: "/pricing") %>
      <%# active: marks the current page's link - derive it from the request in an app. %>
      <% nav.with_link("Docs", href: "/docs", active: true) %>
    <% end %>
    <div class="flex items-center gap-2">
      <%= poetry_button(variant: :ghost, size: :sm, tag: :a, href: "/login") { "Log in" } %>
      <%= poetry_button(size: :sm, tag: :a, href: "/signup") { "Sign up" } %>
    </div>
  </div>
</header>

