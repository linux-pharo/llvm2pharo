"
I write a translated program, a subclass of L2PMachine as L2PModuleCompiler makes it, to a method file (see L2PMethodFileFormat). L2PMethodFileLoader turns the file back into such a class, in an image that has neither the translator nor LLVM.

	L2PMethodFileWriter write: machineClass toFile: 'program.lpmf'

A program that can be placed (L2PMachine class>>canBePlaced) becomes a file of kind 1, which also says where its data was laid out, what room it takes and which words of it hold addresses; any other a file of kind 0.

What I write is what the class holds: its methods, the linear memory as it is before the program runs, the function table, the names and signatures of the functions, and the selectors the program needs from the class above it. Nothing is translated again and nothing is guessed: a method I cannot describe in the format (it has a literal of a kind the format does not have, or keeps more than its selector where a method keeps its selector) makes me stop with an L2PMethodFileError that names the method.

information: adds pairs of strings that say where the file comes from. They are for people; the loader keeps them and does not act on them.
"
Class {
	#name : 'L2PMethodFileWriter',
	#superclass : 'Object',
	#instVars : [
		'machineClass',
		'stream',
		'information'
	],
	#category : 'LLVM2Pharo-MethodFile',
	#package : 'LLVM2Pharo-MethodFile'
}

