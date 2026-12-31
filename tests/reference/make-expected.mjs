// Run the WebAssembly build of a test program and write down what it answers.
//
//   node make-expected.mjs PROGRAM.wasm PROGRAM.cases COUNT > PROGRAM.expected
//
// For every function listed in the .cases file, call it COUNT times with
// generated arguments and print one line per call:
//
//   name argument... result
//
// All numbers are unsigned decimals (a 32-bit -1 is 4294967295), which is how
// the translated Pharo methods take and answer them. The generator is seeded,
// so the same inputs come out on every run.

import { readFileSync } from 'node:fs';

const [wasmPath, casesPath, countText] = process.argv.slice(2);
if (!wasmPath || !casesPath || !countText) {
	console.error('usage: node make-expected.mjs PROGRAM.wasm PROGRAM.cases COUNT');
	process.exit(2);
}
const count = Number(countText);

// xorshift32: small, seeded, and the same everywhere.
let state = 0x9e3779b9;
function next32() {
	state ^= state << 13; state >>>= 0;
	state ^= state >>> 17;
	state ^= state << 5; state >>>= 0;
	return state;
}

// Values at the edges of the ranges come up often; uniform random ones rarely hit them.
const edges32 = [0, 1, 2, 0x7f, 0x80, 0xff, 0x7fff, 0x8000, 0xffff, 0x7fffffff, 0x80000000, 0xfffffffe, 0xffffffff];
// For 64 bits: around 2^31 and 2^32 (where 32-bit halves carry), around 2^60 (where Pharo's
// small integers end, on both sides of zero) and around 2^63 (the sign bit).
const edges64 = [];
for (const power of [31n, 32n, 59n, 60n, 61n, 62n, 63n]) {
	for (const delta of [-2n, -1n, 0n, 1n, 2n]) {
		edges64.push(BigInt.asUintN(64, (1n << power) + delta));
		edges64.push(BigInt.asUintN(64, -(1n << power) + delta));
	}
}
function argument(type) {
	const pick32 = () => (next32() % 4 === 0 ? edges32[next32() % edges32.length] : next32());
	if (type === 'i32') return BigInt(pick32());
	if (type === 'i64') {
		if (next32() % 4 === 0) return edges64[next32() % edges64.length];
		return (BigInt(pick32()) << 32n) | BigInt(pick32());
	}
	throw new Error(`unknown type ${type}`);
}

const toWasm = (type, value) => (type === 'i32' ? Number(BigInt.asIntN(32, value)) : BigInt.asIntN(64, value));
const fromWasm = (type, value) => (type === 'i32' ? BigInt(value >>> 0) : BigInt.asUintN(64, value));

// A program may call functions it does not contain (the rest of a kernel, say). Give each
// such import a stub that fails loudly, so that a call that reaches one is noticed.
const module = await WebAssembly.compile(readFileSync(wasmPath));
const imports = {};
for (const { module: from, name, kind } of WebAssembly.Module.imports(module)) {
	if (kind !== 'function') throw new Error(`cannot provide the imported ${kind} ${from}.${name}`);
	(imports[from] ??= {})[name] = () => {
		throw new Error(`the program called ${name}, which it does not contain`);
	};
}
const instance = await WebAssembly.instantiate(module, imports);
const lines = [];
for (const line of readFileSync(casesPath, 'utf8').split('\n')) {
	const text = line.replace(/#.*/, '').trim();
	if (!text) continue;
	const [left, resultType] = text.split('->').map((part) => part.trim());
	const [name, ...types] = left.split(/\s+/);
	const fn = instance.exports[name];
	if (!fn) throw new Error(`${name} is not exported by ${wasmPath}`);
	for (let i = 0; i < count; i++) {
		const args = types.map(argument);
		const result = fromWasm(resultType, fn(...args.map((value, index) => toWasm(types[index], value))));
		lines.push([name, ...args, result].join(' '));
	}
}
process.stdout.write(lines.join('\n') + '\n');
