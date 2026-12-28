# frozen_string_literal: true

require "test_helper"

# Code that takes the left and the right arrow key, or that follows a
# pointer across the page, asks which way the page is read: what comes next
# stands on the left under dir="rtl". This reads the JavaScript of every
# gem in the family, handler by handler, so one that forgets is caught in a
# file whose other handlers ask. What each does with the answer is held by
# its own test and by poetry-ui's browser proofs (text_sides_*).
#
# The two lists hold only code the direction means nothing to, each with
# why. A handler that ought to turn and does not is a defect: it is mended,
# never listed. Resizable and Combobox were once listed as "not turned
# yet", and the sweep that should have caught them passed.
class ReadingDirectionTest < Minitest::Test
  GEMS = File.expand_path("../gems", __dir__)

  # The handlers that name the two keys and do not ask.
  KEYS_ASK_NOTHING = {
    "poetry-charts/tooltip_controller.js keydown" => "a chart is drawn left to right whichever way the page is read",
    "poetry-charts/window_controller.js (top)" => "a chart is drawn left to right whichever way the page is read",
    "poetry-core/date_field_controller.js #onKeydown" => "goes by where each segment is drawn",
    "poetry-core/mask_controller.js (top)" => "moves a caret in text the mask writes left to right",
    "poetry-core/menu_controller.js #edgeNavigate" => "says which side was pressed; the menubar that hears it asks",
    "poetry-core/select_controller.js keydown" => "takes the keys to do nothing with them",
    "poetry-core/tree_controller.js (top)" => "names the arrows a chord leaves to the browser",
    "poetry-motion/swipe_cards_controller.js connect" => "throws the card to the side of the key"
  }.freeze

  # The files that read where a pointer stands across the page and do not ask.
  POINTER_ASKS_NOTHING = {
    "poetry-charts/tooltip_controller.js" => "a chart is drawn left to right whichever way the page is read",
    "poetry-charts/window_controller.js" => "a chart is drawn left to right whichever way the page is read",
    "poetry-core/context_menu_controller.js" => "opens at the point itself; the popper turns the side",
    "poetry-core/dialog_controller.js" => "asks whether the press is inside the box",
    "poetry-core/drawer_controller.js" => "is told the side of the window it opens from",
    "poetry-core/sensitive_input_controller.js" => "tells a key's click from a pointer's",
    "poetry-core/sidebar_controller.js" => "asks whether the press is inside the box",
    "poetry-motion/confetti_controller.js" => "starts at the point itself",
    "poetry-motion/dock_controller.js" => "measures how far the pointer is, to either side",
    "poetry-motion/drag.js" => "moves the element with the pointer",
    "poetry-motion/gesture.js" => "moves the element with the pointer",
    "poetry-motion/pointer.js" => "says where in the element the pointer is"
  }.freeze

  # A method's first line, at the depth a class writes its methods.
  METHOD = /^  (?!if|for|while|switch)(?:static |async |get |set )*(#?\w+)\(.*\) \{$/
  ASKS = /directionOf\(/

  # A controller with a handler that forgets beside one that asks.
  FORGETS_ONE = <<~JS
    const KEYS = ["Home", "End"]
    export default class extends Controller {
      // ArrowLeft in a comment is nobody's key.
      walk(event) {
        if (event.key === this.#back()) this.previous()
        if (event.key === "ArrowRight") this.next()
      }

      slide(event) {
        if (event.key === "ArrowRight") this.next()
      }

      #back() {
        return directionOf(this.element) === "rtl" ? "ArrowRight" : "ArrowLeft"
      }
    }
  JS

  def test_every_handler_of_the_left_and_right_arrow_keys_asks_the_reading_direction
    silent = sources.flat_map { |name, source| silent_handlers(source).map { |handler| "#{name} #{handler}" } }

    assert_equal KEYS_ASK_NOTHING.keys, silent.sort
  end

  def test_every_file_that_follows_a_pointer_across_the_page_asks_the_reading_direction
    silent = sources.select { |_name, source| source.include?("clientX") && !source.match?(ASKS) }

    assert_equal POINTER_ASKS_NOTHING.keys, silent.map(&:first).sort
  end

  def test_a_handler_that_forgets_is_caught_beside_one_that_asks
    assert_equal %w[slide], silent_handlers(FORGETS_ONE)
    assert_equal ["(top)", "slide"], silent_handlers(FORGETS_ONE.sub("Home", "ArrowLeft"))
  end

  private

  # The family's own JavaScript, by gem and file name, its comments left out.
  def sources
    Dir["#{GEMS}/*/app/javascript/**/*.js"].grep_v(%r{/vendor/}).sort.map do |file|
      gem = file.delete_prefix("#{GEMS}/")[%r{\A[^/]+}]
      ["#{gem}/#{File.basename(file)}", uncommented(File.read(file))]
    end
  end

  def uncommented(source) = source.gsub(%r{/\*.*?\*/}m, "").gsub(%r{(^|\s)//.*$}, "")

  # The methods of a source that name either key and neither ask the
  # direction nor call a method of the class that does; "(top)" stands for
  # what is written outside every method.
  def silent_handlers(source)
    bodies = methods_of(uncommented(source))
    bodies.select { |_name, body| body.match?(/Arrow(Left|Right)/) && !asks?(body, bodies) }.map(&:first).sort
  end

  def asks?(body, bodies)
    body.match?(ASKS) || body.scan(/this\.(#?\w+)/).flatten.any? { |name| bodies[name].to_s.match?(ASKS) }
  end

  def methods_of(source)
    inside = "(top)"
    source.each_line.with_object({}) do |line, bodies|
      inside = line[METHOD, 1] || inside
      (bodies[inside] ||= +"") << line
      inside = "(top)" if line.start_with?("  }")
    end
  end
end
