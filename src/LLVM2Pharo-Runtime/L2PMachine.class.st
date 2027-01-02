"
I am the machine that translated functions run on. Every function of a translated module is a method of one of my subclasses, and an instance of that subclass is one running copy of the program.

- memory: the linear memory, one ByteArray. C addresses are byte offsets into it. Address 0 is the null pointer; the first bytes are never handed out.
- stackPointer: the top of the C stack inside the linear memory. It grows downwards from the end. Only objects whose address is taken live there; everything else is in method temporaries.
- functionTable: selectors by function number. A function pointer is a function number, and an indirect call looks the selector up here.
- dataBase: how far this machine's variables are from where the program was laid out. Only the methods of a program that can be placed read it (below); 0 otherwise.
- threadPointer: the address that the thread-local variables of the thread I run lie below (L2PModuleCompiler>>threadOffsetOf:). nil until whoever starts the thread sets it.

The floating point translated code computes with is in my superclass.

Translated code reads these five instance variables by position, so their order must not change.

My subclasses are created by L2PModuleCompiler, which also fills the class-side variables: the size of the linear memory, the bytes it starts with (only the range the globals are in, laid out and initialized; the rest is zeros and is not kept), the function table, and the selector of each function by its C name.

A program that can be placed (L2PModuleCompiler>>relativeData:) holds no address of its own variables in its methods: where a function names a variable, its method adds dataBase to the address the variable was laid out at. One class then serves machines whose variables are in different places, and several of them in one memory. Its class also knows where the variables were laid out (dataAddress), what room they take (dataSize, dataAlignment), and which words of their initial contents hold addresses of variables (dataRelocations); placeDataIn:at: writes the initial contents anywhere and adjusts those words.

	machine := machineClass newAt: 16r30000.            ""a memory of its own, the variables from there on""
	base := machineClass placeDataIn: memory at: 16r30000.   ""or in a memory that exists; the answer is the dataBase to run with""
"
Class {
	#name : 'L2PMachine',
	#superclass : 'L2PFloatingPoint',
	#instVars : [
		'memory',
		'stackPointer',
		'functionTable',
		'dataBase',
		'threadPointer'
	],
	#classVars : [
		'Zeros'
	],
	#classInstVars : [
		'initialMemory',
		'functionSelectors',
		'selectorsByName',
		'signaturesByName',
		'requiredSelectors',
		'initialMemoryAddress',
		'memorySize',
		'dataAddress',
		'dataSize',
		'dataAlignment',
		'dataRelocations'
	],
	#category : 'LLVM2Pharo-Runtime',
	#package : 'LLVM2Pharo-Runtime'
}

