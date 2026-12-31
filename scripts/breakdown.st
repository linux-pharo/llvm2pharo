"Where the time goes in translated code. See scripts/breakdown.sh.
Every figure is the minimum of five runs, after two runs to let the JIT compile the method."
| machine out benchClass bench sources report loops variants |
out := Stdio stdout.
machine := (L2PModuleCompiler compileFile: (L2PFixtures bitcodeNamed: 'basics')) new.
benchClass := (Object << #L2PBreakdown) slots: { #memory }; package: 'LLVM2Pharo-Breakdown'; install.
sources := OrderedCollection new.
sources add: 'setUp memory := ByteArray new: 4096'.
sources add: 'id: x ^ x'.
sources add: 'nop: a _: b ^ a'.
sources add: 'call: r _: s _: a _: b times: n | i y | i := 0. [ i < n ] whileTrue: [ y := r perform: s with: a with: b. i := i + 1 ]. ^ y'.
sources add: 'call: r _: s _: a _: b _: c times: n | i y | i := 0. [ i < n ] whileTrue: [ y := r perform: s with: a with: b with: c. i := i + 1 ]. ^ y'.
sources add: 'callWithArray: r _: s _: arguments times: n | i y | i := 0. [ i < n ] whileTrue: [ y := r perform: s withArguments: arguments. i := i + 1 ]. ^ y'.
"Small loops. Each is: i := 0. y := 1. [ i < n ] whileTrue: [ BODY i := i + 1 ]. The label says what the body isolates."
loops := {
	'empty loop' -> ''.
	'temporary + constant (inlined)' -> 'y := y + 3.'.
	'temporary bitAnd: constant (inlined)' -> 'y := i bitAnd: 16rFFFF.'.
	'temporary + temporary (a send), bitAnd: constant' -> 'y := y + i bitAnd: 16rFFFFFFFF.'.
	'* constant (a send)' -> 'y := i * 31.'.
	'bitShift: -7 (a send)' -> 'y := i bitShift: -7.'.
	'bitShift: 3 (a send)' -> 'y := i bitShift: 3.'.
	'// 128 (a send)' -> 'y := i // 128.'.
	'bitXor: (a send)' -> 'y := i bitXor: 12345.'.
	'xor as (a bitOr: b) - (a bitAnd: b), inlined' -> 'y := (i bitOr: 12345) - (i bitAnd: 12345).'.
	'shift left by 3 as three additions' -> 'y := i + i. y := y + y. y := y + y.'.
	'* 31 as five additions and a subtraction' -> 'y := i + i. y := y + y. y := y + y. y := y + y. y := y + y. y := y - i.'.
	'one store to a temporary' -> 'y := i.'.
	'four stores, three reloads' -> 'a := i. b := a. c := b. y := c.'.
	'compare and jump' -> 'i < 5 ifTrue: [ y := 1 ].'.
	'compare, store the Boolean, jump on it' -> 'a := i < 5. a ifTrue: [ y := 1 ].'.
	'send to self (one argument)' -> 'y := self id: i.'.
	'perform:with:' -> 'y := self perform: #id: with: i.'.
	'load 8 bits' -> 'y := memory uint8AtOffset: 16.'.
	'load 32 bits' -> 'y := memory uint32AtOffset: 16.'.
	'load 64 bits' -> 'y := memory uint64AtOffset: 16.'.
	'store 8 bits' -> 'memory uint8AtOffset: 16 put: 7.'.
	'store 32 bits' -> 'memory uint32AtOffset: 16 put: i.'.
	'32 x 32 multiply, product beyond 2^60' -> 'y := (i + 16rF0000000) * 16r9E3779B1 bitAnd: 16rFFFFFFFF.'.
	'32 x 16 multiply in 16-bit halves' -> 'y := ((i bitAnd: 16rFFFF) * 40503) + ((((i bitShift: -16) * 40503) bitAnd: 16rFFFF) bitShift: 16) bitAnd: 16rFFFFFFFF.'.
	'-1 + i, 64-bit value kept signed' -> 'y := -1 + i.'.
	'large: 2^64-1 + i, wrapped (-1 + i kept unsigned)' -> 'y := 16rFFFFFFFFFFFFFFFF + i bitAnd: 16rFFFFFFFFFFFFFFFF.'.
	'large: 64-bit multiply' -> 'y := 16rFEDCBA9876543210 * 16r123456789ABCDEF7.'.
	'large: 64-bit multiply, wrapped' -> 'y := 16rFEDCBA9876543210 * 16r123456789ABCDEF7 bitAnd: 16rFFFFFFFFFFFFFFFF.'.
	'large: shift right' -> 'y := 16rFEDCBA9876543210 bitShift: -3.'.
	'large: bitXor:' -> 'y := 16rFEDCBA9876543210 bitXor: 16r123456789ABCDEF7.' }.
loops doWithIndex: [ :each :index |
	sources add: 'loop' , index printString , ': n | i y a b c | i := 0. y := 1. [ i < n ] whileTrue: [ ' , each value , ' i := i + 1 ]. ^ y' ].
"mix_loop of tests/c/basics.c by hand, in the shapes the translator could emit."
variants := {
	'one temporary per value, wrap after every operation' -> 'mixSlots: seed _: n0 | n s i t1 t2 t3 t4 t5 t6 t7 |
n := n0 bitAnd: 255. s := seed. i := 0.
[ i < n ] whileTrue: [
 t1 := s * 31 bitAnd: 16rFFFFFFFF.
 t2 := t1 + i bitAnd: 16rFFFFFFFF.
 t3 := t2 bitShift: -7.
 t4 := t3 bitXor: t2.
 t5 := (t4 bitAnd: 16r1FFFFFFF) bitShift: 3.
 t6 := i bitAnd: 5.
 t7 := t5 bitOr: t6.
 s := t4 + t7 bitAnd: 16rFFFFFFFF.
 i := i + 1 bitAnd: 16rFFFFFFFF ].
^ s'.
	'values stay on the expression stack' -> 'mixTrees: seed _: n0 | n s i |
n := n0 bitAnd: 255. s := seed. i := 0.
[ i < n ] whileTrue: [
 s := ((s * 31 bitAnd: 16rFFFFFFFF) + i) bitAnd: 16rFFFFFFFF.
 s := (s bitShift: -7) bitXor: s.
 s := s + (((s bitAnd: 16r1FFFFFFF) bitShift: 3) bitOr: (i bitAnd: 5)) bitAnd: 16rFFFFFFFF.
 i := i + 1 bitAnd: 16rFFFFFFFF ].
^ s'.
	'and the wrap put off to where it is needed' -> 'mixDeferred: seed _: n0 | n s i |
n := n0 bitAnd: 255. s := seed. i := 0.
[ i < n ] whileTrue: [
 s := s * 31 + i bitAnd: 16rFFFFFFFF.
 s := s bitXor: (s bitShift: -7).
 s := s + ((s bitShift: 3) bitOr: (i bitAnd: 5)).
 i := i + 1 ].
^ s bitAnd: 16rFFFFFFFF'.
	'and xor without a send' -> 'mixDeferredXor: seed _: n0 | n s i t |
n := n0 bitAnd: 255. s := seed. i := 0.
[ i < n ] whileTrue: [
 s := s * 31 + i bitAnd: 16rFFFFFFFF.
 t := s bitShift: -7.
 s := (s bitOr: t) - (s bitAnd: t).
 s := s + ((s bitShift: 3) bitOr: (i bitAnd: 5)).
 i := i + 1 ].
^ s bitAnd: 16rFFFFFFFF'.
	'and multiply and shift left as additions' -> 'mixNoSends: seed _: n0 | n s i t |
n := n0 bitAnd: 255. s := seed. i := 0.
[ i < n ] whileTrue: [
 t := s + s. t := t + t. t := t + t. t := t + t. t := t + t.
 s := t - s + i bitAnd: 16rFFFFFFFF.
 t := s bitShift: -7.
 s := (s bitOr: t) - (s bitAnd: t).
 t := s + s. t := t + t. t := t + t.
 s := s + (t bitOr: (i bitAnd: 5)).
 i := i + 1 ].
^ s bitAnd: 16rFFFFFFFF' }.
variants do: [ :each | sources add: each value ].
sources do: [ :each | benchClass compile: each classified: 'measuring' ].
bench := benchClass new.
bench setUp.
report := [ :label :count :block | | best |
	best := SmallInteger maxVal.
	block value. block value.
	5 timesRepeat: [ | start | start := Time microsecondClockValue. block value. best := best min: Time microsecondClockValue - start ].
	out
		nextPutAll: ((best * 1000 / count) asFloat printShowingDecimalPlaces: 2);
		nextPutAll: ' ns  ';
		nextPutAll: label;
		lf;
		flush ].
out nextPutAll: '== small loops: ns per iteration, the loop included =='; lf.
loops doWithIndex: [ :each :index | | selector count |
	selector := ('loop' , index printString , ':') asSymbol.
	count := (each key beginsWith: 'large') ifTrue: [ 200000 ] ifFalse: [ 10000000 ].
	bench perform: selector with: 100. bench perform: selector with: 100.
	report value: each key value: count value: [ bench perform: selector with: count ] ].
out nextPutAll: '== an empty method: ns per call =='; lf.
report value: 'called with perform:with:with: (as below)' value: 1000000 value: [ bench call: bench _: #nop:_: _: 1 _: 2 times: 1000000 ].
report value: 'called with perform:withArguments: (as scripts/measure.st does)' value: 1000000 value: [ bench callWithArray: bench _: #nop:_: _: #( 1 2 ) times: 1000000 ].
out nextPutAll: '== mix_loop, 255 rounds: ns per call =='; lf.
report value: 'as translated' value: 20000 value: [ bench call: machine _: #fn_mix_loop:_: _: 12345 _: 255 times: 20000 ].
variants do: [ :each | | selector |
	selector := (each value copyFrom: 1 to: (each value indexOf: $:)) , '_:'.
	selector := selector asSymbol.
	(bench perform: selector with: 12345 with: 255) = (machine fn_mix_loop: 12345 _: 255) ifFalse: [
		out nextPutAll: 'WRONG RESULT: '; nextPutAll: selector; lf ].
	report value: 'by hand: ' , each key value: 20000 value: [ bench call: bench _: selector _: 12345 _: 255 times: 20000 ] ].
out nextPutAll: '== translated functions: ns per call =='; lf.
report value: 'mix_loop, 0 rounds' value: 1000000 value: [ bench call: machine _: #fn_mix_loop:_: _: 12345 _: 0 times: 1000000 ].
report value: 'struct_ptr, balance 1000' value: 300000 value: [ bench call: machine _: #fn_struct_ptr:_:_: _: 1000 _: 77 _: 513 times: 300000 ].
report value: 'struct_ptr, balance -1000' value: 30000 value: [ bench call: machine _: #fn_struct_ptr:_:_: _: 16rFFFFFC18 _: 77 _: 513 times: 30000 ].
report value: 'func_ptr' value: 1000000 value: [ bench call: machine _: #fn_func_ptr:_:_: _: 1000 _: 77 _: 6 times: 1000000 ].
report value: 'mul64, small values' value: 1000000 value: [ bench call: machine _: #fn_mul64:_: _: 1000 _: 77 times: 1000000 ].
report value: 'mul64, values beyond 2^60' value: 200000 value: [ bench call: machine _: #fn_mul64:_: _: 16rFEDCBA9876543210 _: 16r123456789ABCDEF7 times: 200000 ].
out flush.
Smalltalk exit: 0
!
