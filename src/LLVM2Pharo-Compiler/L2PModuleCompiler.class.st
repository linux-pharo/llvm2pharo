"
I turn an L2PModule into a subclass of L2PMachine: one method per function, and a memory image with the globals in place.

I do the part of a linker's work that a single module needs:
- every function gets a number (1, 2, 3, ...), which is its address as a function pointer, and a selector;
- every global gets an address in the linear memory, and its initializer is written there, with the addresses of other globals and functions filled in.

Where the numbers and the addresses start can be chosen (firstFunctionNumber:, firstDataAddress:), for a program that is not alone in its memory. dataEnd and dataAlignment say what room the globals took; layOut: finds that out without translating anything.

With relativeData: true the methods hold no address of a global. They add the machine's dataBase to the address the global was laid out at, and the class lists the words of the initial memory that hold such addresses, so that the globals can be placed anywhere, and differently for every machine (L2PMachine class>>placeDataIn:at:). A program that has its memory to itself, like a kernel, does not need that and is translated without.

Thread-local variables are laid out together, after the others. What is written there is what every thread's copy starts with; whoever starts a thread (the C library) copies it to just below the address that becomes the machine's threadPointer. A program finds it by three symbols that it declares as external variables: __tls_start and __tls_end are the addresses where it begins and ends, and the address of __tls_align is not an address but the alignment the copies need.

Functions marked as constructors and destructors reach a module as lists (llvm.global_ctors, llvm.global_dtors). I write their numbers, in the order of their priorities, to two tables that a program finds by symbols it declares, as a linker does: __init_array_start and __init_array_end, __fini_array_start and __fini_array_end. Calling them is the C library's work.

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
		'hostHooks',
		'layoutRules',
		'machineSuperclass',
		'stubUnsupported',
		'stubbedFunctions',
		'selectorBases',
		'firstDataAddress',
		'firstFunctionNumber',
		'dataLimit',
		'dataAlignment',
		'partlyTranslatedFunctions',
		'reasons',
		'currentNotes',
		'currentStops',
		'relativeData',
		'dataRelocations',
		'unplacedGlobals',
		'threadDataStart',
		'threadDataEnd',
		'threadDataAlignment',
		'functionArrays'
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
	undeclared ones, which the caller has written to the C stack. A method takes 15 arguments
	at most; a function with more gets those from the 15th on in the same way."

	^ aFunction parameters size + (aFunction isVariadic
		   ifTrue: [ 1 ]
		   ifFalse: [ 0 ]) min: 15
]

