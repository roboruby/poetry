# frozen_string_literal: true

# The live-renderer parity fixtures: render each streaming-trio
# case TWICE on the server (dataset A and dataset B) and commit both. The
# vitest suite loads render A, applies the client renderer with dataset B,
# and compares every geometry attribute against render B - so the kernel
# renderer is proven byte-equal to the Ruby engine, the same discipline as
# the geometry fixtures.
LIVE_DATA_A = [
  { month: "January", desktop: 186, mobile: 80 },
  { month: "February", desktop: 305, mobile: 200 },
  { month: "March", desktop: 237, mobile: 120 },
  { month: "April", desktop: 73, mobile: 190 },
  { month: "May", desktop: 209, mobile: 130 },
  { month: "June", desktop: 214, mobile: 140 }
].freeze

LIVE_DATA_B = [
  { month: "January", desktop: 94.5, mobile: 170 },
  { month: "February", desktop: 168, mobile: 60 },
  { month: "March", desktop: 312, mobile: 220 },
  { month: "April", desktop: 141, mobile: 90.25 },
  { month: "May", desktop: 88, mobile: 210 },
  { month: "June", desktop: 260, mobile: 100 }
].freeze

# The line case's B set grows the window and drops a point - exercises
# the reconcile-by-clone path (ticks, dots, active dots) and the gap.
LIVE_LINE_B = (LIVE_DATA_B.map(&:dup).tap { |rows| rows[2][:mobile] = nil } +
               [{ month: "July", desktop: 199, mobile: 155 }]).freeze

LIVE_CONFIG = {
  desktop: { label: "Desktop", color: "var(--chart-1)" },
  mobile: { label: "Mobile", color: "var(--chart-2)" }
}.freeze

# The fit cases' horizontal bars: names long enough that the category
# strip a phone-width chart may take (40% of 343) cuts them, where the
# 640-wide first paint does not.
# Drawn as vertical bars, the same names are cut to the band under each
# bar at the phone size and in the 640-wide first paint, and kept whole
# at the wide one.
FIT_NAMES = [
  { name: "Collins, Norris and Nelson", desktop: 186 },
  { name: "Ortiz Group", desktop: 305 },
  { name: "Hayes, Bailey and Romero Partners", desktop: 237 },
  { name: "Ward Ltd", desktop: 73 }
].freeze

# The sizes the fit cases are laid out at: a phone-width card (343 wide,
# the 200px floor) and a wide desktop column.
FIT_PHONE = { "width" => 343, "height" => 200 }.freeze
FIT_WIDE = { "width" => 900, "height" => 506 }.freeze

