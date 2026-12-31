"Call the translated functions of tests/c/basics.c often enough for the JIT to compile them,
say so, and wait to be killed. See scripts/jit-code.sh."
| machine |
machine := (L2PModuleCompiler compileFile: (L2PFixtures bitcodeNamed: 'basics')) new.
1 to: 2000 do: [ :round |
	machine fn_mix_loop: 12345 _: 255.
	machine fn_struct_ptr: 1000 _: 77 _: 513.
	machine fn_func_ptr: 1000 _: 77 _: round \\ 16.
	machine fn_mul64: 1000 _: 77 ].
Stdio stdout nextPutAll: 'L2P-JIT-READY'; lf; flush.
(Delay forSeconds: 600) wait.
Smalltalk exit: 0
!
