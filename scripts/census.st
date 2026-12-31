"Count what the bitcode files named by LLVM2PHARO_INPUTS (separated by spaces) contain, and
what of it the translator does not handle yet. This is how the next thing to implement is
chosen: by how often it occurs."
| out paths opcodes unsupported functions instructions |
out := Stdio stdout.
paths := (OSEnvironment current at: 'LLVM2PHARO_INPUTS') substrings.
opcodes := Bag new.
unsupported := OrderedCollection new.
functions := 0.
instructions := 0.
paths do: [ :path |
	[
	| module |
	module := L2PBitcodeReader readFile: path.
	functions := functions + module definedFunctions size.
	module definedFunctions do: [ :each | instructions := instructions + each instructions size ].
	opcodes addAll: module opcodeCounts.
	[ L2PModuleCompiler new compile: module ]
		on: L2PUnsupported
		do: [ :error | unsupported addAll: error entries ] ]
		on: L2PReadError , L2PUnsupported
		do: [ :error | unsupported addAll: (error isKindOf: L2PUnsupported)
				 ifTrue: [ error entries ]
				 ifFalse: [ { (error messageText -> path) } ] ] ].
out
	nextPutAll: paths size printString; nextPutAll: ' files, ';
	nextPutAll: functions printString; nextPutAll: ' functions, ';
	nextPutAll: instructions printString; nextPutAll: ' instructions'; lf; lf;
	nextPutAll: 'Instructions and intrinsics, most frequent first:'; lf.
opcodes sortedCounts do: [ :each |
	out nextPutAll: (each key printString padLeftTo: 8); nextPutAll: '  '; nextPutAll: each value; lf ].
out lf; nextPutAll: 'Not supported, most frequent first (count, what, where):'; lf.
(L2PUnsupported new entries: unsupported) counts do: [ :each |
	| places |
	places := ((unsupported select: [ :entry | entry key = each key ]) collect: [ :entry | entry value ]) asSet asSortedCollection asArray.
	out
		nextPutAll: (each value printString padLeftTo: 8); nextPutAll: '  '; nextPutAll: each key; nextPutAll: '  [';
		nextPutAll: (', ' join: (places first: (places size min: 4)));
		nextPutAll: (places size > 4 ifTrue: [ ', ... ' , places size printString , ' functions' ] ifFalse: [ '' ]);
		nextPutAll: ']'; lf ].
out flush.
Smalltalk exit: 0
!