namespace :live do
  desc "Regenerate test/fixtures/live_fixtures.json from the Ruby engine"
  task :fixtures do
    poetry_charts_boot!
    require "json"
    require "nokogiri"

    # A view with a request, as a page render has: the chart frame asks it
    # for the style nonce (none here, where the host sets no policy).
    controller = ApplicationController.new
    controller.request = ActionDispatch::TestRequest.create
    view = controller.view_context

    build = lambda do |component, &slots|
      html = view.render(component, &slots)
      doc = Nokogiri::HTML5.fragment(html)
      frame = doc.at_css("div[data-chart] > div")
      payload = frame.at_css('script[data-slot="chart-live-payload"]')
      { "frame" => frame.to_html, "payload" => payload && JSON.parse(payload.text) }
    end

    area = lambda do |data|
      build.call(Poetry::Charts::AreaChart::Component.new(
                   data: data, config: LIVE_CONFIG, id: "live-a", live: true,
                   margin: { left: 12, right: 12 }
                 )) do |chart|
        chart.with_grid
        chart.with_x_axis(data_key: :month)
        chart.with_area(data_key: :mobile, stack: :a)
        chart.with_area(data_key: :desktop, stack: :a)
        chart.with_tooltip
      end
    end

    line = lambda do |data|
      build.call(Poetry::Charts::LineChart::Component.new(
                   data: data, config: LIVE_CONFIG, id: "live-l", live: true
                 )) do |chart|
        chart.with_grid
        chart.with_x_axis(data_key: :month)
        chart.with_y_axis(tick_count: 3)
        chart.with_line(data_key: :desktop, curve: :monotone_x, dots: true)
        chart.with_line(data_key: :mobile, curve: :linear, dots: true)
        chart.with_tooltip
      end
    end

    bar = lambda do |data|
      build.call(Poetry::Charts::BarChart::Component.new(
                   data: data, config: LIVE_CONFIG, id: "live-b", live: true
                 )) do |chart|
        chart.with_grid
        chart.with_x_axis(data_key: :month)
        chart.with_y_axis(tick_count: 3)
        chart.with_bar(data_key: :desktop, radius: 4)
        chart.with_bar(data_key: :mobile, radius: 4)
        chart.with_tooltip
      end
    end

    bar_horizontal = lambda do |data|
      build.call(Poetry::Charts::BarChart::Component.new(
                   data: data, config: LIVE_CONFIG, id: "live-bh", live: true,
                   orientation: :horizontal
                 )) do |chart|
        chart.with_grid(vertical: true, horizontal: false)
        chart.with_y_axis(data_key: :month)
        chart.with_bar(data_key: :desktop, radius: [0, 4, 4, 0])
        chart.with_tooltip
      end
    end

    cases = [
      ["area_stacked", area, LIVE_DATA_B],
      ["line_dots_window", line, LIVE_LINE_B],
      ["bar_grouped", bar, LIVE_DATA_B],
      ["bar_horizontal", bar_horizontal, LIVE_DATA_B]
    ].map do |name, builder, data_b|
      a = builder.call(LIVE_DATA_A)
      b = builder.call(data_b)
      {
        "name" => name,
        "frame_a" => a["frame"],
        "payload" => a["payload"],
        "data_b" => data_b.map { |row| row.transform_keys(&:to_s) },
        "frame_b" => b["frame"]
      }
    end

    # The fit cases: the server's first paint (640 x 360) laid out by the
    # client at a measured size must equal the server rendering the same
    # chart at that size - the formatted ticks, the value labels, the
    # cursor, the reveal and the horizontal strip included. The live one
    # also carries dataset B: a live update lands at the measured size.
    fit_area = lambda do |size, data = LIVE_DATA_A|
      build.call(Poetry::Charts::AreaChart::Component.new(
                   data: data, config: LIVE_CONFIG, id: "fit-a", fit: true, **size,
                   margin: { left: 12, right: 12 }
                 )) do |chart|
        chart.with_grid
        chart.with_x_axis(data_key: :month, tick_formatter: ->(v) { v[0, 3] })
        chart.with_y_axis(tick_count: 4, tick_formatter: ->(v) { "#{v.to_i} visits" })
        chart.with_area(data_key: :mobile, stack: :a)
        chart.with_area(data_key: :desktop, stack: :a)
        chart.with_tooltip
      end
    end

    fit_line = lambda do |size, data = LIVE_DATA_A|
      build.call(Poetry::Charts::LineChart::Component.new(
                   data: data, config: LIVE_CONFIG, id: "fit-l", fit: true, **size,
                   margin: { top: 24 }
                 )) do |chart|
        chart.with_grid(vertical: true)
        chart.with_x_axis(data_key: :month, tick_formatter: ->(v) { v[0, 3].upcase })
        chart.with_line(data_key: :desktop, curve: :monotone_x, dots: true, labels: true)
        chart.with_line(data_key: :mobile, curve: :linear, dots: true, dot_style: :hollow)
        chart.with_tooltip
      end
    end

    fit_bar = lambda do |size, data = LIVE_DATA_A|
      build.call(Poetry::Charts::BarChart::Component.new(
                   data: data, config: LIVE_CONFIG, id: "fit-b", fit: true, **size,
                   margin: { top: 20 }
                 )) do |chart|
        chart.with_grid
        chart.with_x_axis(data_key: :month, tick_formatter: ->(v) { v[0, 3] })
        chart.with_y_axis(tick_count: 3, tick_formatter: ->(v) { "#{v.to_i}k" })
        chart.with_bar(data_key: :desktop, radius: 4, labels: true)
        chart.with_bar(data_key: :mobile, radius: 4)
        chart.with_tooltip
      end
    end

    fit_bar_horizontal = lambda do |size, data = FIT_NAMES|
      build.call(Poetry::Charts::BarChart::Component.new(
                   data: data, config: LIVE_CONFIG, id: "fit-bh", fit: true, **size,
                   orientation: :horizontal, margin: { right: 40 }
                 )) do |chart|
        chart.with_grid(vertical: true, horizontal: false)
        chart.with_y_axis(data_key: :name, tick_formatter: lambda(&:upcase))
        chart.with_bar(data_key: :desktop, radius: [0, 4, 4, 0], labels: true)
        chart.with_tooltip
      end
    end

    fit_bar_names = lambda do |size, data = FIT_NAMES|
      build.call(Poetry::Charts::BarChart::Component.new(
                   data: data, config: LIVE_CONFIG, id: "fit-bn", fit: true, **size
                 )) do |chart|
        chart.with_grid
        chart.with_x_axis(data_key: :name)
        chart.with_bar(data_key: :desktop, radius: 4)
        chart.with_tooltip
      end
    end

    fit_live = lambda do |size, data = LIVE_DATA_A|
      build.call(Poetry::Charts::LineChart::Component.new(
                   data: data, config: LIVE_CONFIG, id: "fit-ll", fit: true, live: true, **size
                 )) do |chart|
        chart.with_grid
        chart.with_x_axis(data_key: :month)
        chart.with_y_axis(tick_count: 3)
        chart.with_line(data_key: :desktop, dots: true)
        chart.with_line(data_key: :mobile, curve: :step)
        chart.with_tooltip
      end
    end

    first_paint = { width: 640, height: 360 }
    fit_cases = [
      ["fit_area_phone", fit_area, FIT_PHONE, nil],
      ["fit_area_wide", fit_area, FIT_WIDE, nil],
      ["fit_line_phone", fit_line, FIT_PHONE, nil],
      ["fit_bar_wide", fit_bar, FIT_WIDE, nil],
      ["fit_bar_horizontal_phone", fit_bar_horizontal, FIT_PHONE, nil],
      ["fit_bar_horizontal_wide", fit_bar_horizontal, FIT_WIDE, nil],
      ["fit_bar_names_phone", fit_bar_names, FIT_PHONE, nil],
      ["fit_bar_names_wide", fit_bar_names, FIT_WIDE, nil],
      ["fit_live_line_phone", fit_live, FIT_PHONE, LIVE_LINE_B]
    ].map do |name, builder, size, data_b|
      a = builder.call(first_paint)
      sized = size.transform_keys(&:to_sym)
      b = data_b ? builder.call(sized, data_b) : builder.call(sized)
      {
        "name" => name,
        "frame_a" => a["frame"],
        "payload" => a["payload"],
        "size" => size,
        "data_b" => data_b&.map { |row| row.transform_keys(&:to_s) },
        "frame_b" => b["frame"]
      }.compact
    end
    cases.concat(fit_cases)

    path = Poetry::Charts.root.join("test/fixtures/live_fixtures.json")
    File.write(path, JSON.pretty_generate({ "cases" => cases }))
    puts "live fixtures written: #{cases.map { |c| c["name"] }.join(", ")}"
  end
end
