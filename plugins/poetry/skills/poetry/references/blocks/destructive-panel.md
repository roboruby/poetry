# Destructive panel (`destructive-panel`)
A guarded destructive action: heading and consequences in plain language, a severity-tinted alert with the blast radius, and a cancel/confirm action pair.
Composes: alert, alert_dialog, button, icon.
In an app: `bin/rails g poetry:block destructive-panel` copies this into app/views/blocks/.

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
