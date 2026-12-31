"Translate the bitcode file named by LLVM2PHARO_BITCODE and call its functions as listed in
the file named by LLVM2PHARO_EXPECTED (written by tests/reference/make-expected.mjs: one call
per line, the function name, the arguments, the result of the reference run). The calls are
made in the order of the file on one machine, as the reference made them on one instance.
Print, for every function, how many calls answered what the reference answered. Exit with 0
only when all did."
| out environment compiler machine machineClass newMachine base rounds calls names failed |
out := Stdio stdout.
environment := OSEnvironment current.
compiler := L2PModuleCompiler new.
(environment at: 'LLVM2PHARO_MEMORY' ifAbsent: [ nil ]) ifNotNil: [ :bytes | compiler memorySize: bytes asInteger ].
"LLVM2PHARO_BASE, when set: translate with addresses relative to a base (relativeData:) and
run with the variables that many bytes above where they were laid out. LLVM2PHARO_ROUNDS:
how often all calls are made, each time on a new machine (default 1); the time of each
round is printed, and the comparison is that of the last."
base := (environment at: 'LLVM2PHARO_BASE' ifAbsent: [ '' ]) ifEmpty: [ nil ] ifNotEmpty: [ :text | text asInteger ].
rounds := (environment at: 'LLVM2PHARO_ROUNDS' ifAbsent: [ '1' ]) asInteger.
compiler relativeData: base notNil.
machineClass := [ compiler compile: (L2PBitcodeReader readFile: (environment at: 'LLVM2PHARO_BITCODE')) ]
	                on: L2PUnsupported , L2PReadError
	                do: [ :error |
		                out nextPutAll: error messageText; lf; flush.
		                Smalltalk exit: 2 ].
newMachine := [ base ifNil: [ machineClass new ] ifNotNil: [ machineClass newAt: base ] ].
calls := (environment at: 'LLVM2PHARO_EXPECTED') asFileReference contents lines collect: [ :line |
	         | words |
	         words := line substrings.
	         { words first } , (words allButFirst collect: [ :each | each asInteger ]) ].
names := OrderedCollection new.
calls do: [ :each | (names includes: each first) ifFalse: [ names add: each first ] ].
1 to: rounds - 1 do: [ :round |
	| elapsed |
	machine := newMachine value.
	elapsed := [
	           calls do: [ :each |
		           [ machine call: each first withArguments: (each copyFrom: 2 to: each size - 1) ]
			           on: Error
			           do: [ :error | error description ] ] ] timeToRun.
	out nextPutAll: 'round      '; nextPutAll: calls size printString; nextPutAll: ' calls in '; nextPutAll: elapsed asMilliSeconds printString; nextPutAll: ' ms'; lf ].
machine := newMachine value.
failed := false.
names do: [ :name |
	| own different firstDifference |
	own := calls select: [ :each | each first = name ].
	different := 0.
	firstDifference := nil.
	own do: [ :each |
		| answer |
		answer := [ machine call: name withArguments: (each copyFrom: 2 to: each size - 1) ]
			          on: Error
			          do: [ :error | error description ].
		answer = each last ifFalse: [
			different := different + 1.
			firstDifference ifNil: [ firstDifference := each -> answer ] ] ].
	out
		nextPutAll: (different = 0 ifTrue: [ 'same       ' ] ifFalse: [ 'DIFFERENT  ' ]);
		nextPutAll: name;
		nextPutAll: '  ';
		nextPutAll: (own size - different) printString;
		nextPutAll: ' of ';
		nextPutAll: own size printString;
		lf.
	firstDifference ifNotNil: [
		failed := true.
		out
			nextPutAll: '           first: arguments ';
			nextPutAll: ((firstDifference key copyFrom: 2 to: firstDifference key size - 1) inject: '' into: [ :text :each | text , each printString , ' ' ]);
			nextPutAll: 'expected ';
			nextPutAll: firstDifference key last printString;
			nextPutAll: ' got ';
			nextPutAll: firstDifference value printString;
			lf ] ].
out flush.
Smalltalk exit: (failed ifTrue: [ 1 ] ifFalse: [ 0 ])
!
