# frozen_string_literal: true

# The Drawer moves by a transition of its transform, from a starting
# style: under the preference it wears that style for its first two
# frames, out of the window, and is at rest on the first frame without it.
# rake test:drawer holds where it comes from and where it stands; these
# rows hold that it does not travel when a person asked it not to.
#
# data-motion="full" is not among its states yet: the Drawer's own
# classes switch its transition off under the system's preference
# whatever the app says, until they leave that to the rule every other
# part is stilled by.
PoetryMotion.family "drawer" do
  { "from the bottom" => "default", "from the right edge" => "right_edge",
    "with snap points" => "with_snap_points" }.each do |name, example|
    opens "Drawer #{name}", page: "drawer/#{example}", part: 'dialog[data-slot="drawer-content"]',
                            open: [:press, '[data-action*="drawer#open"]'], close: %i[key escape],
                            entry: { transition: "transform" }, exit: { transition: "transform" },
                            forms: %i[forced]
  end
end
