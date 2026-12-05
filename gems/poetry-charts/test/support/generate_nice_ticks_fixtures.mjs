// Oracle-fixture generator for Geometry::NiceTicks: every expected value
// comes from the upstream source this gem vendors verbatim
// (vendor/d3-kernel/recharts), bundled here as the kernel's build bundles
// it, so the Ruby port is tested against the functions it was ported from.
//
//   node test/support/generate_nice_ticks_fixtures.mjs
//
// JSON has no infinity: one is written as the string "Infinity" or
// "-Infinity", and the Ruby test reads it back.
import { build } from "esbuild";
import { writeFileSync } from "node:fs";
import { fileURLToPath } from "node:url";

// The functions and the Decimal they compute with, in one bundle: a
// Decimal from anywhere else is a stranger to them.
const entry = 'export * from "./getNiceTickValues"; export { default as Decimal } from "decimal.js-light";';
const resolveDir = fileURLToPath(new URL("../../vendor/d3-kernel/recharts/util/scale", import.meta.url));
const bundle = await build({ stdin: { contents: entry, resolveDir, loader: "ts" }, bundle: true, format: "esm", write: false });
const upstream = await import(`data:text/javascript;base64,${Buffer.from(bundle.outputFiles[0].text).toString("base64")}`);
const { Decimal } = upstream;
const STEPS = { auto: upstream.getAdaptiveStep, snap125: upstream.getSnap125Step };
const INF = Infinity;

const out = {};

// --- the two entry points: [domain, tick count, allow decimals, mode] --------
const niceCases = [
  [[0, 44], 5, true, "auto"], [[-44, 0], 5, true, "auto"], [[-44, -1], 5, true, "auto"], [[1, 44], 5, true, "auto"],
  [[0, 44], 5, false, "auto"], [[0, 44], 1, true, "auto"], [[0.2, 0.9], 4, true, "auto"], [[12, 1234], 7, true, "auto"],
  [[-0.3, 0.3], 5, true, "auto"], [[1e-7, 5e-7], 4, true, "auto"], [[3, 97], 6, false, "auto"],
  [[INF, -100], 5, true, "auto"], [[100, -INF], 5, true, "auto"], [[-INF, INF], 3, true, "auto"], [[INF, -INF], 3, true, "auto"],
  [[0, 44], 5, true, "snap125"], [[-44, 0], 5, true, "snap125"], [[0, 9], 4, true, "snap125"], [[3, 97], 6, true, "snap125"],
  [[0, 0.7], 5, true, "snap125"], [[0, 44], 5, false, "snap125"], [[97, 3], 6, true, "snap125"],
];
out.nice_ticks = niceCases.map(([domain, count, allow, mode]) => ({
  domain, count, allow, mode, expected: upstream.getNiceTickValues(domain, count, allow, mode),
}));

const fixedCases = [
  [[0, 14], 5, true, "auto"], [[0, 14], 5, false, "auto"], [[0.6, 1.4], 2, false, "auto"], [[0, 4.4], 3, false, "auto"],
  [[14, 0], 5, true, "snap125"], [[14, 0], 5, false, "auto"], [[2.5, 7.5], 3, false, "auto"], [[-7.5, -2.5], 3, false, "auto"],
  [[0, 14], 1, true, "auto"], [[5, 5], 3, true, "auto"], [[5, 5], 3, false, "auto"], [[0.25, 0.75], 6, true, "auto"],
  [[-INF, 5], 3, true, "auto"], [[5, INF], 3, true, "auto"], [[INF, 5], 3, true, "auto"], [[5, -INF], 3, false, "auto"],
  [[0, 9], 4, false, "snap125"], [[-3, 3], 4, false, "auto"], [[5.5, 5.5], 3, false, "auto"],
];
out.fixed_domain_ticks = fixedCases.map(([domain, count, allow, mode]) => ({
  domain, count, allow, mode, expected: upstream.getTickValuesFixedDomain(domain, count, allow, mode),
}));

// --- the step functions: [rough step, allow decimals, correction factor] ------
const adaptiveCases = [
  ["0", true, 0], ["0", true, 1], ["-0.5", true, 0], ["0.5", true, 0], ["3.45687e9", true, 0], ["9.6341e-9", true, 0],
  ["16.6667", true, 0], ["16.6667", true, 1], ["16.6667", true, 2], ["1", true, 0], ["10", true, 0], ["0.05", true, 3],
  ["7.3", false, 0], ["0.3", false, 0], ["99.9", true, 1],
];
out.adaptive_step = adaptiveCases.map(([rough, allow, correction]) => ({
  rough, allow, correction, expected: upstream.getAdaptiveStep(new Decimal(rough), allow, correction).toNumber(),
}));

const snapCases = [
  ["0", true, 0], ["0", true, 1], ["-0.5", true, 0], ["1.0000000001", true, 0], ["1.5", true, 0], ["1.5", true, 1],
  ["5", true, 1], ["5", true, 5], ["7.3", true, 0], ["2.5", true, 3], ["0.03", true, 2], ["5", false, 1], ["0.3", false, 0],
  ["2", true, 9], ["250", true, 2],
];
out.snap125_step = snapCases.map(([rough, allow, correction]) => ({
  rough, allow, correction, expected: upstream.getSnap125Step(new Decimal(rough), allow, correction).toNumber(),
}));

// --- one value on its own: [value, tick count, allow decimals] ---------------
const singleCases = [
  [15.5, 5, true], [15.5, 5, false], [-15.5, 3, true], [150.25, 5, true], [0, 5, true], [0, 4, false], [0.05, 4, true],
  [-0.05, 4, true], [1, 3, true], [-1, 3, false], [0.5, 2, true], [7, 1, true], [0.999, 3, true], [1.001, 3, true],
];
out.single_value_ticks = singleCases.map(([value, count, allow]) => ({
  value, count, allow, expected: upstream.getTickOfSingleValue(value, count, allow),
}));

// --- the step and its bounds: [min, max, tick count, allow decimals, correction factor, mode] ---
// No case has both ends equal: the entry points answer that before they
// ask for a step, and a step of nothing has no bounds to agree on (the
// upstream divides by it, which its decimal library refuses for every
// pair but 0 and 0).
const stepCases = [
  [100, 200, 1, true, 0, "auto"], [-1e308, 1e308, 5, true, 0, "auto"], [0, 44, 5, true, 0, "auto"],
  [-44, 0, 5, true, 0, "auto"], [-44, -1, 5, true, 0, "auto"], [100, 200, 5, true, 0, "snap125"],
  [0, 44, 5, true, 2, "auto"], [3, 97, 6, false, 0, "auto"], [1, 44, 5, true, 0, "auto"],
];
out.calculate_step = stepCases.map(([min, max, count, allow, correction, mode]) => {
  const { step, tickMin, tickMax } = upstream.calculateStep(min, max, count, allow, correction, STEPS[mode]);
  return { min, max, count, allow, correction, mode, expected: [step.toNumber(), tickMin.toNumber(), tickMax.toNumber()] };
});

const endless = (key, value) => (typeof value === "number" && !Number.isFinite(value) ? String(value) : value);
writeFileSync(new URL("../fixtures/nice_ticks_fixtures.json", import.meta.url), `${JSON.stringify(out, endless, 2)}\n`);
console.log(`fixtures written: ${Object.entries(out).map(([key, cases]) => `${key} ${cases.length}`).join(", ")}`);
