# frozen_string_literal: true

# P4, screens from a running app: a page of the host app, signed in as one
# of its users when the page needs one, read through Chrome at a breakpoint
# and compiled against the host's library plan by
# Poetry::Figma::ScreenCompiler, as script/screens/capture.rb does for a
# Poetry block. Runs inside the host, in its own process, so the page is the
# app's own: its layout, its data, its stylesheet.
#
#   bin/rails runner path/to/poetry-figma/script/screens/capture_page.rb /chats \
#     [--name chats] [--width 1440] [--user <id or email>] [--scheme light|dark] \
#     [--library path/to/plan.json] [--out dir]
#
# A dark page (.dark on <html>) is compiled against the dark default
# library (tmp/themes/default-dark), a light one against tmp/library.
#
# --user signs that user (by id or email) in through Warden's test mode (a Devise app), the
# way the host's system tests do; the session lives in this process only.
# The host's bundle needs cuprite (Chrome through its DevTools protocol).
#
# Writes, under poetry-figma/tmp/screens/<name>-<width>/ (or --out):
#   plan.json           the screen, with the variables, text styles and icons it uses
#   report.json         the components placed as instances, and those kept as layers with why
#   chrome/<name>.png   the page at 2x, for parity with Figma's export
require_relative "../../lib/poetry/figma"
require "capybara/cuprite"
require "fileutils"
require "rack"

FIGMA = File.expand_path("../..", __dir__)

def option(flag, default)
  index = ARGV.index(flag)
  index ? ARGV.slice!(index, 2).last : default
end

WIDTH = Integer(option("--width", "1440"))
LIBRARY = option("--library", nil)
USER = option("--user", nil)
# The color scheme the page is shown in: light unless asked, whatever the machine prefers.
SCHEME = option("--scheme", "light")
PATH = ARGV.shift || abort("capture_page.rb <path> [--name n] [--width 1440] [--user email] [--library plan.json]")
NAME = option("--name", PATH.delete_prefix("/").tr("/", "_").then { |name| name.empty? ? "home" : name })
OUT = option("--out", File.join(FIGMA, "tmp/screens/#{NAME}-#{WIDTH}"))
# Where Inter is kept: an app's push keeps it in its own tmp (bin/poetry figma capture), not in the gem.
FONTS_DIR = option("--fonts", File.join(FIGMA, "tmp/fonts"))

FileUtils.mkdir_p(File.join(OUT, "chrome"))
FONTS = Poetry::Figma::Fonts.install(FONTS_DIR)

# Icons say their name, so a screen's icons are the library's (in this process only).
if defined?(Poetry::Ui::Icon::Component)
  module PoetryFigmaIconName
    def render_in(...)
      super.to_s.sub("<svg", %(<svg data-icon="#{name}")).html_safe
    end
  end
  Poetry::Ui::Icon::Component.prepend(PoetryFigmaIconName)
end

# The library was drawn in Inter with motion off; so is the page.
PAGE_CSS = <<~CSS.freeze
  #{Poetry::Figma::Fonts.css("/pf/fonts")}
  :root { --font-sans: "Inter", sans-serif; }
  *, *::before, *::after { transition: none !important; animation: none !important; caret-color: transparent !important; }
  html, body { font-family: var(--font-sans); }
CSS

app = Rack::Builder.new do
  map("/pf/fonts") { run Rack::Files.new(FONTS) }
  run Rails.application
end.to_app
Capybara.register_driver(:poetry_figma_page) do |rack|
  Capybara::Cuprite::Driver.new(rack, window_size: [WIDTH, 900], headless: true, timeout: 60, process_timeout: 30)
end
Capybara.server = :puma, { Silent: true }
session = Capybara::Session.new(:poetry_figma_page, app)
browser = session.driver.browser
browser.page.command("Emulation.setEmulatedMedia",
                     features: [{ "name" => "prefers-reduced-motion", "value" => "reduce" },
                                { "name" => "prefers-color-scheme", "value" => SCHEME }])

# Signs the user in the way the host's own tests do: Warden's test mode in a
# Devise app; in an app on Rails' authentication generator, a session row and
# its signed session_id cookie, set in the browser before the visit.
if USER
  user = USER.match?(/\A\d+\z/) ? User.find(USER) : User.find_by!(email: USER)
  if defined?(Warden::Test::Helpers) || (begin
    require "warden"
    true
  rescue LoadError
    false
  end)
    Warden.test_mode!
    Object.new.extend(Warden::Test::Helpers).login_as(user, scope: :user)
  elsif user.class.reflect_on_association(:sessions)
    require "action_dispatch/testing/test_request"
    jar = ActionDispatch::TestRequest.create.cookie_jar
    jar.signed[:session_id] = user.sessions.create!.id
    session.visit("/up")
    browser.cookies.set(name: "session_id", value: jar[:session_id], domain: URI(session.current_url).host,
                        path: "/", httponly: true)
  else
    abort "--user: this app signs in neither through Warden nor with a sessions association"
  end
