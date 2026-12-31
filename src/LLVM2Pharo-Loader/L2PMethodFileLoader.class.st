"
I read a method file (see L2PMethodFileFormat) and answer the program in it: a new subclass of L2PMachine, or of the class given to me, with one method per function and the linear memory, the function table and the names in place. `aClass new` is then a machine ready to run, exactly as if L2PModuleCompiler had made the class.

	machineClass := L2PMethodFileLoader loadFile: 'program.lpmf'.
	machineClass new call: 'mix_loop' withArguments: #( 1 10 )

I need no compiler, no FFI and no LLVM, only L2PMachine, so I run in a minimal Pharo image.

A file of kind 1 gives a program that can be placed: its class says where its data was laid out, what room it takes and which words of it hold addresses (L2PMachine class>>placeDataIn:at:), and newAt: or whoever owns a memory decides where the data of each running copy goes.

When a file cannot be loaded I signal L2PMethodFileError and say why: it is not a method file, it was written in a newer version of the format, it ends too early (in which section), its checksum does not match, it has a section I do not know, a method in it cannot be a method (which one), or the class above the program does not understand a selector the program needs (which ones, and what each stands for).

acceptMissingSelectors: true loads a program although the class above it lacks some of what it needs, for looking at a program that is not going to run; missingSelectors then lists them.

A file may hold code for several instruction sets. I install the portable code, and over it the code for every other set named in instructionSets, which is empty unless someone who knows the VM fills it.
"
Class {
	#name : 'L2PMethodFileLoader',
	#superclass : 'Object',
	#instVars : [
		'bytes',
		'position',
		'limit',
		'section',
		'superclass',
		'instructionSets',
		'superclassName',
		'memorySize',
		'memoryRuns',
		'requiredSelectors',
		'functionTable',
		'selectorsByName',
		'signaturesByName',
		'methods',
		'information',
		'skippedInstructionSets',
		'acceptMissingSelectors',
		'missingSelectors',
		'kind',
		'dataAlignment',
		'dataAddress',
		'relocations'
	],
	#category : 'LLVM2Pharo-Loader',
	#package : 'LLVM2Pharo-Loader'
}

