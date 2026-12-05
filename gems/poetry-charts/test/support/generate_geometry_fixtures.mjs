// Oracle-fixture generator for poetry-charts: every expected value comes
// from the REAL d3 modules (the exact packages recharts vendors), so the
// Ruby geometry port is tested against ground truth, not our own reading.
//
//   node test/support/generate_geometry_fixtures.mjs
//
// JSON has no NaN and no infinity: each is written by its name ("NaN",
// "Infinity", "-Infinity"), and both test suites read it back.
import { ticks, tickIncrement, tickStep } from "d3-array";
import { scaleLinear, scaleBand, scalePoint } from "d3-scale";
import {
  line, area, stack,
  curveLinear, curveNatural, curveStep, curveStepBefore, curveStepAfter, curveMonotoneX,
  stackOffsetNone, stackOffsetExpand, stackOffsetDiverging,
} from "d3-shape";
import { pathRound } from "d3-path";
import { writeFileSync } from "node:fs";

const out = {};

// --- d3-array ticks / tickIncrement / tickStep -----------------------------
const tickCases = [
  [0, 1, 10], [0, 1, 5], [0, 100, 10], [0, 97, 5], [-5, 95, 7], [1, 5, 5],
  [0, 14, 5], [-105, -25, 6], [0.001, 0.013, 5], [-1.5, 1.5, 4], [100, 200, 5],
  [200, 100, 5], [0, 0.000013202017268238587, 5], [5, 5, 5], [0, 10, 1],
  [1e6, 2e6, 8], [-0.5, 0.5, 10], [3, 97, 4],
  // a first tick that rounds to below the start, both ways round
  [0.22, 0.98, 5], [0.98, 0.22, 5],
  // fewer than two ticks asked for: no multiple of the step may fit
  [1, 9, 0.3], [1, 9, 0.5], [1, 9, 1], [1, 9, 1.5], [9, 1, 1.5],
  // a step that stands on each of the three thresholds
  [0, Math.sqrt(50), 1], [0, Math.sqrt(10), 1], [0, Math.sqrt(2), 1],
  // no ticks asked for, a span of nothing, an end that is no number
  [0, 1, 0], [0, 1, -1], [1, 0, 0], [5, 5, 0], [0, 0, 5], [0, Infinity, 5], [NaN, 1, 5],
];
out.ticks = tickCases.map(([a, b, c]) => ({ args: [a, b, c], expected: ticks(a, b, c) }));
out.tick_increment = tickCases.map(([a, b, c]) => ({ args: [a, b, c], expected: tickIncrement(a, b, c) }));
out.tick_step = tickCases.map(([a, b, c]) => ({ args: [a, b, c], expected: tickStep(a, b, c) }));

// --- scaleLinear: mapping + nice --------------------------------------------
const linearCases = [
  { domain: [0, 100], range: [0, 500], inputs: [0, 25, 50, 99.5, 100, 120, -10] },
  { domain: [0, 97], range: [250, 0], inputs: [0, 48.5, 97] },
  { domain: [-50, 50], range: [0, 300], inputs: [-50, 0, 13.7, 50] },
  { domain: [10, 10], range: [0, 100], inputs: [5, 10, 15] }, // degenerate
  { domain: [100, 0], range: [0, 400], inputs: [0, 25, 100] }, // descending
  // ends and inputs that are no round numbers: the last digit shows
  // which way the arithmetic was done
  { domain: [0.3, 97.7], range: [300, 5], inputs: [1.1, 13.7, 33.3, 77.77, 97.7, 120.5] },
  { domain: [-7.3, 41.9], range: [12.5, 587.5], inputs: [-7.3, 0, 3.3, 29.1, 41.9, 50] },
  { domain: [58.779, -61.558], range: [347.923, 140.257], inputs: [-69.852, 0.1, 13.7, 58.779] },
  { domain: [63.942, -65.455], range: [94.987, 190.722], inputs: [-29.525, 7.7, 41.3] },
  { domain: [94.595, -6.493], range: [452.104, 135.181], inputs: [-15.356, 3.3, 61.9] },
];
out.scale_linear = linearCases.map(({ domain, range, inputs }) => ({
  domain, range,
  expected: inputs.map((x) => [x, scaleLinear().domain(domain).range(range)(x)]),
}));

