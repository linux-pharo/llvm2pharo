"Time the translated functions of tests/c/basics.c. One line per case: nanoseconds per call.
Numbers from one run on a shared machine are rough; compare orders of magnitude only."
| machine out time |
out := Stdio stdout.
machine := (L2PModuleCompiler compileFile: (L2PFixtures bitcodeNamed: 'basics')) new.
time := [ :label :selector :arguments :repeats |
	| milliseconds |
	"warm up, so that the method is compiled to machine code before it is timed"
	10000 timesRepeat: [ machine perform: selector withArguments: arguments ].
	milliseconds := [ repeats timesRepeat: [ machine perform: selector withArguments: arguments ] ] timeToRun asMilliSeconds.
	out
		nextPutAll: label;
		nextPutAll: ': ';
		nextPutAll: (milliseconds * 1000000 / repeats) rounded printString;
		nextPutAll: ' ns per call';
		lf ].
time value: 'mix_loop, 255 rounds' value: #fn_mix_loop:_: value: #( 12345 255 ) value: 20000.
time value: 'mix_loop, 0 rounds' value: #fn_mix_loop:_: value: #( 12345 0 ) value: 1000000.
time value: 'struct_ptr' value: #fn_struct_ptr:_:_: value: #( 1000 77 513 ) value: 300000.
"a negative balance: 64-bit values below zero"
time value: 'struct_ptr, balance -1000' value: #fn_struct_ptr:_:_: value: #( 4294966296 77 513 ) value: 300000.
time value: 'func_ptr' value: #fn_func_ptr:_:_: value: #( 1000 77 6 ) value: 1000000.
time value: 'mul64, small values' value: #fn_mul64:_: value: #( 1000 77 ) value: 1000000.
"the methods keep 64-bit values signed: 16rFEDCBA9876543210 is -81985529216486896"
time value: 'mul64, large values' value: #fn_mul64:_: value: #( -81985529216486896 16r123456789ABCDEF7 ) value: 300000.
"The cost of one wrap-around, by the kind of mask: a SmallInteger for 32 bits, a LargePositiveInteger for 64."
{ ('wrap to 32 bits' -> 16rFFFFFFFF). ('wrap to 64 bits' -> 16rFFFFFFFFFFFFFFFF) } do: [ :each |
	| mask value milliseconds empty |
	mask := each value.
	value := 12345.
	empty := [ 1 to: 10000000 do: [ :index | value := index ] ] timeToRun asMilliSeconds.
	milliseconds := [ 1 to: 10000000 do: [ :index | value := index + 7 bitAnd: mask ] ] timeToRun asMilliSeconds.
	out
		nextPutAll: each key;
		nextPutAll: ', small value: ';
		nextPutAll: ((milliseconds - empty) * 100) printString;
		nextPutAll: ' ps per add-and-wrap';
		lf ].
"The size of each translated method, against the limits of a method: 63 temporaries, a frame
of 56 slots, and 60 literals for the JIT."
out nextPutAll: 'method: temporaries, literals, bytecode bytes'; lf.
(machine class methods sorted: [ :a :b | a selector <= b selector ]) do: [ :each |
	out
		nextPutAll: each selector;
		nextPutAll: ': ';
		nextPutAll: each numTemps printString;
		nextPutAll: ', ';
		nextPutAll: each numLiterals printString;
		nextPutAll: ', ';
		nextPutAll: (each endPC - each initialPC + 1) printString;
		lf ].
out flush.
Smalltalk exit: 0
!
