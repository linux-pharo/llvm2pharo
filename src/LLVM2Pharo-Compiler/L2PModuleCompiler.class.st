"
I turn an L2PModule into a subclass of L2PMachine: one method per function, and a memory image with the globals in place.

I do the part of a linker's work that a single module needs:
- every function gets a number (1, 2, 3, ...), which is its address as a function pointer, and a selector;
- every global gets an address in the linear memory, and its initializer is written there, with the addresses of other globals and functions filled in.

When the module uses something that is not supported, I do not stop at the first case. I translate everything, collect each case with the function it was met in, and then signal one L2PUnsupported that lists them all with their counts.

	machineClass := L2PModuleCompiler new compile: (L2PBitcodeReader readFile: 'build/c/basics.bc').
	machineClass new call: 'mix_loop' withArguments: #( 1 10 )
"
Class {
	#name : 'L2PModuleCompiler',
	#superclass : 'Object',
	#instVars : [
		'module',
		'memorySize',
		'addresses',
		'functionNumbers',
		'selectors',
		'unsupported',
		'hostHooks'
	],
	#category : 'LLVM2Pharo-Compiler',
	#package : 'LLVM2Pharo-Compiler'
}

{ #category : 'compiling' }
L2PModuleCompiler class >> compileFile: aPath [

	^ self new compile: (L2PBitcodeReader readFile: aPath)
]

{ #category : 'linking' }
L2PModuleCompiler >> addressOf: aValue [
	"The integer that stands for a global, a function or a constant address expression."

	aValue isFunction ifTrue: [ ^ functionNumbers at: aValue ].
	aValue isGlobal ifTrue: [ ^ addresses at: aValue ].
	aValue isConstantInteger ifTrue: [ ^ aValue value ].
	aValue isUndefined ifTrue: [ ^ 0 ].
	(aValue isKindOf: L2PConstantExpression) ifTrue: [
		| left right |
		left := self addressOf: aValue operands first.
		right := self addressOf: aValue operands second.
		^ (aValue opcode == #add
			   ifTrue: [ left + right ]
			   ifFalse: [ left - right ]) bitAnd: aValue type mask ].
	^ (self addressOf: aValue base) + aValue offset
]

{ #category : 'linking' }
L2PModuleCompiler >> argumentCountOf: aFunction [
	"A variadic function takes one more argument than it declares: the address of the
	undeclared ones, which the caller has written to the C stack."

	^ aFunction parameters size + (aFunction isVariadic
		   ifTrue: [ 1 ]
		   ifFalse: [ 0 ])
]

{ #category : 'linking' }
L2PModuleCompiler >> assignFunctionNumbers [
	"Intrinsics are expanded in place and never called, so they get no number."

	(module functions reject: [ :each | each isIntrinsic ]) doWithIndex: [ :each :index |
		functionNumbers at: each put: index.
		selectors at: each put: (self newSelectorFor: each) ]
]

{ #category : 'linking' }
L2PModuleCompiler >> buildMemory [

	| memory |
	memory := ByteArray new: memorySize.
	module globals do: [ :each |
		each isDeclaration ifFalse: [ self write: each initializer at: (addresses at: each) into: memory ] ].
	^ memory
]

{ #category : 'compiling' }
L2PModuleCompiler >> compile: aModule [

	| methods machineClass |
	module := aModule.
	unsupported addAll: module unsupportedEntries.
	self assignFunctionNumbers.
	self layOutGlobals.
	methods := module definedFunctions collect: [ :each |
		           each -> (L2PFunctionCompiler new compile: each for: self) ].
	machineClass := L2PMachine newAnonymousSubclass.
	machineClass
		initialMemory: self buildMemory;
		functionSelectors: self functionTable;
		selectorsByName: self selectorsByName;
		signaturesByName: self signaturesByName.
	self signalUnsupported.
	methods do: [ :each |
		| selector |
		selector := selectors at: each key.
		each value selector: selector.
		machineClass addSelectorSilently: selector withMethod: each value ].
	^ machineClass
]

{ #category : 'linking' }
L2PModuleCompiler >> firstDataAddress [
	"The first 64 KiB stay unused, so that a null pointer and small offsets from it are never
	valid data. Kernel code relies on that: it treats an address below the page size as a
	pointer that cannot be followed."

	^ 65536
]

{ #category : 'linking' }
L2PModuleCompiler >> functionTable [

	| table |
	table := Array new: functionNumbers size.
	functionNumbers keysAndValuesDo: [ :function :number | table at: number put: (selectors at: function) ].
	^ table
]

{ #category : 'linking' }
L2PModuleCompiler >> hostHooks [
	"What the translated code expects from whoever runs it, beyond the functions the module
	declares: selector -> what it stands for (an intrinsic's name, or assembler text)."

	^ hostHooks
]

{ #category : 'linking' }
L2PModuleCompiler >> hostSelectorFor: aDescription argumentCount: anInteger [
	"The selector that stands for something only the host can do: an intrinsic of the
	architecture the bitcode was compiled for, or inline assembly. The machine class must
	implement it; translated code sends it to self."

	| base selector |
	base := hostHooks keyAtValue: aDescription ifAbsent: [ nil ].
	base ifNotNil: [ ^ base ].
	selector := 'host_' , ((aDescription beginsWith: 'llvm.')
		             ifTrue: [ (aDescription allButFirst: 5) collect: [ :each | each isAlphaNumeric ifTrue: [ each ] ifFalse: [ $_ ] ] ]
		             ifFalse: [ 'assembly' , (hostHooks size + 1) printString ]).
	anInteger > 0 ifTrue: [
		selector := selector , ':'.
		anInteger - 1 timesRepeat: [ selector := selector , '_:' ] ].
	hostHooks at: selector asSymbol put: aDescription.
	^ selector asSymbol
]

{ #category : 'initialization' }
L2PModuleCompiler >> initialize [

	super initialize.
	memorySize := 1024 * 1024.
	addresses := IdentityDictionary new.
	functionNumbers := IdentityDictionary new.
	selectors := IdentityDictionary new.
	unsupported := OrderedCollection new.
	hostHooks := Dictionary new
]

{ #category : 'linking' }
L2PModuleCompiler >> layOutGlobals [

	| next |
	next := self firstDataAddress.
	module globals do: [ :each |
		each isDeclaration
			ifTrue: [
				self noteUnsupported: 'the external global @' , each name in: 'the module'.
				addresses at: each put: 0 ]
			ifFalse: [
				next := next + each alignment - 1 // each alignment * each alignment.
				addresses at: each put: next.
				next := next + each valueType byteSize ] ].
	"Leave at least as much room for the stack and the heap as the globals take."
	[ next > (memorySize // 2) ] whileTrue: [ memorySize := memorySize * 2 ]
]

{ #category : 'accessing' }
L2PModuleCompiler >> memorySize: anInteger [
	"Size of the linear memory in bytes. Globals start low, the stack starts at the end. The
	size is doubled as often as needed for the globals to fill at most half of it."

	memorySize := anInteger
]

{ #category : 'linking' }
L2PModuleCompiler >> newSelectorFor: aFunction [
	"fn_<name>, then one keyword part per argument: fn_add, fn_add:, fn_add:_:. (See argumentCountOf:.)
	The prefix keeps a C function called size or error: away from the methods of Object."

	| base selector |
	base := 'fn_' , (aFunction name collect: [ :character |
		         (character isAlphaNumeric or: [ character = $_ ])
			         ifTrue: [ character ]
			         ifFalse: [ $_ ] ]).
	[ selectors values anySatisfy: [ :each | (each copyUpTo: $:) = base ] ] whileTrue: [ base := base , '_' ].
	selector := base.
	(self argumentCountOf: aFunction) > 0 ifTrue: [
		selector := selector , ':'.
		(self argumentCountOf: aFunction) - 1 timesRepeat: [ selector := selector , '_:' ] ].
	^ selector asSymbol
]

{ #category : 'reporting' }
L2PModuleCompiler >> noteUnsupported: what in: where [

	unsupported add: what -> where
]

{ #category : 'linking' }
L2PModuleCompiler >> selectorOf: aFunction [

	^ selectors at: aFunction
]

{ #category : 'linking' }
L2PModuleCompiler >> selectorsByName [

	| byName |
	byName := Dictionary new.
	selectors keysAndValuesDo: [ :function :selector | byName at: function name put: selector ].
	^ byName
]

{ #category : 'reporting' }
L2PModuleCompiler >> signalUnsupported [

	unsupported ifNotEmpty: [ L2PUnsupported new entries: unsupported; signal ]
]

{ #category : 'linking' }
L2PModuleCompiler >> signaturesByName [
	"For calls from outside: the widths of the parameters and of the result of every function."

	| byName width |
	width := [ :type | type isInteger ifTrue: [ type bits ] ifFalse: [ nil ] ].
	byName := Dictionary new.
	selectors keysDo: [ :function |
		byName
			at: function name
			put: (function parameters collect: [ :each | width value: each type ]) asArray , { (width value: function returnType) } ].
	^ byName
]

{ #category : 'linking' }
L2PModuleCompiler >> write: aConstant at: anAddress into: aByteArray [

	| size |
	aConstant isUndefined ifTrue: [ ^ self ].
	(aConstant isKindOf: L2PConstantAggregate) ifTrue: [
		^ aConstant elements do: [ :each | self write: each value at: anAddress + each key into: aByteArray ] ].
	size := aConstant type byteSize.
	(aConstant type isInteger or: [ aConstant type isPointer ]) ifFalse: [
		^ self noteUnsupported: 'a global initializer of type ' , aConstant type printString in: 'the module' ].
	aByteArray
		perform: (#( #uint8AtOffset:put: #uint16AtOffset:put: nil #uint32AtOffset:put: nil nil nil #uint64AtOffset:put: ) at: size)
		with: anAddress
		with: (aConstant isConstantInteger
				 ifTrue: [ aConstant value ]
				 ifFalse: [ self addressOf: aConstant ])
]