{ #category : 'loading' }
L2PMethodFileLoader class >> loadBytes: aByteArray [

	^ self new loadBytes: aByteArray
]

{ #category : 'loading' }
L2PMethodFileLoader class >> loadBytes: aByteArray superclass: aClass [

	^ self new
		  superclass: aClass;
		  loadBytes: aByteArray
]

{ #category : 'loading' }
L2PMethodFileLoader class >> loadFile: aPath [

	^ self new loadFile: aPath
]

{ #category : 'loading' }
L2PMethodFileLoader class >> loadFile: aPath superclass: aClass [

	^ self new
		  superclass: aClass;
		  loadFile: aPath
]

{ #category : 'accessing' }
L2PMethodFileLoader >> acceptMissingSelectors: aBoolean [
	"Whether to load a program whose class above lacks selectors it needs. Such a program
	fails when it gets to one of them."

	acceptMissingSelectors := aBoolean
]

{ #category : 'building' }
L2PMethodFileLoader >> buildClass [

	| machineClass |
	machineClass := self superclassToUse newAnonymousSubclass.
	self buildMemoryOf: machineClass.
	self isPlaceable ifTrue: [ self buildPlacementOf: machineClass ].
	machineClass
		functionSelectors: functionTable;
		selectorsByName: selectorsByName;
		signaturesByName: signaturesByName.
	(machineClass respondsTo: #requiredSelectors:) ifTrue: [ machineClass requiredSelectors: requiredSelectors ].
	methods keysAndValuesDo: [ :selector :method |
		machineClass addSelectorSilently: selector withMethod: method.
		method methodClass: machineClass ].
	self checkRequiredSelectorsOf: machineClass.
	^ machineClass
]

{ #category : 'building' }
L2PMethodFileLoader >> buildMemoryOf: aMachineClass [
	"The class keeps the bytes from the first run to the end of the last one, and the size of
	the whole memory; the rest starts as zeros (L2PMachine class>>newMemory). The data of a
	program that can be placed is all the file knows of a memory: such a class gets the
	size of a memory that holds the data in its lower half, for a copy that runs alone."

	| lowest highest first last memory |
	lowest := self isPlaceable ifTrue: [ dataAddress ] ifFalse: [ 0 ].
	highest := self isPlaceable ifTrue: [ dataAddress + memorySize ] ifFalse: [ memorySize ].
	first := memoryRuns inject: highest into: [ :least :each | least min: each first ].
	last := memoryRuns inject: first into: [ :most :each | most max: each first + each second ].
	(first >= lowest and: [ last <= highest ]) ifFalse: [
		^ self fail: (self isPlaceable
				   ifTrue: [
					   'the data has bytes from address ' , first printString , ' up to ' , last printString , ' but is said to be laid out from '
					   , lowest printString , ' up to ' , highest printString ]
				   ifFalse: [
					   'the memory has bytes up to address ' , last printString , ' but is said to be ' , memorySize printString
					   , ' bytes large' ]) ].
	memory := ByteArray new: last - first.
	memoryRuns do: [ :each |
		memory
			replaceFrom: each first - first + 1
			to: each first - first + each second
			with: bytes
			startingAt: each third ].
	aMachineClass
		initialMemory: memory;
		initialMemoryAddress: first;
		memorySize: (self isPlaceable
				 ifTrue: [
					 | size |
					 size := 1024 * 1024.
					 [ memorySize > (size // 2) ] whileTrue: [ size := size * 2 ].
					 size ]
				 ifFalse: [ memorySize ])
]

{ #category : 'building' }
L2PMethodFileLoader >> buildMethod: aSelector arguments: argumentCount temporaries: temporaryCount largeFrame: aBoolean primitive: primitive literals: literals bytecodeAt: start size: size [
	"A method made by hand: the header says how many literals, temporaries and arguments
	there are and whether the bytecode begins with the call of a primitive; then come the
	literals, the bytecode, and the bytes Pharo keeps after it."

	| method first |
	method := CompiledMethod
		          basicNew: size + L2PMethodFileFormat trailerSize
		          header: literals size + 2 + (primitive = 0
				           ifTrue: [ 0 ]
				           ifFalse: [ 1 bitShift: 16 ]) + (aBoolean
				           ifTrue: [ 1 bitShift: 17 ]
				           ifFalse: [ 0 ]) + (temporaryCount bitShift: 18) + (argumentCount bitShift: 24).
	literals doWithIndex: [ :each :index | method literalAt: index put: each ].
	first := method initialPC.
	0 to: size - 1 do: [ :offset | method at: first + offset put: (bytes at: start + offset) ].
	method selector: aSelector.
	^ method
]

{ #category : 'building' }
L2PMethodFileLoader >> buildPlacementOf: aMachineClass [
	"What the class of a program that can be placed knows about its data. Every listed word
	must lie in the data."

	relocations ifNil: [ ^ self fail: 'the file is of the kind whose data is placed and has no ' , L2PMethodFileFormat relocationsTag , ' section' ].
	relocations do: [ :each |
		(each >= dataAddress and: [ each + 4 <= (dataAddress + memorySize) ]) ifFalse: [
			^ self fail:
				  'the file says that the data holds an address at ' , each printString , ', which is outside the data (from '
				  , dataAddress printString , ', ' , memorySize printString , ' bytes)' ] ].
	dataAlignment >= 1 ifFalse: [ ^ self fail: 'the alignment of the data is said to be ' , dataAlignment printString ].
	aMachineClass
		dataAddress: dataAddress
		size: memorySize
		alignment: dataAlignment
		relocations: relocations
]

{ #category : 'checking' }
L2PMethodFileLoader >> checkChecksum [
	"The last section is END. with four bytes: the checksum of everything before it."

	| endAt expected actual |
	endAt := bytes size - 8.
	(endAt > 4 and: [ (bytes copyFrom: endAt to: endAt + 3) asString = L2PMethodFileFormat endTag and: [ (bytes at: endAt + 4) = 4 ] ])
		ifFalse: [ ^ self fail: 'the file does not end with its END. section; it is incomplete' ].
	expected := 0.
	endAt + 5 to: endAt + 8 do: [ :index | expected := (expected bitShift: 8) + (bytes at: index) ].
	actual := L2PMethodFileFormat checksumOf: bytes upTo: endAt - 1.
	actual = expected ifFalse: [
		^ self fail:
			  'the checksum does not match (the file says ' , expected printString , ', its bytes give ' , actual printString
			  , '); the file is damaged' ].
	limit := endAt - 1
]

{ #category : 'checking' }
L2PMethodFileLoader >> checkHeader [

	| version |
	(bytes size >= 4 and: [ (bytes copyFrom: 1 to: 4) asString = L2PMethodFileFormat magic ]) ifFalse: [
		^ self fail: 'this is not a method file (it does not begin with ' , L2PMethodFileFormat magic , ')' ].
	bytes size >= L2PMethodFileFormat headerSize ifFalse: [ ^ self fail: 'the file ends inside its header; it is incomplete' ].
	version := self headerNumberAt: 4.
	version = L2PMethodFileFormat version ifFalse: [
		^ self fail:
			  'the file is in version ' , version printString , ' of the format; this loader reads version '
			  , L2PMethodFileFormat version printString ].
	kind := self headerNumberAt: 8.
	(kind = L2PMethodFileFormat kindProgram or: [ kind = L2PMethodFileFormat kindPlaceable ]) ifFalse: [
		^ self fail:
			  'the file is of kind ' , kind printString , '; this loader reads kind ' , L2PMethodFileFormat kindProgram printString
			  , ', a whole program with its own memory, and kind ' , L2PMethodFileFormat kindPlaceable printString
			  , ', a program whose data is placed when it is loaded' ].
	memorySize := self headerNumberAt: 12.
	dataAlignment := self headerNumberAt: 16.
	dataAddress := self headerNumberAt: 20.
	position := L2PMethodFileFormat headerSize + 1.
	limit := bytes size
]

{ #category : 'checking' }
L2PMethodFileLoader >> checkMethod: aSelector arguments: argumentCount temporaries: temporaryCount primitive: primitive literals: literalCount bytecodeAt: start size: size [

	| problem |
	problem := nil.
	(primitive = 0 or: [
		 size >= 3 and: [ (bytes at: start) = 248 and: [ (bytes at: start + 1) + ((bytes at: start + 2) bitShift: 8) = primitive ] ] ])
		ifFalse: [ problem := 'it is said to have the primitive ' , primitive printString , ' but its bytecode does not begin with the call of it' ].
	aSelector numArgs = argumentCount ifFalse: [
		problem := 'it takes ' , argumentCount printString , ' arguments but its selector has room for ' , aSelector numArgs printString ].
	argumentCount > 15 ifTrue: [ problem := 'it has ' , argumentCount printString , ' arguments; a method takes at most 15' ].
	(temporaryCount between: argumentCount and: 63) ifFalse: [
		problem := 'it has ' , temporaryCount printString , ' temporaries; a method has at most 63, arguments included' ].
	literalCount > 32765 ifTrue: [ problem := 'it has ' , literalCount printString , ' literals; a method has at most 32765' ].
	size = 0 ifTrue: [ problem := 'it has no bytecode' ].
	problem ifNotNil: [ self fail: 'the method ' , aSelector , ' cannot be built: ' , problem ]
]

{ #category : 'checking' }
L2PMethodFileLoader >> checkRequiredSelectorsOf: aMachineClass [

	| missing |
	missing := requiredSelectors keys asSortedCollection reject: [ :each | aMachineClass canUnderstand: each ].
	missingSelectors := missing asArray.
	(missing isEmpty or: [ acceptMissingSelectors ]) ifTrue: [ ^ self ].
	self fail: (String streamContents: [ :stream |
			 stream
				 nextPutAll: 'the class above the program, ';
				 nextPutAll: self superclassToUse name;
				 nextPutAll: ', does not understand what the program needs from it:'.
			 missing do: [ :each |
				 stream
					 nextPutAll: ' ';
					 nextPutAll: each;
					 nextPutAll: ' (';
					 nextPutAll: (requiredSelectors at: each);
					 nextPutAll: ')' ] ])
]

{ #category : 'accessing' }
L2PMethodFileLoader >> descriptionOfRequired: aSelector [
	"What a selector the program needs from the class above it stands for."

	^ requiredSelectors at: aSelector
]

{ #category : 'private' }
L2PMethodFileLoader >> fail: aString [

	^ L2PMethodFileError new signal: aString
]

{ #category : 'reading' }
L2PMethodFileLoader >> headerNumberAt: anOffset [
	"A number of the header: four bytes, low byte first, whatever the machine this runs on."

	^ (bytes at: anOffset + 1) + ((bytes at: anOffset + 2) bitShift: 8) + ((bytes at: anOffset + 3) bitShift: 16)
	  + ((bytes at: anOffset + 4) bitShift: 24)
]

{ #category : 'accessing' }
L2PMethodFileLoader >> information [
	"What the file says about where it comes from, after loading: a Dictionary of strings."

	^ information
]

{ #category : 'initialization' }
L2PMethodFileLoader >> initialize [

	super initialize.
	instructionSets := #(  ).
	requiredSelectors := Dictionary new.
	memoryRuns := OrderedCollection new.
	functionTable := #(  ).
	selectorsByName := Dictionary new.
	signaturesByName := Dictionary new.
	methods := Dictionary new.
	information := Dictionary new.
	skippedInstructionSets := OrderedCollection new.
	acceptMissingSelectors := false.
	missingSelectors := #(  )
]

{ #category : 'accessing' }
L2PMethodFileLoader >> instructionSets: aCollectionOfNames [
	"The instruction sets the VM has beyond the portable one, best last. Code for them
	replaces the portable code of the same method."

	instructionSets := aCollectionOfNames
]

{ #category : 'testing' }
L2PMethodFileLoader >> isPlaceable [
	"Whether the file is of the kind whose data is placed when it is loaded."

	^ kind = L2PMethodFileFormat kindPlaceable
]

{ #category : 'loading' }
L2PMethodFileLoader >> loadBytes: aByteArray [

	bytes := aByteArray.
	self checkHeader.
	self checkChecksum.
	[ position <= limit ] whileTrue: [ self readSection ].
	section := 'the file'.
	superclassName ifNil: [ self fail: 'the file has no ' , L2PMethodFileFormat machineTag , ' section' ].
	methods ifEmpty: [ self fail: 'the file has no code for the portable instruction set, ' , L2PMethodFileFormat portableInstructionSet ].
	^ self buildClass
]

{ #category : 'loading' }
L2PMethodFileLoader >> loadFile: aPath [

	| file |
	file := aPath asFileReference.
	file exists ifFalse: [ ^ self fail: 'there is no file ' , file fullName ].
	^ self loadBytes: (file binaryReadStreamDo: [ :stream | stream upToEnd ])
]

{ #category : 'accessing' }
L2PMethodFileLoader >> missingSelectors [
	"After loading: the selectors the program needs and the class above it does not understand."

	^ missingSelectors
]

{ #category : 'reading' }
L2PMethodFileLoader >> nextByte [

	| byte |
	position > limit ifTrue: [ ^ self fail: section , ' ends before its content is complete' ].
	byte := bytes at: position.
	position := position + 1.
	^ byte
]

{ #category : 'reading' }
L2PMethodFileLoader >> nextLiteral [

	| kind |
	kind := self nextByte.
	kind = L2PMethodFileFormat literalNonNegativeInteger ifTrue: [ ^ self nextNumber ].
	kind = L2PMethodFileFormat literalNegativeInteger ifTrue: [ ^ self nextNumber negated ].
	kind = L2PMethodFileFormat literalSymbol ifTrue: [ ^ self nextString asSymbol ].
	kind = L2PMethodFileFormat literalString ifTrue: [ ^ self nextString ].
	kind = L2PMethodFileFormat literalArray ifTrue: [ ^ (1 to: self nextNumber) collect: [ :each | self nextLiteral ] ].
	^ self fail: 'a literal of a kind this loader does not know (' , kind printString , ') in ' , section
]

{ #category : 'reading' }
L2PMethodFileLoader >> nextNumber [

	| result shift byte |
	result := 0.
	shift := 0.
	[
	byte := self nextByte.
	result := result + ((byte bitAnd: 127) bitShift: shift).
	shift := shift + 7.
	byte >= 128 ] whileTrue.
	^ result
]

{ #category : 'reading' }
L2PMethodFileLoader >> nextString [

	| size start |
	size := self nextNumber.
	start := self skip: size.
	^ [ (bytes copyFrom: start to: start + size - 1) utf8Decoded ]
		  on: Error
		  do: [ :error | self fail: 'text that is not UTF-8 in ' , section ]
]

{ #category : 'reading' }
L2PMethodFileLoader >> readCode [
	"The portable code comes first and holds every method. Code for another instruction set
	replaces single methods, when the VM has that set."

	| name wanted |
	name := self nextString.
	wanted := name = L2PMethodFileFormat portableInstructionSet or: [ instructionSets includes: name ].
	wanted ifFalse: [ skippedInstructionSets add: name ].
	self nextNumber timesRepeat: [
		| selector argumentCount temporaryCount largeFrame primitive literals size start |
		selector := self nextString asSymbol.
		section := 'the method ' , selector , ' (section ' , L2PMethodFileFormat codeTag , ')'.
		argumentCount := self nextNumber.
		temporaryCount := self nextNumber.
		largeFrame := self nextNumber = 1.
		primitive := self nextNumber.
		literals := (1 to: self nextNumber) collect: [ :each | self nextLiteral ].
		size := self nextNumber.
		start := self skip: size.
		wanted ifTrue: [
			self
				checkMethod: selector
				arguments: argumentCount
				temporaries: temporaryCount
				primitive: primitive
				literals: literals size
				bytecodeAt: start
				size: size.
			methods at: selector put: (self
					 buildMethod: selector
					 arguments: argumentCount
					 temporaries: temporaryCount
					 largeFrame: largeFrame
					 primitive: primitive
					 literals: literals
					 bytecodeAt: start
					 size: size) ] ]
]

{ #category : 'reading' }
L2PMethodFileLoader >> readFunctionTable [

	functionTable := (1 to: self nextNumber) collect: [ :each |
		                 self nextString ifEmpty: [ nil ] ifNotEmpty: [ :name | name asSymbol ] ]
]

{ #category : 'reading' }
L2PMethodFileLoader >> readInformation [

	self nextNumber timesRepeat: [
		| key |
		key := self nextString.
		information at: key put: self nextString ]
]

{ #category : 'reading' }
L2PMethodFileLoader >> readMachine [

	superclassName := self nextString
]

{ #category : 'reading' }
L2PMethodFileLoader >> readMemory [
	"Remember where each run is in the file; the memory itself is made when the class is."

	self nextNumber timesRepeat: [
		| address size |
		address := self nextNumber.
		size := self nextNumber.
		memoryRuns add: {
				address.
				size.
				(self skip: size) } ]
]

{ #category : 'reading' }
L2PMethodFileLoader >> readNames [

	self nextNumber timesRepeat: [
		| name |
		name := self nextString.
		selectorsByName at: name put: self nextString asSymbol.
		signaturesByName at: name put: ((1 to: self nextNumber) collect: [ :each |
				 | width |
				 width := self nextNumber.
				 width = 0
					 ifTrue: [ nil ]
					 ifFalse: [ width ] ]) ]
]

{ #category : 'reading' }
L2PMethodFileLoader >> readRelocations [

	| last |
	self isPlaceable ifFalse: [
		^ self fail: 'the file has a ' , L2PMethodFileFormat relocationsTag , ' section, which only a file of kind '
			  , L2PMethodFileFormat kindPlaceable printString , ' has' ].
	last := 0.
	relocations := (1 to: self nextNumber) collect: [ :each | last := last + self nextNumber ]
]

{ #category : 'reading' }
L2PMethodFileLoader >> readRequiredSelectors [

	self nextNumber timesRepeat: [
		| selector |
		selector := self nextString asSymbol.
		requiredSelectors at: selector put: self nextString ]
]

{ #category : 'reading' }
L2PMethodFileLoader >> readSection [

	| tag size end known outerLimit |
	section := 'the file, where a section should begin,'.
	tag := (bytes copyFrom: (self skip: 4) to: position - 1) asString.
	size := self nextNumber.
	end := position + size - 1.
	end > limit ifTrue: [ ^ self fail: 'the file ends in the middle of the section ' , tag ].
	section := 'the section ' , tag.
	outerLimit := limit.
	limit := end.
	known := true.
	tag = L2PMethodFileFormat infoTag
		ifTrue: [ self readInformation ]
		ifFalse: [
			tag = L2PMethodFileFormat machineTag
				ifTrue: [ self readMachine ]
				ifFalse: [
					tag = L2PMethodFileFormat requiredSelectorsTag
						ifTrue: [ self readRequiredSelectors ]
						ifFalse: [
							tag = L2PMethodFileFormat memoryTag
								ifTrue: [ self readMemory ]
								ifFalse: [
									tag = L2PMethodFileFormat relocationsTag ifTrue: [ self readRelocations ] ifFalse: [
									tag = L2PMethodFileFormat functionTableTag
										ifTrue: [ self readFunctionTable ]
										ifFalse: [
											tag = L2PMethodFileFormat namesTag
												ifTrue: [ self readNames ]
												ifFalse: [
													tag = L2PMethodFileFormat codeTag
														ifTrue: [ self readCode ]
														ifFalse: [ known := false ] ] ] ] ] ] ] ].
	known ifFalse: [
		tag first isLowercase ifFalse: [
			^ self fail: 'the file has a section this loader does not know, ' , tag , ', and it is not one that may be skipped' ].
		position := end + 1 ].
	limit := outerLimit.
	position = (end + 1) ifFalse: [
		^ self fail: 'the section ' , tag , ' is ' , size printString , ' bytes long but its content ends after ' , (position - (end + 1 - size)) printString ]
]

{ #category : 'reading' }
L2PMethodFileLoader >> skip: aSize [
	"Answer where the next aSize bytes begin, and move past them."

	| start |
	start := position.
	position + aSize - 1 > limit ifTrue: [ ^ self fail: section , ' ends before its content is complete' ].
	position := position + aSize.
	^ start
]

{ #category : 'accessing' }
L2PMethodFileLoader >> skippedInstructionSets [
	"After loading: the instruction sets the file has code for and this VM was not said to have."

	^ skippedInstructionSets
]

{ #category : 'accessing' }
L2PMethodFileLoader >> superclass: aClass [
	"The class to put the program under. Without it, the class named in the file is looked up."

	superclass := aClass
]

{ #category : 'building' }
L2PMethodFileLoader >> superclassToUse [

	^ superclass ifNil: [
		  Smalltalk globals
			  at: superclassName asSymbol
			  ifAbsent: [ self fail: 'the program expects to run under the class ' , superclassName , ', which is not in this image' ] ]
]