// the way back: [domain, range, outputs]
const invertCases = [
  { domain: [0, 100], range: [0, 500], outputs: [0, 125, 250, 600, -50] },
  { domain: [0, 97], range: [250, 0], outputs: [0, 121.25, 250, 300] },
  { domain: [100, 0], range: [0, 400], outputs: [0, 100, 400, 500] },
  { domain: [0, 100], range: [50, 50], outputs: [50, 60] }, // a range of no length
  { domain: [10, 10], range: [0, 100], outputs: [0, 50, 100] }, // a domain of no length
  { domain: [31.031, -39.037], range: [379.49, 597.529], outputs: [403.874, 500.5, 597.529] },
  { domain: [74.261, 68.797], range: [66.803, 282.232], outputs: [219.608, 100.1] },
  { domain: [63.942, -65.455], range: [94.987, 190.722], outputs: [302.698, 111.1] },
  { domain: [0.3, 97.7], range: [300, 5], outputs: [5, 17.3, 211.9, 300] },
  { domain: [-7.3, 41.9], range: [587.5, 12.5], outputs: [33.3, 401.7] },
];
out.scale_linear_invert = invertCases.map(({ domain, range, outputs }) => ({
  domain, range,
  expected: outputs.map((y) => [y, scaleLinear().domain(domain).range(range).invert(y)]),
}));

const niceCases = [
  { domain: [0, 97], count: 10 }, { domain: [0, 97], count: 5 },
  { domain: [0.201479, 0.996679], count: 10 }, { domain: [-5, 95], count: 7 },
  { domain: [132, 876], count: 10 }, { domain: [98, 102], count: 10 },
  { domain: [1.1, 10.9], count: 10 }, { domain: [123.456, 234.567], count: 4 },
  { domain: [97, 0], count: 10 }, // descending stays descending
  // a span of nothing, no ticks asked for, an end with no end: the
  // domain comes back as it went in
  { domain: [5, 5], count: 10 }, { domain: [0, 0], count: 10 }, { domain: [0, 97], count: 0 },
  { domain: [97, 0], count: 0 }, { domain: [0, Infinity], count: 5 }, { domain: [3, 3], count: 0 },
  // d3 gives the increment ten rounds to settle: the first settles on
  // the tenth and is extended, the next two would on the eleventh and
  // the twelfth and come back as they went in
  { domain: [398.943, 400.714], count: 1 }, { domain: [39.982, 40.081], count: 1 }, { domain: [3.997, 4.004], count: 1 },
];
out.scale_linear_nice = niceCases.map(({ domain, count }) => ({
  domain, count, expected: scaleLinear().domain(domain).nice(count).domain(),
}));

// nice + ticks together (the axis recipe)
out.nice_ticks_d3 = niceCases.map(({ domain, count }) => {
  const s = scaleLinear().domain(domain).nice(count);
  return { domain, count, expected: s.ticks(count) };
});

// --- scaleBand / scalePoint --------------------------------------------------
const bandCases = [
  { domain: ["a", "b", "c", "d"], range: [0, 400], paddingInner: 0, paddingOuter: 0, align: 0.5 },
  { domain: ["a", "b", "c", "d"], range: [0, 400], paddingInner: 0.2, paddingOuter: 0.1, align: 0.5 },
  { domain: ["Jan", "Feb", "Mar", "Apr", "May", "Jun"], range: [0, 552], paddingInner: 0.32, paddingOuter: 0.32, align: 0.5 },
  { domain: ["x"], range: [0, 100], paddingInner: 0.1, paddingOuter: 0.1, align: 0.5 },
  { domain: ["a", "b", "c"], range: [300, 0], paddingInner: 0.25, paddingOuter: 0.25, align: 0.5 }, // reversed range
  { domain: ["a", "b", "c"], range: [0, 300], paddingInner: 0.5, paddingOuter: 0, align: 0 },
];
out.scale_band = bandCases.map((c) => {
  const s = scaleBand().domain(c.domain).range(c.range)
    .paddingInner(c.paddingInner).paddingOuter(c.paddingOuter).align(c.align);
  return { ...c, expected: { step: s.step(), bandwidth: s.bandwidth(), positions: c.domain.map((v) => s(v)) } };
});

// bands rounded to whole pixels: [domain, range, inner, outer, align]
const roundCases = [
  { domain: ["a", "b", "c"], range: [0, 100], paddingInner: 0.3, paddingOuter: 0.2, align: 0.5 },
  { domain: ["a", "b", "c"], range: [100, 0], paddingInner: 0.3, paddingOuter: 0.2, align: 0.5 },
  { domain: ["a", "b", "c", "d", "e"], range: [0, 333], paddingInner: 0.15, paddingOuter: 0.4, align: 0.25 },
  { domain: ["a", "b"], range: [7.5, 96.25], paddingInner: 0, paddingOuter: 0, align: 1 },
];
out.scale_band_round = roundCases.map((c) => {
  const s = scaleBand().domain(c.domain).range(c.range).round(true)
    .paddingInner(c.paddingInner).paddingOuter(c.paddingOuter).align(c.align);
  return { ...c, expected: { step: s.step(), bandwidth: s.bandwidth(), positions: c.domain.map((v) => s(v)) } };
});
// one padding for both, as d3's padding() sets them
const paddedCases = [
  { domain: ["a", "b", "c", "d"], range: [0, 400], padding: 0.2, align: 0.5, round: false },
  { domain: ["a", "b", "c"], range: [0, 100], padding: 0.35, align: 0.2, round: true },
];
out.scale_band_padded = paddedCases.map((c) => {
  const s = scaleBand().domain(c.domain).range(c.range).round(c.round).padding(c.padding).align(c.align);
  return { ...c, expected: { step: s.step(), bandwidth: s.bandwidth(), positions: c.domain.map((v) => s(v)) } };
});

