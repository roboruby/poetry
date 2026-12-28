# frozen_string_literal: true

# The morph state gate's fields (rake test:morph_state), on a page of their
# own (/mgate/fields): those that draw what is typed into them, and a
# questionnaire. The picks cookie (a, b or c) is what the server has in
# them, and the question cookie names the question it opens.
#
# What a field draws and what it posts are one value: the person's while
# it differs from what the server rendered last, and the server's
# otherwise. A reset gives the server's last, a caret stays where it was,
# and none of it sends an event an app would take for the person's.
class PoetryMorphFields
  # What each field says, as one text: its value when all it is made of
  # agree, else each part with what it says.
  READ = <<~JS
    (() => {
      const agree = (parts) => {
        const said = Object.entries(parts).map(([name, value]) => [name, [value ?? ""].flat().join()])
        return new Set(said.map(([, value]) => value)).size === 1 ? said[0][1] : said.map((pair) => pair.join("=")).join(" ")
      }
      const posted = new FormData(document.getElementById("gate-fields"))
      const code = document.getElementById("gate-code").closest("[data-slot=input-otp-container]")
      const masked = (name) => {
        const field = document.getElementById("gate-" + name)
        return `${agree({ shown: field.value, posts: posted.get(name) })} raw ${field.dataset.raw}${field.hasAttribute("pattern") ? "" : " no pattern"}`
      }

      const quiz = document.querySelector("[data-controller~='poetry--core--questionnaire']")
      const answers = new FormData(quiz)
      const items = [...quiz.querySelectorAll("[data-slot=questionnaire-item]")]
      const names = (test) => items.filter(test).map((item) => item.dataset.name)
      const progress = quiz.querySelector("[data-slot=questionnaire-progress]")
      const buttons = [...quiz.querySelectorAll("[data-slot=questionnaire-actions] button")]
      const offered = (test) => buttons.filter(test).map((button) => button.textContent.trim())
      const taken = (name) => {
        const choices = [...items.find((item) => item.dataset.name === name).querySelectorAll("[data-slot=questionnaire-choice]")]
        const letters = (test) => choices.filter((choice) => test(choice, choice.querySelector("input"))).map((choice) => choice.querySelector("input").value)
        return agree({
          posts: answers.getAll(name).concat(answers.getAll(name + "[]")), checked: letters((choice, input) => input.checked),
          drawn: letters((choice) => choice.hasAttribute("data-checked")), notUndrawn: letters((choice) => !choice.hasAttribute("data-unchecked")),
          marked: letters((choice, input) => input.hasAttribute("data-checked")), notUnmarked: letters((choice, input) => !input.hasAttribute("data-unchecked"))
        })
      }
      const words = quiz.querySelector("[data-slot=questionnaire-input]")
      const invalid = names((item) => item.hasAttribute("data-invalid"))
      return {
        code: agree({ drawn: [...code.querySelectorAll("[data-slot=input-otp-slot]")].map((slot) => slot.textContent.trim()).join(""), posts: posted.get("code") }),
        phone: masked("phone"), day: masked("day"), post: masked("post"),
        steppers: [...document.querySelectorAll("#gate-fields button")].map((button) => button.getAttribute("aria-label")).join(),
        one: taken("one"), some: taken("some"),
        words: words.value + (words.hasAttribute("data-filled") === (words.value !== "") && words.hasAttribute("data-empty") === (words.value === "") ? "" : " drawn otherwise"),
        answered: names((item) => item.dataset.status === "answered").join(),
        skipped: names((item) => item.dataset.status === "skipped").join(),
        invalid: agree({
          marked: invalid, told: names((item) => !item.querySelector("[data-slot=questionnaire-error]").hidden),
          aria: names((item) => item.querySelector("[aria-invalid=true]"))
        }),
        question: agree({
          active: names((item) => item.hasAttribute("data-active")), shown: names((item) => !item.hidden), reached: names((item) => !item.inert),
          counted: ["one", "some", "words"][Number(progress.dataset.current) - 1], said: ["one", "some", "words"][Number(progress.textContent.match(/\\d/)[0]) - 1],
          aria: ["one", "some", "words"][Number(progress.getAttribute("aria-valuenow")) - 1]
        }),
        buttons: agree({
          shown: offered((button) => !button.hidden), reached: offered((button) => !button.inert && button.tabIndex === 0),
          told: offered((button) => button.getAttribute("aria-hidden") !== "true"), marked: offered((button) => button.hasAttribute("data-visible")),
          notHidden: offered((button) => !button.hasAttribute("data-hidden"))
        })
      }
    })()
  JS

  # Counts the morphs, and keeps the name of every event of a field.
  WATCH = <<~JS
    window.__mgateMorphs = 0; window.__mgateHeard = []
    document.addEventListener("turbo:morph", () => { window.__mgateMorphs += 1 })
    for (const type of ["input", "change", "poetry:otp:change", "poetry:otp:complete", "poetry:mask:change", "poetry:mask:complete",
                        "poetry:questionnaire:status-change", "poetry:questionnaire:item-change"]) {
      document.addEventListener(type, (event) => window.__mgateHeard.push(`${type} ${event.target.id || event.target.name}`))
    }
  JS

  DIGITS = { "a" => "1", "b" => "2", "c" => "3" }.freeze

  # What each field says when the server has a, b or c in it.
  RENDERED = DIGITS.to_h do |value, digit|
    pair = digit * 2
    [value, { "code" => digit * 4, "phone" => "(#{digit * 3}) #{digit * 3}-#{digit * 4} raw #{digit * 10}",
              "day" => "#{pair}/__ raw #{pair}", "post" => value == "c" ? "33-33 raw 3333" : " raw ",
              "steppers" => "Decrease Seats #{value},Increase Seats #{value}",
              "one" => value, "some" => value, "words" => value == "a" ? "" : value,
              "answered" => value == "a" ? "one,some" : "one,some,words", "skipped" => "", "invalid" => "" }]
  end.freeze

  # The question that is open, and the buttons it offers.
  OPEN = { "one" => "Next", "some" => "Previous,Skip,Next", "words" => "Previous,Skip,Submit" }
         .to_h { |name, buttons| [name, { "question" => name, "buttons" => buttons }] }.freeze

  def initialize(session)
    @session = session
    @failures = []
  end

  # @return [Array<String>] what went wrong, a line for each step
  def failures
    untouched
    kept
    changed_back
    agreed
    caret
    writing
    question
    opened_again
    skipped_and_refused
    refused_characters
    @failures
  ensure
    @session.execute_script("document.cookie = 'picks=a; path=/'; document.cookie = 'question=one; path=/'; " \
                            "document.cookie = 'code=; path=/'")
  end

  private

  def untouched
    %w[a b c].permutation(2) do |from, to|
      start(from)
      serve(to)
      expect("untouched, #{from} to #{to}", RENDERED[to].merge(OPEN["one"]))
      reset(to)
    end
  end

  def kept
    start("a")
    fill("b")
    mine = RENDERED["b"].merge("post" => "22-22 raw 2222", "steppers" => "Decrease Seats a,Increase Seats a")
    expect("as the person left it", mine)
    2.times do
      serve("a")
      expect("the person's, the server says the same again", mine)
    end
    serve("c")
    # Of several answers, each is the person's or the server's on its own.
    expect("the person's, the server says another",
           mine.merge("steppers" => RENDERED["c"]["steppers"], "some" => "b,c"))
    reset("c")
  end

  def changed_back
    start("a")
    fill("b")
    fill("a")
    expect("changed and changed back", RENDERED["a"])
    serve("c")
    expect("changed and changed back, then the server's", RENDERED["c"])
  end

  def agreed
    start("a")
    fill("c")
    serve("c")
    expect("the server came to agree", RENDERED["c"])
    serve("b")
    expect("the server came to agree, then says another", RENDERED["b"])
  end

  # A person in the middle of a field goes on where they were.
  def caret
    typed_on("code", "22", at: 1, shows: "272")
    typed_on("phone", "222222", at: 7, shows: "(222) 272-2___")
  end

  def typed_on(name, text, at:, shows:)
    start("a")
    type(name, text)
    place_caret(name, at)
    serve("a")
    caret_stands(name, at)
    serve("c")
    caret_stands(name, at)
    keyboard.type("7")
    settle
    shown = @session.evaluate_script("document.getElementById('gate-#{name}').value")
    @failures << "fields path: typed on, #{name} shows #{shown.inspect}, not #{shows.inspect}" if shown != shows
  end

  def caret_stands(name, place)
    found = @session.evaluate_script(<<~JS)
      (({ id, selectionStart, selectionEnd }) => [id, selectionStart, selectionEnd])(document.activeElement)
    JS
    return if found == ["gate-#{name}", place, place]

    @failures << "fields path: the caret of #{name} went to #{found.inspect}"
  end

  # A person writing the answer of a question they went to goes on too:
  # the server's markup holds that question closed.
  def writing
    start("a")
    2.times { press("Next") }
    @session.execute_script("document.querySelector('[name=words]').focus()")
    keyboard.type("bd", :left)
    serve("c")
    keyboard.type("c")
    settle
    expect("a person writing an answer", OPEN["words"].merge("words" => "bcd", "answered" => "one,some,words"))
  end

  # The question a person went to stays open; one the server opens lands
  # while they have gone nowhere.
  def question
    start("a")
    serve("a", question: "words")
    expect("the server opens another question", OPEN["words"])
    start("a")
    press("Next")
    expect("the person went on", OPEN["some"])
    %w[one words].each do |name|
      serve("a", question: name)
      expect("the person went on, the server opens #{name}", OPEN["some"])
    end
    press("Next")
    expect("the person goes on again", OPEN["words"])
  end

  # A reset goes back to the question the server opens the form on.
  def opened_again
    start("a")
    serve("a", question: "some")
    expect("the server opens the second question", OPEN["some"])
    press("Next")
    expect("the person went on from it", OPEN["words"])
    reset("a")
    expect("a reset after it", OPEN["some"])
    serve("a", question: "words")
    press("Previous")
    reset("a")
    expect("a reset after the server opened another", OPEN["words"])
  end

  # What the pattern refuses in the server's own code is no one's typing.
  def refused_characters
    start("a")
    { "12-3" => "123", "5678" => "5678", "ab" => "", "4321" => "4321" }.each do |code, taken|
      say_code(code)
      serve("a")
      expect("the server's code is #{code}", "code" => taken)
    end
    say_code("12-3")
    @session.visit("/mgate/fields")
    raise "fields path: the page never booted" unless @session.has_css?("html[data-poetry-ready]", wait: 10)

    @session.execute_script(WATCH)
    expect("arrived with 12-3", "code" => "123")
    say_code("5678")
    serve("a")
    expect("arrived with 12-3, then 5678", "code" => "5678")
    say_code("")
  end

  def say_code(code) = @session.execute_script("document.cookie = 'code=#{code}; path=/'")

  def skipped_and_refused
    start("b")
    @session.execute_script(<<~JS)
      for (const answer of document.querySelectorAll("[name=one], [name='some[]']")) {
        if (!answer.checked) continue
        answer.checked = false
        answer.dispatchEvent(new Event("change", { bubbles: true }))
      }
    JS
    press("Next")
    refused = { "one" => "", "answered" => "words", "invalid" => "one", **OPEN["one"] }
    expect("a question left empty", refused)
    serve("b")
    expect("a question left empty, the server says the same again", refused)
    @session.execute_script("document.querySelector('[name=\"one\"]').click()")
    press("Next")
    press("Skip")
    skipped = { "one" => "a", "some" => "", "answered" => "one,words", "skipped" => "some", "invalid" => "",
                **OPEN["words"] }
    expect("a question skipped", skipped)
    serve("b")
    expect("a question skipped, the server says the same again", skipped)
  end

  def start(value)
    cookies(value, "one")
    @session.visit("/mgate/fields")
    raise "fields path: the page never booted" unless @session.has_css?("html[data-poetry-ready]", wait: 10)

    @session.execute_script(WATCH)
    expect("arrived with #{value}", RENDERED[value].merge(OPEN["one"]))
  end

  def serve(value, question: "one")
    cookies(value, question)
    @session.execute_script("window.__mgateHeard = []; window.__mgateMorphs = 0; Turbo.session.refresh(location.href)")
    Timeout.timeout(10) { sleep 0.05 until @session.evaluate_script("window.__mgateMorphs") == 1 }
    settle
    told = @session.evaluate_script("window.__mgateHeard")
    @failures << "fields path: a render of #{value} sent #{told.inspect}" if told.any?
  end

  def press(name)
    @session.click_button(name)
  rescue Capybara::ElementNotFound
    @failures << "fields path: no #{name} button to press"
  end

  # The digits by the keyboard, over what is there, and the answers pressed.
  def fill(value)
    { "code" => 4, "phone" => 10, "day" => 2, "post" => 4 }.each do |name, length|
      type(name, name == "post" && value != "b" ? RENDERED[value]["post"].delete("^0-9")[0, 4] : DIGITS[value] * length)
    end
    @session.execute_script(<<~JS)
      document.activeElement.blur()
      document.querySelector("[name=one][value=#{value}]").click()
      for (const box of document.querySelectorAll("[name='some[]']")) if (box.checked !== (box.value === "#{value}")) box.click()
      const words = document.querySelector("[name=words]")
      words.value = #{RENDERED[value]["words"].to_json}
      words.dispatchEvent(new Event("input", { bubbles: true }))
    JS
    settle
  end

  def type(name, text)
    @session.execute_script("document.getElementById('gate-#{name}').focus()")
    settle
    @session.execute_script("document.activeElement.select()")
    keyboard.type(text.empty? ? :backspace : text)
    settle
  end

  def place_caret(name, place)
    @session.execute_script("document.getElementById('gate-#{name}').setSelectionRange(#{place}, #{place})")
    settle
  end

  # A reset reaches the fields, with the code's in hand, and the answers.
  def reset(value)
    @session.execute_script("document.getElementById('gate-code').focus()")
    settle
    @session.execute_script("window.__mgateHeard = []; document.getElementById('gate-fields').reset()")
    settle
    told = @session.evaluate_script("window.__mgateHeard")
    @failures << "fields path: a reset sent #{told.inspect}" if told.any?
    @session.execute_script("document.querySelector('[data-controller~=\"poetry--core--questionnaire\"]').reset()")
    settle
    expect("a reset, the server's last being #{value}", RENDERED[value])
  end

  def keyboard = @session.driver.browser.keyboard

  def cookies(picks, question)
    { picks: picks, question: question }.each do |name, value|
      @session.execute_script("document.cookie = '#{name}=#{value}; path=/'")
    end
  end

  # Two frames: a reset is answered one frame after it.
  def settle
    @session.evaluate_async_script("requestAnimationFrame(() => requestAnimationFrame(() => arguments[0]()))")
  end

  def expect(step, wanted)
    found = @session.evaluate_script(READ)
    wrong = wanted.reject { |name, state| found[name] == state }
    return if wrong.empty?

    said = wrong.map { |name, state| "#{name} is #{found[name].inspect}, not #{state.inspect}" }
    @failures << "fields path: #{step}: #{said.join("; ")}"
  end
end
