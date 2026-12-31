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
time value: 'func_ptr' value: #fn_func_ptr:_:_: value: #( 1000 77 6 ) value: 1000000.
time value: 'mul64, small values' value: #fn_mul64:_: value: #( 1000 77 ) value: 1000000.
time value: 'mul64, large values' value: #fn_mul64:_: value: #( 16rFEDCBA9876543210 16r123456789ABCDEF7 ) value: 300000.
out flush.
Smalltalk exit: 0
!