const pointCases = [
  { domain: ["a", "b", "c", "d"], range: [0, 300], padding: 0 },
  { domain: ["a", "b", "c", "d"], range: [0, 300], padding: 0.5 },
  { domain: ["Jan", "Feb", "Mar"], range: [10, 510], padding: 0.25 },
];
out.scale_point = pointCases.map((c) => {
  const s = scalePoint().domain(c.domain).range(c.range).padding(c.padding);
  return { ...c, expected: { step: s.step(), positions: c.domain.map((v) => s(v)) } };
});

// --- line / area paths --------------------------------------------------------
const CURVES = {
  linear: curveLinear, natural: curveNatural, step: curveStep,
  step_before: curveStepBefore, step_after: curveStepAfter, monotone_x: curveMonotoneX,
};
const pointSets = {
  simple: [[0, 80], [50, 30], [100, 55], [150, 10], [200, 70]],
  two: [[0, 10], [100, 90]],
  one: [[42, 42]],
  fractional: [[0, 66.666], [61.5, 12.345678], [123.25, 88.8], [200.125, 41.01]],
  wavy: [[0, 50], [40, 20], [80, 95], [120, 15], [160, 60], [200, 60], [240, 5]],
  // Runs that keep one direction, unevenly spaced: the only data a
  // monotone curve's tangents show on.
  rising: [[0, 0], [10, 20], [25, 50], [30, 70], [45, 80], [50, 95]],
  falling: [[0, 90], [20, 70], [30, 45], [60, 30], [70, 10]],
  // Upright steps: two points on one x, then three.
  cliff: [[0, 0], [10, 10], [10, 30], [20, 40], [20, 5], [30, 0]],
  wall: [[10, 0], [10, 20], [10, 40], [30, 40], [30, 60], [30, 80]],
  upright: [[10, 0], [10, 20], [30, 40]],
  // The same point twice running.
  repeat: [[0, 10], [50, 30], [50, 30], [100, 20], [100, 20]],
  three: [[0, 0], [10, 10], [30, 5]],
  // The point after the gap (index 2) stands where the one before it did.
  revisit: [[0, 10], [50, 30], [60, 99], [50, 30], [100, 20], [150, 5]],
  // A run that turns back to the left, through two upright steps.
  back: [[20, 0], [20, 20], [10, 40], [10, 60], [0, 80]],
};
out.line_paths = [];
for (const [setName, pts] of Object.entries(pointSets)) {
  for (const [curveName, curve] of Object.entries(CURVES)) {
    out.line_paths.push({
      points: setName, curve: curveName,
      expected: line().curve(curve)(pts),
    });
  }
}
// defined-gap: drop index 2
const gapDefined = (d, i) => i !== 2;
const GAPPED = ["wavy", "revisit", "three", "rising"];
out.line_paths_gap = GAPPED.flatMap((setName) => Object.entries(CURVES).map(([curveName, curve]) => ({
  points: setName, curve: curveName,
  expected: line().defined(gapDefined).curve(curve)(pointSets[setName]),
})));
out.point_sets = pointSets;

// areas: x = p[0], y1 = p[1], y0 = constant 120
out.area_paths = [];
for (const [setName, pts] of Object.entries(pointSets)) {
  for (const [curveName, curve] of Object.entries(CURVES)) {
    out.area_paths.push({
      points: setName, curve: curveName,
      expected: area().y0(120).y1((d) => d[1]).curve(curve)(pts),
    });
  }
}
out.area_paths_gap = GAPPED.flatMap((setName) => Object.entries(CURVES).map(([curveName, curve]) => ({
  points: setName, curve: curveName,
  expected: area().defined(gapDefined).y0(120).y1((d) => d[1]).curve(curve)(pointSets[setName]),
})));

// areas as they come: the baseline at 0 and the top at each point's y
out.area_paths_default = ["simple", "rising", "one"].flatMap((setName) => ["linear", "step", "monotone_x"].map((curveName) => ({
  points: setName, curve: curveName,
  expected: area().curve(CURVES[curveName])(pointSets[setName]),
})));
// areas whose top runs 10 to the right of their baseline (x1 = x + 10)
out.area_paths_x1 = ["simple", "rising"].flatMap((setName) => ["linear", "natural"].map((curveName) => ({
  points: setName, curve: curveName,
  expected: area().x0((d) => d[0]).x1((d) => d[0] + 10).y0(120).y1((d) => d[1]).curve(CURVES[curveName])(pointSets[setName]),
})));