end

session.visit(PATH)
# A page without its stylesheet (a checkout whose Tailwind build was never
# run) still renders, unstyled, and its tokens would all read as black.
if browser.evaluate("getComputedStyle(document.documentElement).getPropertyValue('--background').trim()").to_s.empty?
  abort "#{PATH}: the page's stylesheet defines no Poetry tokens (--background); build the host's CSS first " \
        "(bin/rails tailwindcss:build)"
end
# A dark page (.dark on <html>) is drawn from the dark library, unless --library names one.
dark = browser.evaluate("document.documentElement.classList.contains('dark')")
library_path = LIBRARY || File.join(FIGMA, dark ? "tmp/themes/default-dark/plan.json" : "tmp/library/plan.json")
library = JSON.parse(File.read(library_path))
MODE = library.fetch("mode", "light")
THEME = library.fetch("theme")
warn "#{PATH}: the page is #{dark ? "dark" : "light"} and #{library_path} is #{MODE}" if dark != (MODE == "dark")
puts "#{PATH}: #{dark ? "dark" : "light"} page, library #{library_path}"
browser.execute("const style = document.createElement('style'); style.textContent = #{PAGE_CSS.to_json}; " \
                "document.head.append(style); document.fonts.load('16px Inter'); " \
                "document.fonts.load('500 16px Inter'); document.fonts.load('600 16px Inter')")
50.times do
  sleep 0.1
  break if browser.evaluate("document.fonts.check('16px Inter') && !!document.documentElement.dataset.poetryReady")
end
# A page that scrolls is read whole: the window grows to it, so what sits
# below the fold (and anything fixed) is where a full screenshot shows it.
height = browser.evaluate("Math.ceil(document.documentElement.scrollHeight)").to_i
browser.page.set_viewport(width: WIDTH, height: [height, 900].max, scale_factor: 2)
sleep 0.3
browser.execute("document.documentElement.setAttribute('data-pf-cell', #{NAME.to_json})")

token_names = Poetry::Figma::Tokens.color_names(File.read(File.join(Poetry::Core.root, "tokens/tokens.css")))
read = Poetry::Figma::Capture.new(browser.page).read(token_names.map { |entry| entry[:name] }, hidden: true)
root = read.fetch("cells").first.fetch("root")
browser.screenshot(path: File.join(OUT, "chrome", "#{NAME}.png"), selector: "body")
File.write(File.join(OUT, "facts.json"), JSON.generate(read))

probe = read.fetch("tokens")
color_collection = Poetry::Figma::Tokens.color_collection(token_names, probe.fetch("colors"), first: MODE)
compiler = Poetry::Figma::ScreenCompiler.new(
  library: library.fetch("components"), mode: MODE,
  colors: color_collection["variables"].to_h { |variable| [variable["name"], variable["values"]] },
  spacing: Poetry::Figma::Tokens.pixels(probe["spacing"]), radius: Poetry::Figma::Tokens.pixels(probe["radius"]),
  radius_names: Poetry::Figma::Tokens.radius_names(File.read(File.join(Poetry::Core.root, "tokens/tailwind-theme.css")))
)
tree = compiler.screen(root)
tree["name"] = NAME.tr("_", " ").capitalize

plan = Poetry::Figma::Plan.new(theme: THEME, poetry: Poetry::Figma::VERSION, mode: MODE)
plan.collection(color_collection)
plan.collection(Poetry::Figma::Tokens.size_collection(compiler.sizes))
plan.text_styles(compiler.text_styles)
plan.icons(compiler.icons)
plan.warnings(compiler.warnings.uniq)
plan.screen(id: "screen/#{NAME}@#{WIDTH}", name: "#{tree["name"]} · #{WIDTH}", width: WIDTH, tree: tree)
File.write(File.join(OUT, "plan.json"), plan.to_json)
report = { "path" => PATH, "placed" => compiler.placed.tally, "layers" => compiler.misses.tally,
           "warnings" => compiler.warnings.uniq }
File.write(File.join(OUT, "report.json"), JSON.pretty_generate(report))

puts "screen #{NAME} (#{PATH}) at #{WIDTH}x#{[height, 900].max}: #{compiler.placed.length} instances of " \
     "#{compiler.placed.uniq.length} components, #{compiler.misses.length} kept as layers"
compiler.placed.tally.sort.each { |name, count| puts "  instance  #{name} x#{count}" }
compiler.misses.tally.each { |why, count| puts "  layers    #{why} (x#{count})" }
Capybara.reset_sessions!