{ #category : 'placing' }
L2PMachine class >> canBePlaced [
	"Whether the methods take the addresses of the program's variables from the machine's
	dataBase, so that the variables can be anywhere (L2PModuleCompiler>>relativeData:)."

	^ dataRelocations notNil
]

{ #category : 'placing' }
L2PMachine class >> dataAddress [
	"Where the program's variables were laid out: the address the first of them would have
	in a machine whose dataBase is 0. Of a program that can be placed."

	^ dataAddress
]

{ #category : 'placing' }
L2PMachine class >> dataAddress: anAddress size: aSize alignment: anAlignment relocations: anArray [
	"What L2PModuleCompiler and L2PMethodFileLoader know about a program that can be placed."

	dataAddress := anAddress.
	dataSize := aSize.
	dataAlignment := anAlignment.
	dataRelocations := anArray
]

{ #category : 'placing' }
L2PMachine class >> dataAlignment [
	"What the address the variables are placed at must be a multiple of."

	^ dataAlignment
]

{ #category : 'placing' }
L2PMachine class >> dataRelocations [
	"Where the initial contents of the variables hold addresses of the program's own
	variables: the addresses, as laid out and in order, of 32-bit words. Whoever places the
	variables elsewhere adds to each word how far they moved. nil for a program that cannot
	be placed."

	^ dataRelocations
]

{ #category : 'placing' }
L2PMachine class >> dataSize [
	"How many bytes the program's variables take from dataAddress on, those that start as
	zeros included."

	^ dataSize
]

{ #category : 'accessing' }
L2PMachine class >> functionSelectors [

	^ functionSelectors
]

{ #category : 'accessing' }
L2PMachine class >> functionSelectors: anArray [

	functionSelectors := anArray
]

{ #category : 'accessing' }
L2PMachine class >> initialMemory [
	"The bytes the linear memory starts with from initialMemoryAddress on. Every other byte
	of it starts as zero."

	^ initialMemory
]

{ #category : 'accessing' }
L2PMachine class >> initialMemory: aByteArray [

	initialMemory := aByteArray
]

{ #category : 'accessing' }
L2PMachine class >> initialMemoryAddress [

	^ initialMemoryAddress ifNil: [ 0 ]
]

{ #category : 'accessing' }
L2PMachine class >> initialMemoryAddress: anAddress [

	initialMemoryAddress := anAddress
]

{ #category : 'initialization' }
L2PMachine class >> initialize [

	Zeros := ByteArray new: 4096
]

{ #category : 'instance creation' }
L2PMachine class >> installMethods: aCollection [
	"Make the methods of aCollection, associations from selector to method, the methods of
	this class, which was made a moment ago: it has no methods, no instances and no
	subclasses.

	They are installed together, and the VM is told only of the selectors that a class above
	has a method for. What the VM remembers of a selector is where sends of it led, by the
	index of the receiver's class. This class never had a receiver, so there is nothing of
	it to forget, but its index may have belonged to a class that was collected, and the VM
	does not unlink the sends of that class that led to a method it inherited. If that
	method is above this class too, telling the VM is what keeps such a send from skipping
	the new method."

	| dictionary |
	(methodDict isEmpty and: [ self subclasses isEmpty ]) ifFalse: [
		^ self error: 'methods can only be installed together in a class that was just made' ].
	"One made for fewer than three has no free slot when they are in, and a selector that is
	not there is found missing by getting to a free slot."
	dictionary := MethodDictionary new: (aCollection size max: 3).
	aCollection do: [ :each | dictionary at: each key putWithoutFlushingCache: each value ].
	self methodDict: dictionary.
	aCollection do: [ :each | (superclass canUnderstand: each key) ifTrue: [ each key flushCache ] ]
]

{ #category : 'accessing' }
L2PMachine class >> memorySize [
	"The size of the linear memory in bytes."

	^ memorySize ifNil: [ self initialMemoryAddress + initialMemory size ]
]

{ #category : 'accessing' }
L2PMachine class >> memorySize: anInteger [

	memorySize := anInteger
]

{ #category : 'accessing' }
L2PMachine class >> missingSelectors [
	"The required selectors that no class above the program implements, in order. A
	program that has some runs until it sends one of them; whoever starts it can name them
	first (requiredSelectors says what each stands for)."

	^ (self requiredSelectors keys reject: [ :each | self canUnderstand: each ]) asSortedCollection asArray
]

{ #category : 'instance creation' }
L2PMachine class >> newAt: anAddress [
	"A machine with a memory of its own in which the program's variables start at anAddress,
	a multiple of dataAlignment. The program must be one that can be placed."

	^ self basicNew setMemory: (ByteArray new: self memorySize) dataAt: anAddress
]

{ #category : 'instance creation' }
L2PMachine class >> newIn: aByteArray at: anAddress [
	"A machine in a memory that exists, with the program's variables from anAddress on,
	where the memory is zeros. Several machines can live in one memory this way; each call
	of one must be over before another is called, as they all start their stack at the end."

	^ self basicNew setMemory: aByteArray dataAt: anAddress
]

{ #category : 'instance creation' }
L2PMachine class >> newMemory [
	"A linear memory as the program expects to find it when it starts."

	| memory |
	memory := ByteArray new: self memorySize.
	memory
		replaceFrom: self initialMemoryAddress + 1
		to: self initialMemoryAddress + initialMemory size
		with: initialMemory
		startingAt: 1.
	^ memory
]

{ #category : 'placing' }
L2PMachine class >> placeDataIn: aByteArray at: anAddress [
	"Write the initial contents of the program's variables into aByteArray so that they
	start at anAddress, and answer the dataBase of a machine that runs there. The range must
	be zeros: the variables that start as zeros are not written. The words that hold
	addresses of variables get the address the variable has here."

	| base |
	self canBePlaced ifFalse: [ ^ self error: 'The methods of this program hold the addresses of its variables; they cannot be placed elsewhere' ].
	base := anAddress - dataAddress.
	aByteArray
		replaceFrom: base + self initialMemoryAddress + 1
		to: base + self initialMemoryAddress + initialMemory size
		with: initialMemory
		startingAt: 1.
	dataRelocations do: [ :each |
		aByteArray
			uint32AtOffset: base + each
			put: ((aByteArray uint32AtOffset: base + each) + base bitAnd: 16rFFFFFFFF) ].
	^ base
]

{ #category : 'accessing' }
L2PMachine class >> requiredSelectors [
	"What the program sends to self without defining it: the functions it only declares, and
	the things only a host can do (assembler text, intrinsics of another machine). A class
	above the program in the hierarchy has to implement them. selector -> what it stands for."

	^ requiredSelectors ifNil: [ Dictionary new ]
]

{ #category : 'accessing' }
L2PMachine class >> requiredSelectors: aDictionary [

	requiredSelectors := aDictionary
]

{ #category : 'instance creation' }
L2PMachine class >> restore: aByteArray [
	"Make a linear memory that has been used what a new one is."

	aByteArray atAllPut: 0.
	aByteArray
		replaceFrom: self initialMemoryAddress + 1
		to: self initialMemoryAddress + initialMemory size
		with: initialMemory
		startingAt: 1
]

{ #category : 'accessing' }
L2PMachine class >> selectorOf: aFunctionName [

	^ selectorsByName at: aFunctionName
]

{ #category : 'accessing' }
L2PMachine class >> selectorsByName [
	"The selector of each function, by the function's name in the source program."

	^ selectorsByName
]

{ #category : 'accessing' }
L2PMachine class >> selectorsByName: aDictionary [

	selectorsByName := aDictionary
]

{ #category : 'accessing' }
L2PMachine class >> signatureOf: aFunctionName [
	"The widths in bits of the parameters, then of the result; nil where it is not an integer."

	^ signaturesByName at: aFunctionName
]

{ #category : 'accessing' }
L2PMachine class >> signaturesByName [

	^ signaturesByName
]

{ #category : 'accessing' }
L2PMachine class >> signaturesByName: aDictionary [

	signaturesByName := aDictionary
]

{ #category : 'converting' }
L2PMachine class >> signed: anInteger bits: aWidthOrNil [
	"From the unsigned form to the form translated code keeps a value of that width in."

	^ (aWidthOrNil notNil and: [ aWidthOrNil > 60 and: [ anInteger >= (1 bitShift: aWidthOrNil - 1) ] ])
		  ifTrue: [ anInteger - (1 bitShift: aWidthOrNil) ]
		  ifFalse: [ anInteger ]
]

{ #category : 'converting' }
L2PMachine class >> unsigned: anObject bits: aWidthOrNil [
	"From the form translated code keeps a value of that width in to the unsigned form."

	^ (aWidthOrNil notNil and: [ aWidthOrNil > 60 and: [ anObject < 0 ] ])
		  ifTrue: [ anObject + (1 bitShift: aWidthOrNil) ]
		  ifFalse: [ anObject ]
]

{ #category : 'calling' }
L2PMachine >> call: aFunctionName [

	^ self call: aFunctionName withArguments: #(  )
]

{ #category : 'calling' }
L2PMachine >> call: aFunctionName withArguments: anArray [
	"Call a translated function by its name in the source program. Arguments and result are
	unsigned integers here, whatever their width: -1 as a 32-bit int is 16rFFFFFFFF, as a
	64-bit one 16rFFFFFFFFFFFFFFFF. (The methods themselves keep 64-bit values signed; a
	direct send of fn_... takes and answers them that way.)"

	| signature result |
	signature := self class signatureOf: aFunctionName.
	result := self
		          perform: (self class selectorOf: aFunctionName)
		          withArguments: (anArray withIndexCollect: [ :each :index |
				           self class signed: each bits: (signature at: index ifAbsent: [ nil ]) ]).
	^ self class unsigned: result bits: signature last
]

{ #category : 'calling' }
L2PMachine >> clearMemoryAt: anAddress size: aSize [
	"Write aSize zeros. Translated code sends this for llvm.memset. from:to:put: does the
	same with a copy for every doubling of what is written, which for a short range costs
	many times the one copy of zeros here."

	aSize <= 4096
		ifTrue: [ memory replaceFrom: anAddress + 1 to: anAddress + aSize with: Zeros startingAt: 1 ]
		ifFalse: [ memory from: anAddress + 1 to: anAddress + aSize put: 0 ]
]

{ #category : 'accessing' }
L2PMachine >> dataBase [
	"How far my variables are from where the program was laid out."

	^ dataBase
]

{ #category : 'initialization' }
L2PMachine >> initialize [

	super initialize.
	memory := self class newMemory.
	dataBase := 0.
	stackPointer := memory size.
	functionTable := self class functionSelectors
]

{ #category : 'accessing' }
L2PMachine >> memory [

	^ memory
]

{ #category : 'calling' }
L2PMachine >> populationCountOf: anInteger [
	"The number of 1 bits in a non-negative integer. Translated code sends this for llvm.ctpop."

	| count rest |
	count := 0.
	rest := anInteger.
	[ rest = 0 ] whileFalse: [
		count := count + (rest bitAnd: 1).
		rest := rest bitShift: -1 ].
	^ count
]

{ #category : 'calling' }
L2PMachine >> reverseBitsOf: anInteger width: aWidth [
	"The lowest aWidth bits of a non-negative integer in the opposite order. Translated code
	sends this for llvm.bitreverse."

	| result rest |
	result := 0.
	rest := anInteger.
	aWidth timesRepeat: [
		result := (result bitShift: 1) + (rest bitAnd: 1).
		rest := rest bitShift: -1 ].
	^ result
]

{ #category : 'initialization' }
L2PMachine >> setMemory: aByteArray dataAt: anAddress [

	memory := aByteArray.
	dataBase := self class placeDataIn: memory at: anAddress.
	stackPointer := memory size.
	functionTable := self class functionSelectors
]

{ #category : 'accessing' }
L2PMachine >> stackPointer [

	^ stackPointer
]

{ #category : 'accessing' }
L2PMachine >> threadPointer [

	^ threadPointer
]

{ #category : 'accessing' }
L2PMachine >> threadPointer: anAddress [
	"The thread-local variables of the thread I run end at anAddress."

	threadPointer := anAddress
]

{ #category : 'calling' }
L2PMachine >> unreachable [
	"Translated code sends this where the program has an `unreachable`: a place it promised
	never to get to, such as after a call that does not return."

	^ self error: 'The program reached a place it declared unreachable'
]

{ #category : 'calling' }
L2PMachine >> unsupportedFunction: aFunctionName because: aString [
	"The method of a function that could not be translated sends this when it is called."

	^ self error: aFunctionName , ' was not translated: ' , aString
]

{ #category : 'calling' }
L2PMachine >> unsupportedInstructionIn: aFunctionName because: aString [
	"A function sends this where it holds an instruction that could not be translated."

	^ self error: aFunctionName , ' got to what was not translated: ' , aString
]