// --- the curves driven verb by verb ---------------------------------------
// What a generator never does to a curve but a caller of one may: a line
// with no point, one point alone, a line after an area has ended, a
// third line inside one area, whole numbers for coordinates.
const VERBS = { area_start: "areaStart", area_end: "areaEnd", line_start: "lineStart", line_end: "lineEnd", point: "point" };
const lineOf = (points) => [["line_start"], ...points.map(([x, y]) => ["point", x, y]), ["line_end"]];
const SCRIPTS = {
  no_point: lineOf([]),
  one_point: lineOf([[5, 5]]),
  a_point_after_an_area: [["area_start"], ...lineOf([[0, 0], [10, 10]]), ...lineOf([[10, 20], [0, 20]]), ["area_end"],
    ...lineOf([[50, 50]])],
  three_lines_in_one_area: [["area_start"], ...lineOf([[0, 0], [10, 10]]), ...lineOf([[10, 20], [0, 20]]),
    ...lineOf([[30, 30], [40, 45]])],
  whole_numbers: lineOf(pointSets.rising),
  two_lines_after_an_area: [["area_start"], ...lineOf([[0, 0], [10, 10]]), ...lineOf([[10, 20], [0, 20]]), ["area_end"],
    ...lineOf([[50, 50], [60, 70]]), ...lineOf([[70, 70], [80, 90]])],
};
out.curve_scripts = Object.entries(SCRIPTS).flatMap(([scriptName, calls]) => Object.entries(CURVES).map(([curveName, curve]) => {
  const buffer = pathRound(3);
  const output = curve(buffer);
  for (const [verb, ...args] of calls) output[VERBS[verb]](...args);
  return { script: scriptName, curve: curveName, calls, expected: String(buffer) };
}));

// --- stack ---------------------------------------------------------------------
const stackData = [
  { month: "Jan", desktop: 186, mobile: 80, tablet: 40 },
  { month: "Feb", desktop: 305, mobile: 200, tablet: 60 },
  { month: "Mar", desktop: 237, mobile: 120, tablet: 0 },
  { month: "Apr", desktop: 73, mobile: 190, tablet: 30 },
];
const divergingData = [
  { m: "a", p: 5, q: -3, r: 2 },
  { m: "b", p: -2, q: 4, r: -1 },
  { m: "c", p: 0, q: 0, r: 3 },
];
const OFFSETS = { none: stackOffsetNone, expand: stackOffsetExpand, diverging: stackOffsetDiverging };
const serialize = (sz) => sz.map((s) => ({ key: s.key, index: s.index, points: s.map((p) => [p[0], p[1]]) }));
out.stack = Object.entries(OFFSETS).map(([name, offset]) => ({
  offset: name, keys: ["desktop", "mobile", "tablet"],
  expected: serialize(stack().keys(["desktop", "mobile", "tablet"]).offset(offset)(stackData)),
}));
out.stack_diverging = Object.entries(OFFSETS).map(([name, offset]) => ({
  offset: name, keys: ["p", "q", "r"],
  expected: serialize(stack().keys(["p", "q", "r"]).offset(offset)(divergingData)),
}));
out.stack_data = stackData;
out.stack_diverging_data = divergingData;

// Rows at the edges: a zero after a negative, a value that is not there
// (the middle key, then the first), a row that sums to nothing twice over.
const edgeData = [
  { p: 5, q: -3, r: 2 },
  { p: -2, q: 0, r: 1 },
  { p: 3, r: -1 },
  { p: 0, q: 0, r: 0 },
  { p: 2, q: -2, r: 0 },
  { q: 4, r: 1 },
];
out.stack_edge = Object.entries(OFFSETS).map(([name, offset]) => ({
  offset: name, keys: ["p", "q", "r"],
  expected: serialize(stack().keys(["p", "q", "r"]).offset(offset)(edgeData)),
}));
out.stack_edge_data = edgeData;
// a value read some other way than by its key: here, doubled
out.stack_value = Object.entries(OFFSETS).map(([name, offset]) => ({
  offset: name, keys: ["desktop", "mobile", "tablet"],
  expected: serialize(stack().keys(["desktop", "mobile", "tablet"]).value((d, key) => d[key] * 2).offset(offset)(stackData)),
}));

const named = (key, value) => (typeof value === "number" && !Number.isFinite(value) ? String(value) : value);
writeFileSync(new URL("../fixtures/geometry_fixtures.json", import.meta.url), JSON.stringify(out, named, 2));
console.log("fixtures written:", Object.keys(out).join(", "));
