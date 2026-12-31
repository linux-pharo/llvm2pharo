"In an image that holds a translated program as a global: call its functions as listed in a
file written by tests/reference/make-expected.mjs (one call per line, the function name, the
arguments, the result of the reference run), in the order of the file, on one machine. Print,
for every function, how many calls answered what the reference answered, and how long all
the calls took. Exit with 0 only when all did. This uses nothing but the program itself, so
it runs in a minimal image.

The settings are in the global L2PSettings (scripts/minimal.sh):
  EXPECTED  the file with the calls and the reference's answers
  GLOBAL    the name of the global that holds the program; default L2PProgram"
| out settings machine calls names failed running |
out := Stdio stdout.
settings := Smalltalk at: #L2PSettings.
machine := (Smalltalk at: ((settings at: 'GLOBAL' ifAbsent: [ '' ]) ifEmpty: [ 'L2PProgram' ]) asSymbol) new.
calls := (settings at: 'EXPECTED') asFileReference contents lines collect: [ :line |
	         | words |
	         words := line substrings.
	         { words first } , (words allButFirst collect: [ :each | each asInteger ]) ].
names := OrderedCollection new.
calls do: [ :each | (names includes: each first) ifFalse: [ names add: each first ] ].
failed := false.
running := [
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
			           lf ] ] ] timeToRun.
out nextPutAll: 'calls       '; nextPutAll: calls size printString; nextPutAll: ' in '; nextPutAll: running asMilliSeconds printString; nextPutAll: ' ms'; lf.
out flush.
Smalltalk exit: (failed ifTrue: [ 1 ] ifFalse: [ 0 ])
!
