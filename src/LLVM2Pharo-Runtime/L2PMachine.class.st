"
I am the machine that translated functions run on. Every function of a translated module is a method of one of my subclasses, and an instance of that subclass is one running copy of the program.

- memory: the linear memory, one ByteArray. C addresses are byte offsets into it. Address 0 is the null pointer; the first bytes are never handed out.
- stackPointer: the top of the C stack inside the linear memory. It grows downwards from the end. Only objects whose address is taken live there; everything else is in method temporaries.
- functionTable: selectors by function number. A function pointer is a function number, and an indirect call looks the selector up here.
- dataBase: how far this machine's variables are from where the program was laid out; 0 unless the program was translated to take its addresses from here (L2PModuleCompiler>>relativeData:) and started with newAt:.

Translated code reads these four instance variables by position, so their order must not change.

My subclasses are created by L2PModuleCompiler, which also fills the class-side variables: the size of the linear memory, the bytes it starts with (only the range the globals are in, laid out and initialized; the rest is zeros and is not kept), the function table, and the selector of each function by its C name.
"
Class {
	#name : 'L2PMachine',
	#superclass : 'Object',
	#instVars : [
		'memory',
		'stackPointer',
		'functionTable',
		'dataBase'
	],
	#classInstVars : [
		'initialMemory',
		'functionSelectors',
		'selectorsByName',
		'signaturesByName',
		'requiredSelectors',
		'initialMemoryAddress',
		'memorySize',
		'dataRelocations'
	],
	#category : 'LLVM2Pharo-Runtime',
	#package : 'LLVM2Pharo-Runtime'
}

{ #category : 'accessing' }
L2PMachine class >> dataRelocations [
	"Where the initial memory holds addresses of the program's own variables: offsets into
	initialMemory of 32-bit words. A machine whose variables are moved adds its base to each."

	^ dataRelocations ifNil: [ #(  ) ]
]

{ #category : 'accessing' }
L2PMachine class >> dataRelocations: anArray [

	dataRelocations := anArray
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
L2PMachine class >> newAt: aBase [
	"A machine whose variables are aBase bytes above where the program was laid out. The
	program must have been translated with relativeData: true."

	^ self new moveDataTo: aBase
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

{ #category : 'initialization' }
L2PMachine >> moveDataTo: aBase [

	| first initial |
	initial := self class initialMemory.
	first := self class initialMemoryAddress.
	memory := ByteArray new: self class memorySize.
	memory
		replaceFrom: aBase + first + 1
		to: aBase + first + initial size
		with: initial
		startingAt: 1.
	self class dataRelocations do: [ :offset |
		| address |
		address := aBase + first + offset.
		memory uint32AtOffset: address put: (memory uint32AtOffset: address) + aBase ].
	dataBase := aBase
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

{ #category : 'accessing' }
L2PMachine >> stackPointer [

	^ stackPointer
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
