// Run the native build of a test program, made by clang for the machine that runs
// the tests, and write down what it answers.
//
//   node make-native.mjs PROGRAM.c PROGRAM.cases COUNT OUT-DIRECTORY > PROGRAM.expected
//
// The format is the one of make-expected.mjs: one call per line, the function
// name, the arguments, the result, all unsigned decimals. This reference is used
// where WebAssembly cannot stand in for the real thing, which is floating point:
// the bits of a NaN are the processor's. Arguments of the types f64 and f32 hold
// the bits of a number. CLANG names the compiler (default: clang).

import { execFileSync, spawnSync } from 'node:child_process';
import { readFileSync, writeFileSync } from 'node:fs';
import { join, resolve } from 'node:path';
import { arch } from 'node:process';

const [sourcePath, casesPath, countText, directory] = process.argv.slice(2);
if (!sourcePath || !casesPath || !countText || !directory) {
	console.error('usage: node make-native.mjs PROGRAM.c PROGRAM.cases COUNT OUT-DIRECTORY');
	process.exit(2);
}
const count = Number(countText);

let state = 0x9e3779b9;
function next32() {
	state ^= state << 13; state >>>= 0;
	state ^= state >>> 17;
	state ^= state << 5; state >>>= 0;
	return state;
}
const next64 = () => (BigInt(next32()) << 32n) | BigInt(next32());
const oneOf = (list) => list[next32() % list.length];

// The formats: width of the fraction and of the exponent.
const formats = { f64: { fraction: 52n, exponent: 11n }, f32: { fraction: 23n, exponent: 8n } };

function edgesOf({ fraction, exponent }) {
	const top = (1n << exponent) - 1n;
	const bias = top >> 1n;
	const pack = (biased, rest) => (biased << fraction) | rest;
	const all = (1n << fraction) - 1n;
	const quiet = 1n << (fraction - 1n);
	const positive = [
		0n, // zero
		1n, 2n, all, // subnormals
		pack(1n, 0n), pack(1n, 1n), // smallest normals
		pack(top - 1n, all), // the largest number
		pack(top, 0n), // infinity
		pack(top, quiet), pack(top, quiet | 5n), pack(top, quiet | all), // quiet NaNs
		pack(top, 1n), pack(top, quiet >> 1n), // signaling NaNs
	];
	// Around halves and one, and around the powers of two where integers of
	// 8, 16, 32 and 64 bits end and where a number has no fraction any more.
	for (const power of [-2n, -1n, 0n, 1n, 2n, 7n, 8n, 16n, 23n, 24n, 31n, 32n, 52n, 53n, 54n, 63n, 64n]) {
		const biased = bias + power;
		if (biased <= 0n || biased >= top) continue;
		const at = pack(biased, 0n);
		positive.push(at - 2n, at - 1n, at, at + 1n, at + 2n, at | (1n << (fraction - 1n)), at | (1n << (fraction - 2n)));
	}
	const sign = 1n << (fraction + exponent);
	return positive.concat(positive.map((value) => value | sign));
}
const edges = { f64: edgesOf(formats.f64), f32: edgesOf(formats.f32) };

// The values where something special happens, each with both signs. A function of one or
// two numbers gets every one of them, and every pair, before the generated inputs.
function specialsOf({ fraction, exponent }) {
	const top = (1n << exponent) - 1n;
	const bias = top >> 1n;
	const pack = (biased, rest) => (biased << fraction) | rest;
	const all = (1n << fraction) - 1n;
	const quiet = 1n << (fraction - 1n);
	const positive = [
		0n, 1n, pack(0n, all), pack(1n, 0n), pack(top - 1n, all), pack(top, 0n),
		pack(top, quiet), pack(top, quiet | 5n), pack(top, 1n), pack(top, quiet >> 1n),
		pack(bias - 1n, 0n), pack(bias, 0n), pack(bias, quiet), pack(bias + 1n, quiet >> 1n),
		pack(bias + fraction, all), pack(bias + fraction + 1n, 0n), pack(bias + fraction + 1n, 1n),
		pack(bias + 31n, 0n), pack(bias + 63n, 0n),
	];
	const sign = 1n << (fraction + exponent);
	return positive.concat(positive.map((value) => value | sign));
}
const specials = { f64: specialsOf(formats.f64), f32: specialsOf(formats.f32) };

function combinations(types) {
	if (types.length > 2 || !types.every((type) => type in formats)) return [];
	return types.reduce((lists, type) => lists.flatMap((list) => specials[type].map((value) => [...list, value])), [[]]);
}