{ #category : 'writing' }
L2PMethodFileWriter class >> bytesOf: aMachineClass [

	^ self new bytesOf: aMachineClass
]

{ #category : 'writing' }
L2PMethodFileWriter class >> write: aMachineClass toFile: aPath [

	^ self new write: aMachineClass toFile: aPath
]

{ #category : 'writing' }
L2PMethodFileWriter >> bytesOf: aMachineClass [
	"The whole file as a ByteArray."

	| checksum |
	machineClass := aMachineClass.
	stream := WriteStream on: (ByteArray new: 65536).
	stream nextPutAll: L2PMethodFileFormat magic asByteArray.
	self putHeaderNumber: L2PMethodFileFormat version.
	self canBePlaced
		ifTrue: [
			self putHeaderNumber: L2PMethodFileFormat kindPlaceable.
			self putHeaderNumber: machineClass dataSize.
			self putHeaderNumber: machineClass dataAlignment.
			self putHeaderNumber: machineClass dataAddress ]
		ifFalse: [
			self putHeaderNumber: L2PMethodFileFormat kindProgram.
			self putHeaderNumber: machineClass memorySize.
			self putHeaderNumber: 0.
			self putHeaderNumber: 0 ].
	self section: L2PMethodFileFormat infoTag do: [ self putInformation ].
	self section: L2PMethodFileFormat machineTag do: [ self putMachine ].
	self section: L2PMethodFileFormat requiredSelectorsTag do: [ self putRequiredSelectors ].
	self section: L2PMethodFileFormat memoryTag do: [ self putMemory ].
	self canBePlaced ifTrue: [ self section: L2PMethodFileFormat relocationsTag do: [ self putRelocations ] ].
	self section: L2PMethodFileFormat functionTableTag do: [ self putFunctionTable ].
	self section: L2PMethodFileFormat namesTag do: [ self putNames ].
	self section: L2PMethodFileFormat codeTag do: [ self putPortableCode ].
	checksum := L2PMethodFileFormat checksumOf: stream contents upTo: stream position.
	stream nextPutAll: L2PMethodFileFormat endTag asByteArray.
	self putNumber: 4.
	3 to: 0 by: -1 do: [ :index | stream nextPut: ((checksum bitShift: index * -8) bitAnd: 255) ].
	^ stream contents
]

{ #category : 'private' }
L2PMethodFileWriter >> canBePlaced [
	"Whether the program's data can be placed, which makes the file one of kind 1. A machine
	class made by an older translator cannot say."

	^ (machineClass respondsTo: #canBePlaced) and: [ machineClass canBePlaced ]
]

{ #category : 'private' }
L2PMethodFileWriter >> fail: aString [

	^ L2PMethodFileError new signal: aString
]

{ #category : 'accessing' }
L2PMethodFileWriter >> information [

	^ information
]

{ #category : 'accessing' }
L2PMethodFileWriter >> information: aDictionary [
	"Pairs of strings to keep in the file, such as the bitcode file it was made from."

	information := aDictionary
]

{ #category : 'initialization' }
L2PMethodFileWriter >> initialize [

	super initialize.
	information := Dictionary new
]

{ #category : 'private' }
L2PMethodFileWriter >> literalsOf: aMethod [
	"The literals a method was given, without the two every method ends with: its selector
	and the class it is in, which the loader supplies again."

	| last |
	last := aMethod literalAt: aMethod numLiterals - 1.
	last == aMethod selector ifFalse: [
		^ self fail:
			  'the method ' , aMethod selector , ' keeps more than its selector where a method keeps its selector ('
			  , last class name , '); the format has no place for that' ].
	^ (1 to: aMethod numLiterals - 2) collect: [ :index | aMethod literalAt: index ]
]

{ #category : 'private' }
L2PMethodFileWriter >> memoryRunsOf: aByteArray [
	"The parts of the memory that are not zero, as intervals of 1-based indexes. Zeros between
	two parts are worth skipping only when there are enough of them to pay for a new run."

	| runs index size start lastNonZero |
	runs := OrderedCollection new.
	size := aByteArray size.
	index := 1.
	start := nil.
	lastNonZero := 0.
	[ index <= size ] whileTrue: [
		(aByteArray at: index) = 0
			ifTrue: [
				(start isNil and: [ index + 7 <= size and: [ (aByteArray uint64AtOffset: index - 1) = 0 ] ])
					ifTrue: [ "Outside a run, step over zeros eight bytes at a time." index := index + 8 ]
					ifFalse: [
						(start notNil and: [ index - lastNonZero > 32 ]) ifTrue: [
							runs add: (start to: lastNonZero).
							start := nil ].
						index := index + 1 ] ]
			ifFalse: [
				start ifNil: [ start := index ].
				lastNonZero := index.
				index := index + 1 ] ].
	start ifNotNil: [ runs add: (start to: lastNonZero) ].
	^ runs
]

{ #category : 'sections' }
L2PMethodFileWriter >> putFunctionTable [

	self putNumber: machineClass functionSelectors size.
	machineClass functionSelectors do: [ :each | self putString: (each ifNil: [ '' ]) ]
]

{ #category : 'private' }
L2PMethodFileWriter >> putHeaderNumber: anInteger [
	"Four bytes, low byte first: the form of the numbers in the header."

	anInteger < (1 bitShift: 32) ifFalse: [ ^ self fail: anInteger printString , ' does not fit the four bytes a number has in the header' ].
	0 to: 3 do: [ :index | stream nextPut: ((anInteger bitShift: index * -8) bitAnd: 255) ]
]

{ #category : 'sections' }
L2PMethodFileWriter >> putInformation [

	self putNumber: information size.
	information keys asSortedCollection do: [ :key |
		self putString: key.
		self putString: (information at: key) ]
]

{ #category : 'private' }
L2PMethodFileWriter >> putLiteral: anObject of: aMethod [

	anObject isInteger ifTrue: [
		^ anObject >= 0
			  ifTrue: [
				  stream nextPut: L2PMethodFileFormat literalNonNegativeInteger.
				  self putNumber: anObject ]
			  ifFalse: [
				  stream nextPut: L2PMethodFileFormat literalNegativeInteger.
				  self putNumber: anObject negated ] ].
	anObject isSymbol ifTrue: [
		stream nextPut: L2PMethodFileFormat literalSymbol.
		^ self putString: anObject ].
	anObject isString ifTrue: [
		stream nextPut: L2PMethodFileFormat literalString.
		^ self putString: anObject ].
	anObject isArray ifTrue: [
		stream nextPut: L2PMethodFileFormat literalArray.
		self putNumber: anObject size.
		^ anObject do: [ :each | self putLiteral: each of: aMethod ] ].
	^ self fail:
		  'the method ' , aMethod selector , ' has a literal the format has no place for: ' , anObject printString , ' ('
		  , anObject class name , ')'
]

{ #category : 'sections' }
L2PMethodFileWriter >> putMachine [

	self putString: machineClass superclass name
]

{ #category : 'sections' }
L2PMethodFileWriter >> putMemory [

	| memory runs |
	memory := machineClass initialMemory.
	runs := self memoryRunsOf: memory.
	self putNumber: runs size.
	runs do: [ :each |
		self putNumber: machineClass initialMemoryAddress + each first - 1.
		self putNumber: each size.
		stream next: each size putAll: memory startingAt: each first ]
]

{ #category : 'private' }
L2PMethodFileWriter >> putMethod: aMethod [

	| literals |
	self putString: aMethod selector.
	self putNumber: aMethod numArgs.
	self putNumber: aMethod numTemps.
	self putNumber: (aMethod frameSize = CompiledMethod fullFrameSize
			 ifTrue: [ 1 ]
			 ifFalse: [ 0 ]).
	self putNumber: aMethod primitive.
	literals := self literalsOf: aMethod.
	self putNumber: literals size.
	literals do: [ :each | self putLiteral: each of: aMethod ].
	self putNumber: aMethod endPC - aMethod initialPC + 1.
	aMethod initialPC to: aMethod endPC do: [ :index | stream nextPut: (aMethod at: index) ]
]

{ #category : 'sections' }
L2PMethodFileWriter >> putNames [

	| selectors signatures |
	selectors := self selectorsByName.
	signatures := self signaturesByName.
	self putNumber: selectors size.
	selectors keys asSortedCollection do: [ :name |
		| signature |
		self putString: name.
		self putString: (selectors at: name).
		signature := signatures at: name.
		self putNumber: signature size.
		signature do: [ :width | self putNumber: (width ifNil: [ 0 ]) ] ]
]

{ #category : 'private' }
L2PMethodFileWriter >> putNumber: anInteger [
	"Seven bits to a byte, low bits first; the top bit says that more follow."

	| rest |
	rest := anInteger.
	[ rest >= 128 ] whileTrue: [
		stream nextPut: (rest bitAnd: 127) + 128.
		rest := rest bitShift: -7 ].
	stream nextPut: rest
]

{ #category : 'sections' }
L2PMethodFileWriter >> putPortableCode [
	"Every method of the program, as it is: translated methods are plain Sista V1."

	| methods |
	methods := machineClass methods sorted: [ :a :b | a selector <= b selector ].
	self putString: L2PMethodFileFormat portableInstructionSet.
	self putNumber: methods size.
	methods do: [ :each | self putMethod: each ]
]

{ #category : 'sections' }
L2PMethodFileWriter >> putRelocations [
	"The addresses of the words that hold addresses, each as the distance from the one before."

	| last |
	self putNumber: machineClass dataRelocations size.
	last := 0.
	machineClass dataRelocations do: [ :each |
		each >= last ifFalse: [ ^ self fail: 'the addresses of the words that hold addresses are not in rising order' ].
		self putNumber: each - last.
		last := each ]
]

{ #category : 'sections' }
L2PMethodFileWriter >> putRequiredSelectors [

	| required |
	required := self requiredSelectors.
	self putNumber: required size.
	required keys asSortedCollection do: [ :selector |
		self putString: selector.
		self putString: (required at: selector) ]
]

{ #category : 'private' }
L2PMethodFileWriter >> putString: aString [

	| encoded |
	encoded := aString asString utf8Encoded.
	self putNumber: encoded size.
	stream nextPutAll: encoded
]

{ #category : 'private' }
L2PMethodFileWriter >> requiredSelectors [
	"What the program needs from the class above it: selector -> what it stands for. A
	machine class made by an older translator does not keep that list."

	^ (machineClass respondsTo: #requiredSelectors)
		  ifTrue: [ machineClass requiredSelectors ifNil: [ Dictionary new ] ]
		  ifFalse: [ Dictionary new ]
]

{ #category : 'private' }
L2PMethodFileWriter >> section: aTag do: aBlock [
	"Write the content first, to know how long it is."

	| outer content |
	outer := stream.
	stream := WriteStream on: (ByteArray new: 4096).
	aBlock value.
	content := stream contents.
	stream := outer.
	stream nextPutAll: aTag asByteArray.
	self putNumber: content size.
	stream nextPutAll: content
]

{ #category : 'private' }
L2PMethodFileWriter >> selectorsByName [

	^ (machineClass respondsTo: #selectorsByName)
		  ifTrue: [ machineClass selectorsByName ]
		  ifFalse: [ machineClass instVarNamed: #selectorsByName ]
]

{ #category : 'private' }
L2PMethodFileWriter >> signaturesByName [

	^ (machineClass respondsTo: #signaturesByName)
		  ifTrue: [ machineClass signaturesByName ]
		  ifFalse: [ machineClass instVarNamed: #signaturesByName ]
]

{ #category : 'writing' }
L2PMethodFileWriter >> write: aMachineClass toFile: aPath [
	"Answer the size of the file in bytes."

	| bytes file |
	bytes := self bytesOf: aMachineClass.
	file := aPath asFileReference.
	file ensureDelete.
	file binaryWriteStreamDo: [ :out | out nextPutAll: bytes ].
	^ bytes size
]
