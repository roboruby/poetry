# Dashboard (`dashboard`)
An overview screen's content: a header with its period and export, a row of boxed headline numbers each with its change, a records table with owner, status, progress and due date, and a recent-activity feed with the person behind each event.
Composes: avatar, badge, button, card, icon, link, progress, sparkline, stat, table.
In an app: `bin/rails g poetry:block dashboard` copies this into app/views/blocks/.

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
