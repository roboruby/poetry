# Pricing (`pricing`)
A public pricing section: a headline, three plans with monthly prices and feature lists (the recommended one on the inverted primary surface), an enterprise contact band, and billing questions with the first answer open.
Composes: accordion, badge, button, card, icon.
In an app: `bin/rails g poetry:block pricing` copies this into app/views/blocks/.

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
