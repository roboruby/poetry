# frozen_string_literal: true

# The drawer gate: what the behaviour tier's DOM cannot see of a drawer,
# proven in a real browser (rakelib/support/drawer_proofs.rb holds the
# proofs). The rig the browser tasks share emulates reduced motion, and
# under it a drawer that never slid in looked the same as one that did:
# the proofs about the entry run with motion on. The preview layout goes
# further and switches every transition off under reduced motion, which
# an app does not: the proof that a drawer honours the preference deletes
# that rule from the page first. What needs a sheet with
# controls of its own, or one drawer inside another, is proven on the
# drawer gate (/dgate), the dummy host's page for it: the previews' sheet
# holds no control and they nest no drawer. Browser-gated like visual/axe
# (needs Chrome; not in the default gate).

namespace :test do
  desc "Drawer gate: with motion on, a drawer comes in from outside the window on the edge it opens from, " \
       "and a drawer inside another stands where it stands alone"
  task drawer: :"browser:assets" do
    require_relative "support/proof"
    require_relative "support/drawer_proofs"

    session = poetry_ui_browser_session
    proof = PoetryProof.new("drawer")
    proofs = PoetryDrawerProofs.new(session)
    PoetryDrawerProofs::PROOFS.each { |method, name| proof.prove(name) { proofs.public_send(method) } }
    session.quit

    proof.report!("drawer: all #{proof.proofs.size} proofs hold")
  end
end