{ #category : 'linking' }
L2PModuleCompiler >> assignFunctionNumbers [
	"Intrinsics are expanded in place and never called, so they get no number."

	(module functions reject: [ :each | each isIntrinsic ]) doWithIndex: [ :each :index |
		functionNumbers at: each put: firstFunctionNumber + index - 1.
		selectors at: each put: (self newSelectorFor: each) ]
]

{ #category : 'linking' }
L2PModuleCompiler >> basesIn: aValue [
	"How often the place of the program's globals is part of the address aValue stands for:
	once in the address of a global, not at all in a number, in a function number or in the
	address of a global that nothing defines (which is 0), and by the rules of arithmetic in
	a sum or a difference of those."

	aValue isFunction ifTrue: [ ^ 0 ].
	aValue isGlobal ifTrue: [ ^ (unplacedGlobals includes: aValue) ifTrue: [ 0 ] ifFalse: [ 1 ] ].
	aValue isConstantInteger ifTrue: [ ^ 0 ].
	aValue isUndefined ifTrue: [ ^ 0 ].
	(aValue isKindOf: L2PConstantExpression) ifTrue: [
		^ aValue opcode == #add
			  ifTrue: [ (self basesIn: aValue operands first) + (self basesIn: aValue operands second) ]
			  ifFalse: [ (self basesIn: aValue operands first) - (self basesIn: aValue operands second) ] ].
	^ self basesIn: aValue base
]

{ #category : 'linking' }
L2PModuleCompiler >> buildMemory [
	"The bytes of the linear memory from firstDataAddress up to dataEnd, with the globals
	written. The rest of the memory starts as zeros and is not kept anywhere."

	| base memory |
	base := self firstDataAddress.
	memory := ByteArray new: dataLimit - base.
	dataRelocations := OrderedCollection new.
	module globals do: [ :each |
		each isDeclaration ifFalse: [ self write: each initializer at: (addresses at: each) - base into: memory ] ].
	functionArrays do: [ :each |
		each value doWithIndex: [ :function :index |
			memory uint32AtOffset: each key - base + (index - 1 * 4) put: (self addressOf: function) ] ].
	^ memory
]

{ #category : 'compiling' }
L2PModuleCompiler >> compile: aModule [

	| methods machineClass |
	module := aModule.
	unsupported addAll: module unsupportedEntries.
	self assignFunctionNumbers.
	self layOutGlobals.
	methods := module definedFunctions collect: [ :each | each -> (self methodFor: each) ].
	currentNotes := nil.
	machineClass := machineSuperclass newAnonymousSubclass.
	machineClass
		initialMemory: self buildMemory;
		initialMemoryAddress: self firstDataAddress;
		memorySize: memorySize;
		functionSelectors: self functionTable;
		selectorsByName: self selectorsByName;
		signaturesByName: self signaturesByName.
	relativeData ifTrue: [
		machineClass
			dataAddress: self firstDataAddress
			size: dataLimit - self firstDataAddress
			alignment: dataAlignment
			relocations: dataRelocations asSortedCollection asArray ].
	machineClass requiredSelectors: self requiredSelectors.
	stubUnsupported ifFalse: [ self signalUnsupported ].
	machineClass installMethods: (methods collect: [ :each |
			 | selector |
			 selector := selectors at: each key.
			 each value selector: selector.
			 selector -> each value ]).
	^ machineClass
]

{ #category : 'accessing' }
L2PModuleCompiler >> dataAlignment [
	"The largest alignment that a global or a layout rule asked for. firstDataAddress has to
	be a multiple of it. Known once the globals are laid out (compile: or layOut:)."

	^ dataAlignment
]

{ #category : 'accessing' }
L2PModuleCompiler >> dataEnd [
	"The address after the last global. Known once the globals are laid out (compile: or
	layOut:)."

	^ dataLimit
]

{ #category : 'accessing' }
L2PModuleCompiler >> firstDataAddress [

	^ firstDataAddress
]

{ #category : 'accessing' }
L2PModuleCompiler >> firstDataAddress: anAddress [
	"Where the globals start. Unless told otherwise the first 64 KiB stay unused, so that a
	null pointer and small offsets from it are never valid data. Kernel code relies on that:
	it treats an address below the page size as a pointer that cannot be followed."

	firstDataAddress := anAddress
]

{ #category : 'accessing' }
L2PModuleCompiler >> firstFunctionNumber: anInteger [
	"The number of the first function, 1 unless told otherwise. A program that hands function
	pointers to someone for whom small numbers mean something else starts higher: for a
	signal handler, 0 and 1 are `default` and `ignore`."

	firstFunctionNumber := anInteger
]

{ #category : 'reporting' }
L2PModuleCompiler >> forgetUnsupportedOf: aFunction [
	"The function is about to be compiled again in another way; drop what the first try noted."

	unsupported := unsupported reject: [ :each | each value = aFunction name ].
	currentNotes := OrderedCollection new.
	currentStops := 0
]

{ #category : 'linking' }
L2PModuleCompiler >> functionTable [

	| table |
	table := Array new: firstFunctionNumber - 1 + functionNumbers size.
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
	firstDataAddress := 65536.
	firstFunctionNumber := 1.
	addresses := IdentityDictionary new.
	functionNumbers := IdentityDictionary new.
	selectors := IdentityDictionary new.
	unsupported := OrderedCollection new.
	hostHooks := Dictionary new.
	layoutRules := #(  ).
	machineSuperclass := L2PMachine.
	stubUnsupported := false.
	stubbedFunctions := OrderedCollection new.
	partlyTranslatedFunctions := OrderedCollection new.
	reasons := IdentityDictionary new.
	relativeData := false.
	functionArrays := OrderedCollection new.
	unplacedGlobals := IdentitySet new.
	selectorBases := Set new
]

{ #category : 'compiling' }
L2PModuleCompiler >> layOut: aModule [
	"Place the globals of aModule and translate nothing, to learn what room they need before
	deciding where they go: ask dataEnd and dataAlignment afterwards. Compiling takes another
	compiler."

	module := aModule.
	self layOutGlobals
]

{ #category : 'linking' }
L2PModuleCompiler >> layOutGlobals [
	"Give every global an address. The layout rules are followed in order (see layoutFile:);
	globals that no rule placed come after them, in the order of the module."

	| next place |
	next := self firstDataAddress.
	dataLimit := next.
	dataAlignment := 1.
	place := [ :global |
	         next := next + global alignment - 1 // global alignment * global alignment.
	         addresses at: global put: next.
	         next := next + global valueType byteSize.
	         dataAlignment := dataAlignment max: global alignment.
	         dataLimit := dataLimit max: next ].
	layoutRules do: [ :rule |
		rule key == #align ifTrue: [
			next := next + rule value - 1 // rule value * rule value.
			dataAlignment := dataAlignment max: rule value ].
		rule key == #sym ifTrue: [
			(module globals detect: [ :each | each name = rule value and: [ each isDeclaration ] ] ifNone: [ nil ])
				ifNotNil: [ :global | addresses at: global put: next ] ].
		rule key == #sec ifTrue: [
			module globals do: [ :each |
				((each isDeclaration or: [ each isThreadLocal ]) not and: [ (addresses includesKey: each) not and: [ rule value match: each section ] ])
					ifTrue: [ place value: each ] ] ] ].
	layoutRules do: [ :rule |
		rule key == #alias ifTrue: [
			(module globals detect: [ :each | each name = rule value first and: [ each isDeclaration ] ] ifNone: [ nil ])
				ifNotNil: [ :global |
					addresses at: global put: (addresses at: (module globalNamed: rule value second)) ] ] ].
	module globals do: [ :each |
		(addresses includesKey: each) ifFalse: [
			each isDeclaration
				ifTrue: [
					((self threadDataSymbols includes: each name) or: [ self functionArraySymbols includes: each name ]) ifFalse: [
						self noteUnsupported: 'the external global @' , each name in: 'the module'.
						unplacedGlobals add: each.
						addresses at: each put: 0 ] ]
				ifFalse: [ each isThreadLocal ifFalse: [ place value: each ] ] ] ].
	self layOutThreadLocalsWith: place.
	#( '__init_array' 'llvm.global_ctors' '__fini_array' 'llvm.global_dtors' ) pairsDo: [ :symbol :list |
		next := self layOutFunctionArray: symbol listedIn: list from: next ].
	"Leave at least as much room for the stack and the heap as the globals take. Globals that
	are placed later are counted from where a memory begins: the address they are laid out
	at may be one that no memory has."
	[ (relativeData ifTrue: [ next - self firstDataAddress ] ifFalse: [ next ]) > (memorySize // 2) ] whileTrue: [
		memorySize := memorySize * 2 ]
]

{ #category : 'linking' }
L2PModuleCompiler >> functionArraySymbols [
	"The external variables that stand for the ends of the tables of constructors and
	destructors."

	^ #( '__init_array_start' '__init_array_end' '__fini_array_start' '__fini_array_end' )
]

{ #category : 'linking' }
L2PModuleCompiler >> layOutFunctionArray: aName listedIn: aListName from: anAddress [
	"Give the two symbols of a table of constructors or destructors the addresses of its
	ends, and remember what goes in it (buildMemory). Only for a program that declares
	them. The list holds structs of a priority, a function and something a linker may drop;
	lower priorities come first, and equal ones in the order of the module. Answer the next
	free address."

	| symbols list entries start end |
	symbols := module globals select: [ :each |
		           each isDeclaration and: [ each name = (aName , '_start') or: [ each name = (aName , '_end') ] ] ].
	symbols ifEmpty: [ ^ anAddress ].
	list := module globals detect: [ :each | each name = aListName ] ifNone: [ nil ].
	entries := list
		           ifNil: [ #(  ) ]
		           ifNotNil: [
			           (list initializer elements collect: [ :each | each value elements ]) asArray sort: [ :a :b |
				           a first value value <= b first value value ] ].
	start := anAddress + 3 // 4 * 4.
	end := start + (entries size * 4).
	functionArrays add: start -> (entries collect: [ :each | each second value ]).
	symbols do: [ :each |
		addresses at: each put: (each name = (aName , '_start')
				 ifTrue: [ start ]
				 ifFalse: [ end ]) ].
	dataAlignment := dataAlignment max: 4.
	dataLimit := dataLimit max: end.
	^ end
]

{ #category : 'linking' }
L2PModuleCompiler >> layOutThreadLocalsWith: aBlock [
	"Lay out what each thread's copies of the thread-local variables start with, in one
	piece, with aBlock, which gives a global the next address. Then give the symbols for it
	their values (see my class comment). Without thread-local variables it is empty. The
	first one is one with the largest alignment, so that the piece begins at a multiple of
	it and the distances in it are those in a copy."

	| locals |
	locals := module globals select: [ :each | each isThreadLocal and: [ each isDeclaration not ] ].
	threadDataStart := threadDataEnd := self firstDataAddress.
	threadDataAlignment := locals inject: 1 into: [ :most :each | most max: each alignment ].
	locals ifNotEmpty: [
		locals := (locals select: [ :each | each alignment = threadDataAlignment ])
		          , (locals select: [ :each | each alignment < threadDataAlignment ]).
		locals do: aBlock.
		threadDataStart := addresses at: locals first.
		threadDataEnd := (addresses at: locals last) + locals last valueType byteSize ].
	module globals do: [ :each |
		(each isDeclaration and: [ self threadDataSymbols includes: each name ]) ifTrue: [
			addresses at: each put: (each name caseOf: {
					 ([ '__tls_start' ] -> [ threadDataStart ]).
					 ([ '__tls_end' ] -> [ threadDataEnd ]).
					 ([ '__tls_align' ] -> [
						 unplacedGlobals add: each.
						 threadDataAlignment ]) }) ] ]
]

{ #category : 'linking' }
L2PModuleCompiler >> threadDataSymbols [
	"The external variables that stand for the borders and the alignment of the
	thread-local variables."

	^ #( '__tls_start' '__tls_end' '__tls_align' )
]

{ #category : 'accessing' }
L2PModuleCompiler >> layoutFile: aPath [
	"Read the order of sections and the boundary symbols from a text file, the part of a
	linker script this tool needs. One rule per line; # starts a comment.

		sec <pattern>   place here, in the order of the module, every global not placed yet
		                whose section matches the pattern (* stands for any characters)
		sym <name>      give the current address to the global <name>, which the module
		                declares without defining: the start or the end of what is around it
		align <n>       round the current address up to a multiple of n
		alias <name> <global>   give the global <name>, declared without being defined, the
		                address of <global>, wherever that was placed

	A global without a section of its own counts as .rodata when it is constant, .bss when
	it starts as zeros, and .data otherwise."

	layoutRules := OrderedCollection new.
	aPath asFileReference contents lines do: [ :line |
		| words |
		words := (line copyUpTo: $#) substrings.
		words ifNotEmpty: [
			((words size = 2 and: [ #( 'sec' 'sym' 'align' ) includes: words first ]) or: [
				 words size = 3 and: [ words first = 'alias' ] ]) ifFalse: [ ^ self error: 'Not a layout rule: ' , line ].
			layoutRules add: words first asSymbol -> (words first = 'align'
					 ifTrue: [ words second asInteger ]
					 ifFalse: [
						 words first = 'alias'
							 ifTrue: [ words allButFirst ]
							 ifFalse: [ words second ] ]) ] ]
]

{ #category : 'accessing' }
L2PModuleCompiler >> machineSuperclass: aClass [
	"The class the translated functions become methods of a subclass of: L2PMachine, or a
	subclass of it that implements what the module leaves to its host (the functions it
	declares without defining, and hostHooks)."

	machineSuperclass := aClass
]

{ #category : 'accessing' }
L2PModuleCompiler >> memorySize: anInteger [
	"Size of the linear memory in bytes. Globals start low, the stack starts at the end. The
	size is doubled as often as needed for the globals to end in its lower half."

	memorySize := anInteger
]

{ #category : 'compiling' }
L2PModuleCompiler >> isWithinLimits: aMethod of: aFunction [
	"Whether the method is one that can be loaded again from a method file. The loader refuses
	the whole file for one method that is not (L2PMethodFileLoader>>checkMethod:...), so such
	a function is better left out here, where it stops only the one who calls it."

	(aMethod numTemps <= 63 and: [ aMethod numLiterals <= 32765 ]) ifTrue: [ ^ true ].
	self
		noteUnsupported: 'a method with ' , aMethod numTemps printString , ' temporaries and ' , aMethod numLiterals printString
			, ' literals'
		in: aFunction name.
	^ false
]

{ #category : 'compiling' }
L2PModuleCompiler >> methodFor: aFunction [
	"The method of a function. When it uses something unsupported and stubs were asked for:
	the method that stops where it gets to such an instruction, if every one of them has a
	stop in its place; otherwise a method that says so when the function is called."

	| method |
	currentNotes := OrderedCollection new.
	currentStops := 0.
	method := L2PFunctionCompiler new compile: aFunction for: self.
	(method notNil and: [ self isWithinLimits: method of: aFunction ]) ifFalse: [ method := nil ].
	(currentNotes isEmpty and: [ method notNil ]) ifTrue: [ ^ method ].
	stubUnsupported ifFalse: [ ^ method ].
	reasons at: aFunction put: currentNotes asSet asSortedCollection asArray.
	(method notNil and: [ currentStops = currentNotes size ]) ifTrue: [
		partlyTranslatedFunctions add: aFunction.
		^ method ].
	stubbedFunctions add: aFunction.
	^ (OCIRBuilder buildIR: [ :builder |
		   builder numArgs: (self argumentCountOf: aFunction).
		   1 to: (self argumentCountOf: aFunction) do: [ :index | builder addTemp: ('a' , index printString) asSymbol ].
		   builder
			   pushReceiver;
			   pushLiteral: aFunction name;
			   pushLiteral: (', ' join: (reasons at: aFunction));
			   send: #unsupportedFunction:because:;
			   returnTop ]) compiledMethod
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
	[ selectorBases includes: base ] whileTrue: [ base := base , '_' ].
	selectorBases add: base.
	selector := base.
	(self argumentCountOf: aFunction) > 0 ifTrue: [
		selector := selector , ':'.
		(self argumentCountOf: aFunction) - 1 timesRepeat: [ selector := selector , '_:' ] ].
	^ selector asSymbol
]

{ #category : 'reporting' }
L2PModuleCompiler >> noteStopIn: aFunction [
	"The function compiler put a stop in the place of the instruction it has just noted."

	currentStops := currentStops + 1
]

{ #category : 'reporting' }
L2PModuleCompiler >> noteUnsupported: what in: where [

	unsupported add: what -> where.
	currentNotes ifNotNil: [ currentNotes add: what ]
]

{ #category : 'linking' }
L2PModuleCompiler >> offsetOf: aValue [
	"For an address that holds the place of the globals once (basesIn:): what a method adds
	to the machine's dataBase to get it. It is the address as laid out, but not cut to the
	width of its type on the way: the sum with the base is what has to fit, and a global at 0
	minus 4 is -4 here."

	aValue isGlobal ifTrue: [ ^ addresses at: aValue ].
	(aValue isKindOf: L2PConstantExpression) ifTrue: [
		| left right |
		left := self offsetOf: aValue operands first.
		right := self offsetOf: aValue operands second.
		^ aValue opcode == #add
			  ifTrue: [ left + right ]
			  ifFalse: [ left - right ] ].
	(aValue isKindOf: L2PConstantOffset) ifTrue: [ ^ (self offsetOf: aValue base) + aValue offset ].
	^ self addressOf: aValue
]

{ #category : 'accessing' }
L2PModuleCompiler >> partlyTranslatedFunctions [
	"With stubUnsupported: true, the functions that hold instructions that could not be
	translated and stop when they get to one. They work on every other path. reasonsFor:
	names the instructions."

	^ partlyTranslatedFunctions
]

{ #category : 'accessing' }
L2PModuleCompiler >> reasonsFor: aFunction [
	"What could not be translated in a function of partlyTranslatedFunctions or
	stubbedFunctions, each thing once, in order."

	^ reasons at: aFunction ifAbsent: [ #(  ) ]
]

{ #category : 'accessing' }
L2PModuleCompiler >> relativeData [

	^ relativeData
]

{ #category : 'accessing' }
L2PModuleCompiler >> relativeData: aBoolean [
	"When true, the program can be placed: its methods form the address of a global from the
	machine's dataBase and the address the global was laid out at (firstDataAddress: says
	where that begins; any number will do, and one that is no address of any memory makes a
	forgotten base show), and its class lists the words of the initial memory that hold such
	addresses. See L2PMachine class>>placeDataIn:at:. Unless told so, addresses are numbers
	in the methods, and the globals are where they were laid out."

	relativeData := aBoolean
]

{ #category : 'linking' }
L2PModuleCompiler >> requiredSelectors [
	"See L2PMachine class>>requiredSelectors."

	| required |
	required := Dictionary new.
	module functions do: [ :each |
		(each isDeclaration and: [ each isIntrinsic not ]) ifTrue: [
			required at: (selectors at: each) put: 'the function ' , each name ] ].
	required addAll: hostHooks.
	^ required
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
	module aliases keysAndValuesDo: [ :aliasName :target |
		target isFunction ifTrue: [ byName at: aliasName put: (selectors at: target) ] ].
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
	module aliases keysAndValuesDo: [ :aliasName :target |
		target isFunction ifTrue: [ byName at: aliasName put: (byName at: target name) ] ].
	^ byName
]

{ #category : 'accessing' }
L2PModuleCompiler >> stubUnsupported: aBoolean [
	"When true, nothing is signalled and every function gets a method. An instruction that
	cannot be translated becomes a stop in its place (partlyTranslatedFunctions); a function
	that cannot be translated as a whole gets a method that fails when called
	(stubbedFunctions). unsupportedEntries and reasonsFor: say what was left out."

	stubUnsupported := aBoolean
]

{ #category : 'accessing' }
L2PModuleCompiler >> stubbedFunctions [

	^ stubbedFunctions
]

{ #category : 'accessing' }
L2PModuleCompiler >> unsupportedEntries [
	"Everything met that is not supported: associations what -> where."

	^ unsupported
]

{ #category : 'linking' }
L2PModuleCompiler >> threadLocalIn: aValue [
	"Whether aValue, a constant address, is one of a thread-local variable or of a place in it."

	(aValue isKindOf: L2PConstantOffset) ifTrue: [ ^ self threadLocalIn: aValue base ].
	^ aValue isGlobal and: [ aValue isThreadLocal ]
]

{ #category : 'linking' }
L2PModuleCompiler >> threadOffsetOf: aValue [
	"The distance from a thread's threadPointer to its copy of a thread-local variable, or
	to a place in it. The copies are right below the threadPointer, in the order they are
	laid out in and as far apart, with the size of all rounded up to their alignment: what
	the ELF documents call variant II, and what C libraries do on many machines."

	| size |
	size := threadDataEnd - threadDataStart + threadDataAlignment - 1 // threadDataAlignment * threadDataAlignment.
	^ (self offsetOf: aValue) - threadDataStart - size
]

{ #category : 'linking' }
L2PModuleCompiler >> write: aConstant at: anAddress into: aByteArray [

	| size |
	aConstant isUndefined ifTrue: [ ^ self ].
	(aConstant isKindOf: L2PConstantAggregate) ifTrue: [
		^ aConstant elements do: [ :each | self write: each value at: anAddress + each key into: aByteArray ] ].
	size := aConstant type byteSize.
	(aConstant type isInteger or: [ aConstant type isPointer or: [ aConstant type isCarriedFloat ] ]) ifFalse: [
		^ self noteUnsupported: 'a global initializer of type ' , aConstant type printString in: 'the module' ].
	(relativeData and: [ aConstant isConstantInteger not ]) ifTrue: [ ^ self writeAddress: aConstant at: anAddress size: size into: aByteArray ].
	aByteArray
		perform: (#( #uint8AtOffset:put: #uint16AtOffset:put: nil #uint32AtOffset:put: nil nil nil #uint64AtOffset:put: ) at: size)
		with: anAddress
		with: (aConstant isConstantInteger
				 ifTrue: [ aConstant value ]
				 ifFalse: [ self addressOf: aConstant ])
]

{ #category : 'linking' }
L2PModuleCompiler >> writeAddress: aConstant at: anAddress size: aSize into: aByteArray [
	"Of a program that can be placed: write a word of the initial memory that is computed
	from addresses. When it holds the place of the globals, it is written as laid out and
	listed, for whoever places the globals to adjust. Only a 32-bit word can be listed."

	| bases |
	bases := self basesIn: aConstant.
	bases = 0 ifTrue: [
		^ aByteArray
			  perform: (#( #uint8AtOffset:put: #uint16AtOffset:put: nil #uint32AtOffset:put: nil nil nil #uint64AtOffset:put: ) at: aSize)
			  with: anAddress
			  with: (self addressOf: aConstant) ].
	(bases = 1 and: [ aSize = 4 ]) ifFalse: [
		^ self
			  noteUnsupported: 'a global initializer of ' , aSize printString , ' bytes that holds the place of the globals ' , bases printString , ' times'
			  in: 'the module' ].
	dataRelocations add: anAddress + self firstDataAddress.
	aByteArray uint32AtOffset: anAddress put: ((self offsetOf: aConstant) bitAnd: 16rFFFFFFFF)
]
