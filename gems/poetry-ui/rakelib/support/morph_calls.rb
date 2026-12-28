# frozen_string_literal: true

# The morph state gate's calls (rake test:morph_state), on a page of their
# own (/mgate/calls): an agent's calls to a tool of the page, one that
# asks the person and one that runs as it lands, on the page and in a
# Turbo Frame. The calls cookie is the argument the server gives them all,
# and the server goes on rendering them whatever the page answered.
#
# A call runs at most once for one answer: not again for a live update
# that repeats it, a press, an element put back, or a page left and come
# back to. One whose arguments the server changed is another call: it
# asks where it asks, and runs once.
class PoetryMorphCalls
  CALLS = %w[gate-ask gate-act gate-framed-ask gate-framed-act].freeze
  ASKING = %w[gate-ask gate-framed-ask].freeze
  # The ways the same page reaches the browser again.
  UPDATES = %i[refresh_page reload_frame morph_by_stream replace_by_stream].freeze

  # What each call says, and what the page has posted for it, in order.
  READ = <<~JS.freeze
    Object.fromEntries(#{CALLS.inspect}.map((id) => {
      const call = document.getElementById(id)
      const done = call.getAttribute("data-poetry--agent--agui-client-tool-done-value") === "true"
      const asks = call.querySelector("p")?.textContent.match(/Switch to (.*)\\?/)[1]
      const says = [done ? "done" : "open", call.hidden ? "away" : `asks ${asks}`].join(" ")
      return [id, `${says}, answered ${window.__mgateAnswers.filter((answer) => answer.id === id).map((answer) => answer.said).join(" ") || "nothing"}`]
    }))
  JS

  # Keeps every answer the page posts.
  WATCH = <<~JS
    window.__mgateAnswers = []
    const real = window.fetch
    window.fetch = (url, options) => {
      if (String(url).endsWith("/mgate/calls") && options?.method === "POST") {
        const { toolCallId, declined, content } = JSON.parse(options.body)
        window.__mgateAnswers.push({ id: toolCallId, said: declined ? "no" : JSON.parse(content).value })
      }
      return real(url, options)
    }
  JS

  # What went wrong, one line each.
  # @return [Array<String>]
  attr_reader :failures

  def initialize(session)
    @session = session
    @failures = []
    repeated
    come_back_to
    changed
    declined
    serve("pricing")
  end

  private

  # The page says the same calls again, each way it can.
  def repeated
    UPDATES.each do |update|
      start
      press("approve")
      expect("approved", all("done away, answered pricing"))
      send(update)
      expect("approved, then #{update}", all("done away, answered pricing"))
      try_again
      expect("approved, then #{update} and every way to run it again", all("done away, answered pricing"))
    end
  end

  # Left and come back to: from the page Turbo kept, from the server once
  # it kept none, and by a visit. Each after a live update, which is what
  # the page kept is a copy of.
  def come_back_to
    start
    press("approve")
    refresh_page
    { "back" => "history.back()", "back, nothing kept" => "Turbo.cache.clear(); history.back()",
      "a visit" => "Turbo.visit('/mgate/calls')" }.each do |way, script|
      @session.execute_script("Turbo.visit('/mgate/calls/away')")
      raise "calls path: the page was never left" unless @session.has_no_css?("#gate-calls", wait: 10)

      settle
      @session.execute_script(script)
      loaded
      expect("left and come back to (#{way})", all("done away, answered pricing"))
      try_again
      expect("left and come back to (#{way}), and every way to run it again", all("done away, answered pricing"))
    end
  end

  # The server changes the arguments after the answer, then says the
  # first call once more.
  def changed
    start
    press("approve")
    serve("faq")
    refresh_page
    asks = CALLS.to_h do |id|
      [id, ASKING.include?(id) ? "open asks faq, answered pricing" : "done away, answered pricing faq"]
    end
    expect("approved, then another call", asks)
    refresh_page
    expect("approved, then another call said twice", asks)
    press("approve")
    expect("both approved", all("done away, answered pricing faq"))
    serve("pricing")
    refresh_page
    try_again
    expect("both approved, then the first again", all("done away, answered pricing faq"))
  end

  # A no is an answer too.
  def declined
    start
    press("deny")
    refresh_page
    try_again
    said = CALLS.to_h { |id| [id, "done away, answered #{ASKING.include?(id) ? "no" : "pricing"}"] }
    expect("declined, then the same again", said)
  end

  # A page whose calls run under the watch: it is reached by a visit from
  # one with other calls, which ran as the browser loaded it.
  def start
    serve("overview")
    @session.visit("/mgate/calls")
    raise "gate page never booted" unless @session.has_css?("html[data-poetry-ready]", wait: 10)

    loaded
    @session.execute_script(WATCH)
    serve("pricing")
    renders { @session.execute_script("Turbo.visit('/mgate/calls')") }
  end

  def all(said) = CALLS.to_h { |id| [id, said] }

  def serve(tab) = @session.execute_script("document.cookie = 'calls=#{tab}; path=/'")

  # A press of the prompts still asking, as a person's.
  def press(action)
    @session.execute_script(<<~JS)
      document.querySelectorAll("[data-action$='agui-client-tool##{action}']").forEach((button) => { if (!button.closest("[hidden]")) button.click() })
    JS
    settle
  end

  # Everything that could run an answered call again: its own buttons,
  # out of sight as they are, and its element taken out and put back.
  def try_again
    @session.execute_script(<<~JS)
      document.querySelectorAll("[data-action*='agui-client-tool#']").forEach((button) => button.click())
    JS
    settle
    @session.execute_script(<<~JS)
      #{CALLS.inspect}.forEach((id) => { const call = document.getElementById(id); const holder = call.parentNode; call.remove(); setTimeout(() => holder.append(call), 0) })
    JS
    settle
  end

  def refresh_page
    renders { @session.execute_script("Turbo.session.refresh(location.href)") }
  end

  def reload_frame
    renders("gate-framed-calls") { @session.execute_script("document.getElementById('gate-calls-frame').reload()") }
  end

  def morph_by_stream = stream(%(action="replace" method="morph"))

  def replace_by_stream = stream(%(action="replace"))

  # Every call rendered again by the server and sent in Turbo Streams.
  def stream(how)
    @session.evaluate_async_script(<<~JS)
      const done = arguments[0]
      Promise.all(["/mgate/calls", "/mgate/calls/framed"].map((page) => fetch(page).then((response) => response.text()))).then((pages) => {
        const served = pages.map((html) => new DOMParser().parseFromString(html, "text/html"))
        Turbo.renderStreamMessage(#{CALLS.inspect}.map((id) => {
          const call = served.map((page) => page.getElementById(id)).find(Boolean)
          return `<turbo-stream #{how} target="${id}"><template>${call.outerHTML}</template></turbo-stream>`
        }).join(""))
        done()
      })
    JS
    settle
  end

  # Waits until the server's next render is on the page.
  def renders(*holders)
    holders = %w[gate-calls gate-framed-calls] if holders.empty?
    before = holders.to_h { |id| [id, render_of(id)] }
    yield
    wait("the next render never landed") { before.none? { |id, render| [nil, render].include?(render_of(id)) } }
    settle
  end

  def loaded
    wait("the page never came back") { render_of("gate-calls") && render_of("gate-framed-calls") }
    settle
  end

  def render_of(id) = @session.evaluate_script("document.getElementById('#{id}')?.dataset.render ?? null")

  def wait(problem)
    Timeout.timeout(10) { sleep 0.05 until yield }
  rescue Timeout::Error
    raise "calls path: #{problem}"
  end

  # Long enough for a call to run and its answer to be posted.
  def settle = sleep(0.3)

  def expect(step, wanted)
    found = @session.evaluate_script(READ)
    wrong = wanted.reject { |id, state| found[id] == state }
    return if wrong.empty?

    said = wrong.map { |id, state| "#{id} is #{found[id].inspect}, not #{state.inspect}" }
    @failures << "calls path: #{step}: #{said.join("; ")}"
  end
end
