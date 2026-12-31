"Translate the bitcode file named by LLVM2PHARO_BITCODE as a whole, without running it, and
say how it went: how many functions became methods, how many only in part, how many not, how the methods
stand against the limits of a method, how large the result is, how long it took.
LLVM2PHARO_LAYOUT, when set, names the layout rules (L2PModuleCompiler>>layoutFile:)."
| out environment compiler module machineClass readTime translateTime methods bytes count |
out := Stdio stdout.
environment := OSEnvironment current.
compiler := L2PModuleCompiler new.
compiler stubUnsupported: true.
(environment at: 'LLVM2PHARO_LAYOUT' ifAbsent: [ nil ]) ifNotNil: [ :file | file ifNotEmpty: [ compiler layoutFile: file ] ].
readTime := [ module := L2PBitcodeReader readFile: (environment at: 'LLVM2PHARO_BITCODE') ] timeToRun.
translateTime := [ machineClass := compiler compile: module ] timeToRun.
methods := machineClass methods.
count := [ :block | (methods count: block) printString ].
bytes := methods inject: 0 into: [ :sum :each | sum + each sizeInMemory ].
out
	nextPutAll: 'functions defined: '; nextPutAll: module definedFunctions size printString; lf;
	nextPutAll: 'translated: '; nextPutAll: (module definedFunctions size - compiler stubbedFunctions size - compiler partlyTranslatedFunctions size) printString; lf;
	nextPutAll: 'translated in part (a stop at each instruction that could not be): '; nextPutAll: compiler partlyTranslatedFunctions size printString; lf;
	nextPutAll: 'not translated (a stub that fails when called): '; nextPutAll: compiler stubbedFunctions size printString; lf;
	nextPutAll: 'functions declared and left to the host: '; nextPutAll: (module functions count: [ :each | each isDeclaration and: [ each isIntrinsic not ] ]) printString; lf;
	nextPutAll: 'host hooks (assembly, intrinsics of another machine): '; nextPutAll: compiler hostHooks size printString; lf;
	nextPutAll: 'globals: '; nextPutAll: module globals size printString;
	nextPutAll: ', of them declared and not placed: '; nextPutAll: (compiler unsupportedEntries count: [ :each | each key beginsWith: 'the external global' ]) printString; lf;
	nextPutAll: 'methods with more than 60 literals (the JIT limit of a released VM): '; nextPutAll: (count value: [ :each | each numLiterals > 60 ]); lf;
	nextPutAll: 'methods with more than 255 literals: '; nextPutAll: (count value: [ :each | each numLiterals > 255 ]); lf;
	nextPutAll: 'methods with the large frame: '; nextPutAll: (count value: [ :each | each frameSize > 16 ]); lf;
	nextPutAll: 'largest method, bytes of bytecode: '; nextPutAll: (methods inject: 0 into: [ :most :each | most max: each endPC - each initialPC + 1 ]) printString; lf;
	nextPutAll: 'methods, bytes in memory: '; nextPutAll: bytes printString; lf;
	nextPutAll: 'linear memory, bytes: '; nextPutAll: machineClass memorySize printString; lf;
	nextPutAll: 'reading, seconds: '; nextPutAll: (readTime asMilliSeconds / 1000) rounded printString; lf;
	nextPutAll: 'translating, seconds: '; nextPutAll: (translateTime asMilliSeconds / 1000) rounded printString; lf; lf;
	nextPutAll: 'Not supported, most frequent first (count, what):'; lf.
(L2PUnsupported new entries: compiler unsupportedEntries) counts do: [ :each |
	out nextPutAll: (each value printString padLeftTo: 8); nextPutAll: '  '; nextPutAll: each key; lf ].
compiler partlyTranslatedFunctions ifNotEmpty: [ :functions |
	out lf; nextPutAll: 'Translated in part (function, what its stops stand for):'; lf.
	functions do: [ :each | out nextPutAll: '  '; nextPutAll: each name; nextPutAll: '  '; nextPutAll: (', ' join: (compiler reasonsFor: each)); lf ] ].
compiler stubbedFunctions ifNotEmpty: [ :functions |
	out lf; nextPutAll: 'Not translated (function, why):'; lf.
	functions do: [ :each | out nextPutAll: '  '; nextPutAll: each name; nextPutAll: '  '; nextPutAll: (', ' join: (compiler reasonsFor: each)); lf ] ].
out flush.
Smalltalk exit: 0
!
