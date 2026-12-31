// Time functions of a WebAssembly build: the reference's speed, to put next to the
// translated methods (scripts/breakdown.sh).
//
//   node time.mjs PROGRAM.wasm 'NAME ARGUMENT...'...
//
// Every case is a function name and its arguments. An argument ending in n is passed
// as a BigInt (for i64 parameters). Each case is called in a loop; the figure printed
// is nanoseconds per call, the minimum of seven runs. It includes the call from
// JavaScript into WebAssembly: time a case that does nothing to see how much that is.

import { readFileSync } from 'node:fs';

const [wasmPath, ...cases] = process.argv.slice(2);
if (!wasmPath || cases.length === 0) {
	console.error("usage: node time.mjs PROGRAM.wasm 'NAME ARGUMENT...'...");
	process.exit(2);
}
const { exports } = new WebAssembly.Instance(new WebAssembly.Module(readFileSync(wasmPath)));

function time(fn, args) {
	// Aim at runs of about 50 ms each: find how many calls that is first.
	let calls = 1000;
	for (;;) {
		const start = process.hrtime.bigint();
		for (let k = 0; k < calls; k++) fn(...args);
		const elapsed = Number(process.hrtime.bigint() - start);
		if (elapsed > 5e7 || calls >= 1e8) break;
		calls *= 4;
	}
	let best = Infinity;
	for (let run = 0; run < 7; run++) {
		const start = process.hrtime.bigint();
		for (let k = 0; k < calls; k++) fn(...args);
		best = Math.min(best, Number(process.hrtime.bigint() - start) / calls);
	}
	return best;
}

for (const text of cases) {
	const [name, ...words] = text.trim().split(/\s+/);
	const fn = exports[name];
	if (typeof fn !== 'function') {
		console.error(`no exported function ${name} in ${wasmPath}`);
		process.exit(1);
	}
	const args = words.map((word) => (word.endsWith('n') ? BigInt(word.slice(0, -1)) : Number(word)));
	console.log(`${time(fn, args).toFixed(2)} ns  ${text.trim()}`);
}
