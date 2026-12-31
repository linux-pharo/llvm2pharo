"
I am the machine that translated functions run on. Every function of a translated module is a method of one of my subclasses, and an instance of that subclass is one running copy of the program.

- memory: the linear memory, one ByteArray. C addresses are byte offsets into it. Address 0 is the null pointer; the first bytes are never handed out.
- stackPointer: the top of the C stack inside the linear memory. It grows downwards from the end. Only objects whose address is taken live there; everything else is in method temporaries.
- functionTable: selectors by function number. A function pointer is a function number, and an indirect call looks the selector up here.

Translated code reads these three instance variables by position, so their order must not change.

My subclasses are created by L2PModuleCompiler, which also fills the class-side variables: the initial memory image (globals laid out and initialized), the function table, and the selector of each function by its C name.
"
Class {
	#name : 'L2PMachine',
	#superclass : 'Object',
	#instVars : [
		'memory',
		'stackPointer',
		'functionTable'
	],
	#classInstVars : [
		'initialMemory',
		'functionSelectors',
		'selectorsByName'
	],
	#category : 'LLVM2Pharo-Runtime',
	#package : 'LLVM2Pharo-Runtime'
}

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

	^ initialMemory
]

{ #category : 'accessing' }
L2PMachine class >> initialMemory: aByteArray [

	initialMemory := aByteArray
]

{ #category : 'accessing' }
L2PMachine class >> selectorOf: aFunctionName [

	^ selectorsByName at: aFunctionName
]

{ #category : 'accessing' }
L2PMachine class >> selectorsByName: aDictionary [

	selectorsByName := aDictionary
]

{ #category : 'calling' }
L2PMachine >> call: aFunctionName [

	^ self call: aFunctionName withArguments: #(  )
]

{ #category : 'calling' }
L2PMachine >> call: aFunctionName withArguments: anArray [
	"Call a translated function by its name in the source program. Arguments and result are
	unsigned integers: -1 as a 32-bit int is 16rFFFFFFFF."

	^ self perform: (self class selectorOf: aFunctionName) withArguments: anArray
]

{ #category : 'initialization' }
L2PMachine >> initialize [

	super initialize.
	memory := self class initialMemory copy.
	stackPointer := memory size.
	functionTable := self class functionSelectors
]

{ #category : 'accessing' }
L2PMachine >> memory [

	^ memory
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