// A number near one, with few fraction bits: sums cancel, halves and ties happen,
// and quotients are sometimes exact.
function small(format) {
	const { fraction, exponent } = format;
	const bias = (1n << (exponent - 1n)) - 1n;
	const sign = BigInt(next32() & 1) << (fraction + exponent);
	const biased = bias + BigInt(next32() % 8) - 2n;
	const rest = (BigInt(next32() % 16) << (fraction - 4n)) | BigInt(next32() % 4 === 0 ? next32() % 4 : 0);
	return sign | (biased << fraction) | rest;
}

let previous = 0n;
function number(type) {
	const format = formats[type];
	const width = format.fraction + format.exponent + 1n;
	const mask = (1n << width) - 1n;
	const choice = next32() % 8;
	let value;
	if (choice < 2) value = oneOf(edges[type]);
	else if (choice < 4) value = small(format);
	else if (choice === 4) value = (previous ^ BigInt(next32() % 8)) & mask; // close to the last one
	else if (choice === 5) {
		// A moderate exponent: what programs compute with.
		const bias = (1n << (format.exponent - 1n)) - 1n;
		const biased = bias + BigInt(next32() % 140) - 70n;
		value = (next64() & ((1n << format.fraction) - 1n)) | (biased << format.fraction) | (BigInt(next32() & 1) << (width - 1n));
	} else value = next64() & mask;
	previous = value;
	return value;
}

const edges32 = [0, 1, 2, 0x7f, 0x80, 0xff, 0x7fff, 0x8000, 0xffff, 0xffffff, 0x1000000, 0x1000001, 0x7fffff7f, 0x7fffffc0, 0x7fffffff, 0x80000000, 0x80000001, 0xffffff7f, 0xfffffffe, 0xffffffff];
const edges64 = [];
for (const power of [24n, 31n, 32n, 52n, 53n, 54n, 60n, 62n, 63n]) {
	for (const delta of [-3n, -2n, -1n, 0n, 1n, 2n, 3n]) {
		edges64.push(BigInt.asUintN(64, (1n << power) + delta));
		edges64.push(BigInt.asUintN(64, -(1n << power) + delta));
	}
}
// Where rounding to 53 or 24 bits is a tie.
for (const low of [0x400n, 0xc00n, 0x401n, 0x3ffn]) edges64.push((1n << 63n) | low, (1n << 62n) | low);

function argument(type) {
	if (type === 'i32') return BigInt(next32() % 4 === 0 ? oneOf(edges32) : next32());
	if (type === 'i64') {
		const choice = next32() % 4;
		if (choice === 0) return oneOf(edges64);
		if (choice === 1) return next64() >> BigInt(next32() % 64);
		return next64();
	}
	if (type in formats) return number(type);
	throw new Error(`unknown type ${type}`);
}

const cases = readFileSync(casesPath, 'utf8').split('\n')
	.map((line) => line.replace(/#.*/, '').trim())
	.filter(Boolean)
	.map((line) => {
		const [left, resultType] = line.split('->').map((part) => part.trim());
		const [name, ...types] = left.split(/\s+/);
		return { name, types, resultType };
	});

const inputs = [];
cases.forEach(({ types }, index) => {
	const first = combinations(types);
	for (const args of first) inputs.push([index, ...args].join(' '));
	for (let i = first.length; i < count; i++) inputs.push([index, ...types.map(argument)].join(' '));
});

// A C program that reads one call per line and prints it with its result.
const calls = cases.map(({ name, types }, index) =>
	`case ${index}: printf("${name}${' %llu'.repeat(types.length)} %llu\\n", ${types.map((_, i) => `a[${i}], `).join('')}(unsigned long long)${name}(${types.map((_, i) => `a[${i}]`).join(', ')})); break;`);
const driver = join(directory, 'driver.c');
writeFileSync(driver, `#include <stdio.h>
#include <stdlib.h>
#include "${resolve(sourcePath)}"
int main(void)
{
	static char line[256];

	while (fgets(line, sizeof line, stdin)) {
		char *at = line;
		int which = (int)strtoull(at, &at, 10);
		unsigned long long a[4];

		for (int i = 0; i < 4; i++)
			a[i] = strtoull(at, &at, 10);
		switch (which) {
		${calls.join('\n\t\t')}
		}
	}
	return 0;
}
`);
const program = join(directory, 'driver');
// -ffp-contract=off: a * b + c stays two operations, as in the bitcode the translator
// reads. On x86_64 the instructions for rounding and fused multiply-add are asked for,
// or the C library would do them.
const machine = arch === 'x64' ? ['-march=x86-64-v3'] : [];
execFileSync(process.env.CLANG || 'clang', ['-O2', '-ffp-contract=off', '-fno-strict-overflow', '-fno-strict-aliasing', ...machine, driver, '-o', program, '-lm'], { stdio: 'inherit' });
const run = spawnSync(program, { input: inputs.join('\n') + '\n', maxBuffer: 1 << 30 });
if (run.status !== 0) throw new Error(`the reference program ended with ${run.status}`);
process.stdout.write(run.stdout);
