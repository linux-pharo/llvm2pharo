"
I turn one L2PFunction into a CompiledMethod (Sista V1 bytecode), using OCIRBuilder.

How a function maps to a method:
- A value used once, in its own block, is computed where it is used and never leaves the expression stack (L2PStackPlan). A comparison used by a branch is such a value, so it sits right before the jump.
- Every argument is a method temporary. Instruction results share the other temporaries: L2PTempAllocator gives each result a slot for as long as it is alive.
- An integer of up to 60 bits is kept unsigned, between 0 and 2^N - 1, and is always a SmallInteger. Arithmetic wraps with bitAnd:, and signed operations first move the value into signed range. A wider integer (i64) is kept signed, between -2^63 and 2^63 - 1: small negative numbers stay SmallIntegers, and unsigned operations first move a negative value into unsigned range. An i1 is a Boolean.
- A pointer is an integer: an offset into the machine's memory (a ByteArray, instance variable 1). load and store are the ByteArray's uintNAtOffset: primitives.
- A basic block is a label, a branch is a jump. Sista V1 has conditional jumps forwards only, so a conditional branch is a conditional jump over an unconditional one. Blocks are emitted in reverse postorder, not in the order of the bitcode: a loop then starts where the code before it falls into it, as in methods the Smalltalk compiler makes. A block that could only be reached by a backward jump ran wrongly under the JIT.
- A phi is assigned on the edges: before jumping into a block, the values for its phis are pushed and then stored, so that they are read before any of them is overwritten.
- A call is a send to self. An indirect call looks the selector up in the function table (instance variable 3) and uses perform:. The undeclared arguments of a variadic call go to the C stack, and their address is one more argument.
- An alloca takes space from the C stack in memory (stack pointer, instance variable 2). The stack pointer is saved on entry and put back before every return.

I implement the instructions that the code this project targets really contains, and nothing ahead of need. What to add next is chosen by counting (scripts/census.sh). For anything else I tell the module compiler what I met and go on, so that it can report every case at once. In the place of an instruction I do not implement the method stops, saying which (emitStopInsteadOf:because:): the function works on every path that does not get there. The module compiler decides whether such a method is installed.

An emitter decides whether it can translate its instruction before it emits anything, and sends unsupported: at most once. emit: checks that; a method whose emitter did otherwise is not answered.
"
Class {
	#name : 'L2PFunctionCompiler',
	#superclass : 'Object',
	#instVars : [
		'linker',
		'function',
		'builder',
		'temps',
		'pendingAheadJumps',
		'backJumpCounts',
		'usesStack',
		'overflowTemps',
		'layout',
		'order',
		'plan',
		'withoutStackPlan',
		'refusal',
		'brokenStop'
	],
	#classVars : [
		'EmitSelectors',
		'KeepExpressionsOnStack',
		'SequenceIndex',
		'SlotNames'
	],
	#category : 'LLVM2Pharo-Compiler',
	#package : 'LLVM2Pharo-Compiler'
}

{ #category : 'settings' }
L2PFunctionCompiler class >> keepExpressionsOnStack [
	"Whether values used once are computed where they are used (see L2PStackPlan)."

	^ KeepExpressionsOnStack ifNil: [ true ]
]

{ #category : 'settings' }
L2PFunctionCompiler class >> keepExpressionsOnStack: aBoolean [

	KeepExpressionsOnStack := aBoolean
]

{ #category : 'accessing' }
L2PFunctionCompiler class >> maxLiteralsOfTheJIT [
	"Of the VM this project builds (MaxLiteralCountForCompile)."

	^ 255
]

{ #category : 'emitting - helpers' }
L2PFunctionCompiler >> binary: anInstruction send: aSelector wrap: aWrapSelector [
	"aWrapSelector says how the result can leave the range of the type: nil when it cannot,
	#wrapGrownTo: for a sum or a product, #wrapSignedTo: for a difference."

	(self isPlainInteger: anInstruction type) ifFalse: [
		^ self unsupported: anInstruction opcode , ' on ' , anInstruction type printString ].
	self push: anInstruction operands first.
	self push: anInstruction operands second.
	builder send: aSelector.
	aWrapSelector ifNotNil: [ self perform: aWrapSelector with: anInstruction type ].
	self storeResultOf: anInstruction
]

{ #category : 'emitting - memory' }
L2PFunctionCompiler >> canAccess: aType [

	^ aType isBoolean or: [ (self selectorToRead: aType) notNil ]
]

{ #category : 'emitting - helpers' }
L2PFunctionCompiler >> choose: anInstruction when: aSelector pushing: aPushSelector [
	"The first operand when the comparison holds between the two, and the second otherwise: a
	minimum or a maximum. A comparison and a jump take a fraction of the time of the messages
	min: and max:, which the JIT does not know. aPushSelector says how the comparison reads the
	operands; the result is one of them the way it is kept, so it never needs wrapping."

	| otherwise end |
	otherwise := self newLabel.
	end := self newLabel.
	anInstruction operands do: [ :each | self perform: aPushSelector with: each ].
	builder
		send: aSelector;
		jumpAheadTo: otherwise if: false.
	self push: anInstruction operands first.
	self storeResultOf: anInstruction.
	builder
		jumpAheadTo: end;
		jumpAheadTarget: otherwise.
	self push: anInstruction operands second.
	self storeResultOf: anInstruction.
	builder jumpAheadTarget: end
]

{ #category : 'testing' }
L2PFunctionCompiler >> comparesWordsInMemory: anInstruction [
	"Whether this comparison asks only if two 64-bit values are equal that are read from
	memory for nothing else (both loads would be emitted here, on the stack)."

	^ (#( #eq #ne ) includes: anInstruction predicate) and: [
		  anInstruction operands allSatisfy: [ :each |
			  (plan isOnStack: each) and: [ each opcode == #load and: [ each accessType isInteger and: [ each accessType bits = 64 ] ] ] ] ]
]

{ #category : 'compiling' }
L2PFunctionCompiler >> compile: aFunction for: aModuleCompiler [
	"When keeping expressions on the stack makes a method the bytecode builder refuses (the
	frame has 56 slots for temporaries and stack together), compile again without."

	| method |
	method := self compileOnce: aFunction for: aModuleCompiler.
	(method isNil and: [ plan onStackCount > 0 and: [ withoutStackPlan ~~ true ] ]) ifFalse: [ ^ method ].
	aModuleCompiler forgetUnsupportedOf: aFunction.
	^ self class new
		  withoutStackPlan;
		  compileOnce: aFunction for: aModuleCompiler
]

{ #category : 'compiling' }
L2PFunctionCompiler >> compileOnce: aFunction for: aModuleCompiler [

	function := aFunction.
	linker := aModuleCompiler.
	layout := function reversePostorder.
	layout doWithIndex: [ :each :index | order at: each put: index ].
	plan := L2PStackPlan new.
	(withoutStackPlan == true or: [ self class keepExpressionsOnStack not ]) ifFalse: [
		plan analyze: function layout: layout for: self ].
	builder := OCIRBuilder new.
	builder numArgs: (linker argumentCountOf: function).
	self declareTemps ifFalse: [ ^ nil ].
	self countBackJumps.
	usesStack ifTrue: [
		builder
			pushInstVar: 2;
			storeTemp: self savedStackPointerTemp;
			popTop ].
	self fetchArgumentsInMemory.
	layout do: [ :each | self emitBlock: each ].
	brokenStop ifTrue: [ ^ nil ].
	^ [ self methodWithFewLiterals: builder ir ]
		  on: Error
		  do: [ :error |
			  self unsupported: 'a method the bytecode builder refuses (' , error messageText , ')'.
			  nil ]
]

{ #category : 'emitting - floating point' }
L2PFunctionCompiler >> convertFloating: anInstruction [
	"fpext and fptrunc."

	| source |
	source := anInstruction operands first.
	(source type isCarriedFloat and: [ anInstruction type isCarriedFloat ]) ifFalse: [
		^ self unsupported: anInstruction opcode , ' from ' , source type printString , ' to ' , anInstruction type printString ].
	builder pushReceiver.
	self push: source.
	builder
		pushLiteral: source type bits;
		pushLiteral: anInstruction type bits;
		send: #floatConvert:from:to:.
	self storeResultOf: anInstruction
]

{ #category : 'compiling' }
L2PFunctionCompiler >> countBackJumps [
	"OCIRBuilder wants a backward jump target announced once for every jump that will come back to it."

	layout do: [ :block |
		| count |
		count := [ :successor |
		         (order at: successor) <= (order at: block) ifTrue: [
			         backJumpCounts at: successor put: (backJumpCounts at: successor ifAbsent: [ 0 ]) + 1 ] ].
		block terminator opcode == #switch
			ifTrue: [ self switch: block terminator emitting: false jump: count ]
			ifFalse: [ block successors do: count ] ]
]

{ #category : 'emitting' }
L2PFunctionCompiler >> currentSequence [
	"The instructions the builder is adding to. It has no accessor for them."

	^ builder instVarAt: (SequenceIndex ifNil: [ SequenceIndex := OCIRBuilder allInstVarNames indexOf: #currentSequence ])
]

{ #category : 'compiling' }
L2PFunctionCompiler >> declareTempFor: aValue [

	| key |
	key := ('%' , aValue name) asSymbol.
	temps at: aValue put: key.
	builder addTemp: key
]

{ #category : 'compiling' }
L2PFunctionCompiler >> declareTemps [
	"Arguments must come first. Instruction results share the remaining temporaries: the
	allocator gives every result a slot that is free while the result is alive. The first slots
	are temporaries of the method. When there are more slots than that, the rest live in one
	Array held by a temporary (a temp vector), which bytecodes can read and write directly.
	Each vector holds no more than one bytecode can make, so a function with many values has
	several. Answer whether the function fits in one method."

	| allocator direct vectors slots parameters inMemory |
	parameters := function parameters.
	inMemory := parameters size > 15
		            ifTrue: [ parameters allButFirst: 14 ]
		            ifFalse: [ #(  ) ].
	(parameters first: parameters size - inMemory size) do: [ :each | self declareTempFor: each ].
	(function isVariadic or: [ inMemory isNotEmpty ]) ifTrue: [ builder addTemp: self variableArgumentsTemp ].
	((inMemory size > 16 or: [ function isVariadic and: [ parameters size > 14 ] ]) or: [
		 inMemory anySatisfy: [ :each | (self selectorToRead: each type) isNil ] ]) ifTrue: [
		self unsupported: 'a function with ' , parameters size printString , ' arguments'.
		^ false ].
	inMemory do: [ :each | self declareTempFor: each ].
	usesStack := function instructions anySatisfy: [ :each | each opcode == #alloca ].
	usesStack ifTrue: [ builder addTemp: self savedStackPointerTemp ].
	allocator := L2PTempAllocator new.
	allocator allocate: function layout: layout plan: plan.
	direct := self maxDirectTemps - (linker argumentCountOf: function) - inMemory size - (usesStack ifTrue: [ 1 ] ifFalse: [ 0 ]).
	slots := allocator slotCount.
	vectors := 0.
	"Every vector takes one of the method's own temporaries."
	[ slots - (direct - vectors) > (vectors * self maxTempsPerVector) and: [ vectors < self maxTempVectors ] ]
		whileTrue: [ vectors := vectors + 1 ].
	direct := direct - vectors.
	slots - direct > (vectors * self maxTempsPerVector) ifTrue: [
		self unsupported: 'a function with more than ' , (direct + (vectors * self maxTempsPerVector)) printString
				, ' values alive at once (' , slots printString , ')'.
		^ false ].
	1 to: (slots min: direct) do: [ :slot | builder addTemp: (self tempNameOfSlot: slot) ].
	1 to: vectors do: [ :number |
		| first names vector |
		first := direct + ((number - 1) * self maxTempsPerVector) + 1.
		names := (first to: (first + self maxTempsPerVector - 1 min: slots)) collect: [ :slot | self tempNameOfSlot: slot ].
		vector := self overflowVectorTemp: number.
		names do: [ :each | overflowTemps at: each put: vector ].
		builder createTempVectorNamed: vector withVars: names asArray ].
	layout do: [ :block |
		block instructions do: [ :each |
			(each hasResult and: [ (plan isOnStack: each) not ]) ifTrue: [
				temps at: each put: (self tempNameOfSlot: (allocator slotOf: each)) ] ] ].
	^ true
]

{ #category : 'emitting' }
L2PFunctionCompiler >> emit: anInstruction [
	"The method for an opcode is emit<Opcode>:. Its selector is looked up once per opcode:
	making a Symbol for every instruction was a third of the time of translating a kernel."

	| selector outer sequence size |
	selector := (EmitSelectors ifNil: [ EmitSelectors := IdentityDictionary new ])
		            at: anInstruction opcode
		            ifAbsentPut: [ ('emit' , anInstruction opcode capitalized , ':') asSymbol ].
	"An instruction kept on the stack is emitted from inside the emitter of its user (push:)."
	outer := refusal.
	refusal := nil.
	sequence := self currentSequence.
	size := sequence size.
	(self respondsTo: selector)
		ifTrue: [ self perform: selector with: anInstruction ]
		ifFalse: [ self unsupported: 'the instruction ' , anInstruction opcode ].
	refusal ifNotNil: [ :why |
		"A stop can take the instruction's place only when nothing of it was emitted."
		(self currentSequence == sequence and: [ sequence size = size ])
			ifTrue: [ self emitStopInsteadOf: anInstruction because: why ]
			ifFalse: [ brokenStop := true ] ].
	refusal := outer
]

{ #category : 'emitting - intrinsics' }
L2PFunctionCompiler >> emitAbsolute: anInstruction [
	"The absolute value of the most negative number is 2^(N-1): it fits unsigned, and wraps
	back to the most negative number where values are kept signed."

	self pushSigned: anInstruction operands first.
	builder send: #abs.
	(self isWide: anInstruction type) ifTrue: [ self normalizeWide: anInstruction type ].
	self storeResultOf: anInstruction
]

{ #category : 'emitting - arithmetic' }
L2PFunctionCompiler >> emitAdd: anInstruction [

	self binary: anInstruction send: #+ wrap: #wrapGrownTo:
]

{ #category : 'emitting - memory' }
L2PFunctionCompiler >> emitAlloca: anInstruction [
	"Take the space from the C stack, 16 bytes aligned as the wasm32 ABI keeps it. The count
	of elements may be known only when the function runs (an array of variable length,
	alloca()); the function puts the stack pointer back when it returns either way."

	| count size |
	count := anInstruction operands first.
	size := anInstruction accessType byteSize.
	size ifNil: [ ^ self unsupported: 'an alloca of a type without a size' ].
	builder pushInstVar: 2.
	count isConstantInteger
		ifTrue: [ builder pushLiteral: size * count value ]
		ifFalse: [
			self pushUnsigned: count.
			size = 1 ifFalse: [
				builder
					pushLiteral: size;
					send: #* ] ].
	builder
		send: #-;
		pushLiteral: -16;
		send: #bitAnd:;
		storeInstVar: 2.
	self storeResultOf: anInstruction
]

{ #category : 'emitting - arithmetic' }
L2PFunctionCompiler >> emitAnd: anInstruction [

	anInstruction type isBoolean ifTrue: [ ^ self logical: anInstruction send: #& ].
	self binary: anInstruction send: #bitAnd: wrap: nil
]

{ #category : 'emitting - arithmetic' }
L2PFunctionCompiler >> emitAshr: anInstruction [

	(self isPlainInteger: anInstruction type) ifFalse: [
		^ self unsupported: 'ashr on ' , anInstruction type printString ].
	self pushSigned: anInstruction operands first.
	self pushNegatedShiftAmount: anInstruction operands second.
	builder send: #bitShift:.
	self wrapSignedTo: anInstruction type.
	self storeResultOf: anInstruction
]

{ #category : 'emitting - memory' }
L2PFunctionCompiler >> emitAtomicrmw: anInstruction [
	"Read, compute, write back, answer what was read. With one CPU this is atomic as long as
	nothing else can run in between, and nothing can: the VM looks for other work at message
	sends that enter a method and at backward jumps, and the code here is primitives and
	arithmetic on small integers. (Arithmetic on values beyond 2^60 does enter methods.)
	The four that choose the larger or the smaller write only when that is the new value:
	max: is a method, which would be a place where something else can run."

	| type pointer value operation |
	type := anInstruction accessType.
	pointer := anInstruction operands first.
	value := anInstruction operands second.
	operation := anInstruction predicate.
	((self isPlainInteger: type) and: [ (self selectorToRead: type) notNil ]) ifFalse: [
		^ self unsupported: 'atomicrmw on ' , type printString ].
	(#( #xchg #add #sub #and #nand #or #xor #max #min #umax #umin ) includes: operation) ifFalse: [
		^ self unsupported: 'atomicrmw ' , operation ].
	((#( #umax #umin ) includes: operation) and: [ self isWide: type ]) ifTrue: [
		^ self unsupported: 'atomicrmw ' , operation , ' on ' , type printString ].
	self pushLoadOf: type at: pointer.
	self storeResultOf: anInstruction.
	(#( #max #min #umax #umin ) includes: operation) ifTrue: [
		(#( #umax #umin ) includes: operation)
			ifTrue: [
				self pushTempOf: anInstruction.
				self push: value ]
			ifFalse: [
				self pushSigned: anInstruction.
				self pushSigned: value ].
		builder send: ((#( #max #umax ) includes: operation)
				 ifTrue: [ #< ]
				 ifFalse: [ #> ]).
		^ self emitIf: [ self storeOf: type at: pointer value: [ self push: value ] ] else: nil ].
	self storeOf: type at: pointer value: [
		operation == #xchg ifTrue: [ self push: value ].
		(#( #add #sub #and #nand #or #xor ) includes: operation) ifTrue: [
			self pushTempOf: anInstruction.
			self push: value.
			builder send: (#( #+ #- #bitAnd: #bitAnd: #bitOr: #bitXor: ) at: (#( #add #sub #and #nand #or #xor ) indexOf: operation)).
			operation == #add ifTrue: [ self wrapGrownTo: type ].
			operation == #sub ifTrue: [ self wrapSignedTo: type ].
			operation == #nand ifTrue: [
				builder
					pushLiteral: ((self isWide: type) ifTrue: [ -1 ] ifFalse: [ type mask ]);
					send: #bitXor: ] ] ]
]

{ #category : 'emitting - intrinsics' }
L2PFunctionCompiler >> emitBitReverse: anInstruction [
	"The bits in the opposite order. Rare enough to leave to the machine."

	builder pushReceiver.
	self pushUnsigned: anInstruction operands first.
	builder
		pushLiteral: anInstruction type bits;
		send: #reverseBitsOf:width:.
	(self isWide: anInstruction type) ifTrue: [ self normalizeWide: anInstruction type ].
	self storeResultOf: anInstruction
]

{ #category : 'emitting - arithmetic' }
L2PFunctionCompiler >> emitBitcast: anInstruction [
	"Between a float or a double and the integer of the same width. The bits are what is
	carried, so nothing happens to them."

	| source |
	source := anInstruction operands first.
	((self selectorToRead: source type) notNil and: [ source type bits = anInstruction type bits ]) ifFalse: [
		^ self unsupported: 'bitcast from ' , source type printString , ' to ' , anInstruction type printString ].
	self push: source.
	self storeResultOf: anInstruction
]

{ #category : 'emitting' }
L2PFunctionCompiler >> emitBlock: aBlock [

	(pendingAheadJumps removeKey: aBlock ifAbsent: [ 0 ]) timesRepeat: [
		builder jumpAheadTarget: (self labelOf: aBlock) ].
	(backJumpCounts at: aBlock ifAbsent: [ 0 ]) timesRepeat: [
		builder jumpBackTarget: (self labelOf: aBlock) ].
	"A value kept on the stack is emitted where it is used (see push:)."
	aBlock instructions do: [ :each | (plan isOnStack: each) ifFalse: [ self emit: each ] ]
]

{ #category : 'emitting - control' }
L2PFunctionCompiler >> emitBr: anInstruction [

	| otherwise |
	anInstruction blocks size = 1 ifTrue: [
		^ self jumpFrom: anInstruction block to: anInstruction blocks first ].
	otherwise := self newLabel.
	self push: anInstruction operands first.
	builder jumpAheadTo: otherwise if: false.
	self jumpFrom: anInstruction block to: anInstruction blocks first.
	builder jumpAheadTarget: otherwise.
	self jumpFrom: anInstruction block to: anInstruction blocks second
]

{ #category : 'emitting - intrinsics' }
L2PFunctionCompiler >> emitByteSwap: anInstruction [
	"Reverse the bytes: take each one out and put it at the mirrored place."

	| type bytes |
	type := anInstruction type.
	bytes := type bits // 8.
	0 to: bytes - 1 do: [ :index |
		self pushUnsigned: anInstruction operands first.
		builder
			pushLiteral: index * -8;
			send: #bitShift:;
			pushLiteral: 16rFF;
			send: #bitAnd:;
			pushLiteral: bytes - 1 - index * 8;
			send: #bitShift:.
		index > 0 ifTrue: [ builder send: #bitOr: ] ].
	(self isWide: type) ifTrue: [ self normalizeWide: type ].
	self storeResultOf: anInstruction
]

{ #category : 'emitting - control' }
L2PFunctionCompiler >> emitCall: anInstruction [

	| callee |
	callee := anInstruction callee.
	(callee isFunction and: [ callee isIntrinsic ]) ifTrue: [ ^ self emitIntrinsic: anInstruction ].
	callee isInlineAssembly ifTrue: [ ^ self emitInlineAssemblyCall: anInstruction ].
	anInstruction fixedArgumentCount ifNotNil: [ ^ self emitVariadicCall: anInstruction ].
	"A method takes 15 arguments at most. See L2PModuleCompiler>>argumentCountOf:."
	anInstruction operands size > 15 ifTrue: [
		^ self
			  emitCall: anInstruction
			  direct: (anInstruction operands first: 14)
			  inMemory: (anInstruction operands allButFirst: 14) ].
	builder pushReceiver.
	callee isFunction
		ifTrue: [
			anInstruction operands do: [ :each | self push: each ].
			builder send: (linker selectorOf: callee) ]
		ifFalse: [
			builder pushInstVar: 3.
			self push: callee.
			builder send: #at:.
			anInstruction operands do: [ :each | self push: each ].
			self performWithArguments: anInstruction operands size ].
	anInstruction hasResult
		ifTrue: [ self storeResultOf: anInstruction ]
		ifFalse: [ builder popTop ]
]

{ #category : 'emitting - control' }
L2PFunctionCompiler >> emitCall: anInstruction direct: fixed inMemory: extra [
	"Write the values in extra to the C stack (offsetsInMemoryOf:) and pass their address as
	one more argument after the fixed ones."

	| offsets size |
	(extra allSatisfy: [ :each | (self selectorToRead: each type) notNil ]) ifFalse: [
		^ self unsupported: 'an argument in memory that is not an integer or a pointer' ].
	offsets := self offsetsInMemoryOf: (extra collect: [ :each | each type ]).
	size := offsets last + 15 // 16 * 16.
	size > 0 ifTrue: [
		builder
			pushInstVar: 2;
			pushLiteral: size;
			send: #-;
			storeInstVar: 2;
			popTop ].
	extra withIndexDo: [ :each :index |
		builder
			pushInstVar: 1;
			pushInstVar: 2;
			pushLiteral: (offsets at: index);
			send: #+.
		self push: each.
		builder
			send: ((self selectorToRead: each type) , 'put:') asSymbol;
			popTop ].
	builder pushReceiver.
	anInstruction callee isFunction ifFalse: [
		builder pushInstVar: 3.
		self push: anInstruction callee.
		builder send: #at: ].
	fixed do: [ :each | self push: each ].
	builder pushInstVar: 2.
	anInstruction callee isFunction
		ifTrue: [ builder send: (linker selectorOf: anInstruction callee) ]
		ifFalse: [ self performWithArguments: fixed size + 1 ].
	anInstruction hasResult
		ifTrue: [ self storeResultOf: anInstruction ]
		ifFalse: [ builder popTop ].
	size > 0 ifTrue: [
		builder
			pushInstVar: 2;
			pushLiteral: size;
			send: #+;
			storeInstVar: 2;
			popTop ]
]

{ #category : 'emitting - memory' }
L2PFunctionCompiler >> emitCmpxchg: anInstruction [
	"Compare what memory holds with the expected value and write the new one if they are
	equal. The result is a pair: what memory held, and whether it was written. See
	emitAtomicrmw: for why this needs no lock."

	| type pointer expected |
	type := anInstruction accessType.
	pointer := anInstruction operands first.
	expected := anInstruction operands second.
	((type isPointer or: [ self isPlainInteger: type ]) and: [ (self selectorToRead: type) notNil ]) ifFalse: [
		^ self unsupported: 'cmpxchg on ' , type printString ].
	self pushLoadOf: type at: pointer.
	self storeKeepingResultOf: anInstruction.
	self push: expected.
	builder send: #=.
	self
		emitIf: [
			self storeOf: type at: pointer value: [ self push: anInstruction operands third ] ]
		else: nil.
	self pushTempOf: anInstruction.
	self pushTempOf: anInstruction.
	self push: expected.
	builder
		send: #=;
		pushConsArray: 2.
	self storeResultOf: anInstruction
]

{ #category : 'emitting - intrinsics' }
L2PFunctionCompiler >> emitCountLeadingZeros: anInstruction [
	"highBit is the position of the highest 1, counted from 1, and 0 for zero."

	builder pushLiteral: anInstruction type bits.
	self pushUnsigned: anInstruction operands first.
	builder
		send: #highBit;
		send: #-.
	self storeResultOf: anInstruction
]

{ #category : 'emitting - intrinsics' }
L2PFunctionCompiler >> emitCountTrailingZeros: anInstruction [
	"lowBit is the position of the lowest 1, counted from 1, and 0 for zero: zero must give
	the width, and -1 modulo (width + 1) is the width."

	self pushUnsigned: anInstruction operands first.
	builder
		send: #lowBit;
		pushLiteral: 1;
		send: #-;
		pushLiteral: anInstruction type bits + 1;
		send: #\\.
	self storeResultOf: anInstruction
]

{ #category : 'emitting - arithmetic' }
L2PFunctionCompiler >> emitExtractvalue: anInstruction [
	"Read one member of a pair made by an intrinsic (see emitSignedSubtractionWithOverflow:)."

	anInstruction indices size = 1 ifFalse: [ ^ self unsupported: 'extractvalue with nested indices' ].
	self push: anInstruction operands first.
	builder
		pushLiteral: anInstruction indices first + 1;
		send: #at:.
	self storeResultOf: anInstruction
]

{ #category : 'emitting - floating point' }
L2PFunctionCompiler >> emitFadd: anInstruction [

	self floating: anInstruction send: #floatAdd:with:width:
]

{ #category : 'emitting - floating point' }
L2PFunctionCompiler >> emitFcmp: anInstruction [

	| operands |
	operands := anInstruction operands.
	(operands allSatisfy: [ :each | each type isCarriedFloat ]) ifFalse: [
		^ self unsupported: 'fcmp on ' , operands first type printString ].
	builder pushReceiver.
	operands do: [ :each | self push: each ].
	builder
		pushLiteral: (#( #false #oeq #ogt #oge #olt #ole #one #ord #uno #ueq #ugt #uge #ult #ule #une #true ) indexOf: anInstruction predicate) - 1;
		pushLiteral: operands first type bits;
		send: #floatCompare:with:mask:width:.
	self storeResultOf: anInstruction
]

{ #category : 'emitting - floating point' }
L2PFunctionCompiler >> emitFdiv: anInstruction [

	self floating: anInstruction send: #floatDivide:with:width:
]

{ #category : 'emitting - memory' }
L2PFunctionCompiler >> emitFence: anInstruction [
	"A memory barrier orders memory accesses between CPUs. There is one CPU."

	
]

{ #category : 'emitting - floating point' }
L2PFunctionCompiler >> emitFloatingClass: anInstruction [
	"llvm.is.fpclass: the second operand is the mask of classes, a constant."

	| value |
	value := anInstruction operands first.
	value type isCarriedFloat ifFalse: [ ^ self unsupported: 'llvm.is.fpclass on ' , value type printString ].
	builder pushReceiver.
	self push: value.
	self push: anInstruction operands second.
	builder
		pushLiteral: value type bits;
		send: #floatClass:matches:width:.
	self storeResultOf: anInstruction
]

{ #category : 'emitting - floating point' }
L2PFunctionCompiler >> emitFloatingIntrinsic: anInstruction named: aName [
	"Whether the intrinsic is one of the floating-point ones, which the machine computes.
	llvm.fmuladd may be fused or not; it is not here, as in the code clang makes for the
	wasm32 triple, whose processor has no fused instruction."

	(aName beginsWith: 'llvm.is.fpclass.') ifTrue: [
		self emitFloatingClass: anInstruction.
		^ true ].
	(aName beginsWith: 'llvm.fmuladd.') ifTrue: [
		self emitFloatingMultiplyThenAdd: anInstruction.
		^ true ].
	#( 'llvm.fabs.' #floatAbs:width: 'llvm.sqrt.' #floatSqrt:width: 'llvm.floor.' #floatFloor:width: 'llvm.ceil.' #floatCeiling:width: 'llvm.trunc.' #floatTruncate:width: 'llvm.rint.' #floatRint:width: 'llvm.nearbyint.' #floatRint:width: 'llvm.roundeven.' #floatRint:width: 'llvm.round.' #floatRound:width: 'llvm.copysign.' #floatCopySign:with:width: 'llvm.minnum.' #floatMinimum:with:width: 'llvm.maxnum.' #floatMaximum:with:width: 'llvm.fma.' #floatFusedMultiply:with:add:width: )
		pairsDo: [ :prefix :selector |
			(aName beginsWith: prefix) ifTrue: [
				(anInstruction operands allSatisfy: [ :each | each type isCarriedFloat ])
					ifTrue: [ self floating: anInstruction send: selector ]
					ifFalse: [ self unsupported: 'the intrinsic ' , aName ].
				^ true ] ].
	^ false
]

{ #category : 'emitting - floating point' }
L2PFunctionCompiler >> emitFloatingMultiplyThenAdd: anInstruction [
	"a * b + c, each rounded."

	| operands |
	operands := anInstruction operands.
	(operands allSatisfy: [ :each | each type isCarriedFloat ]) ifFalse: [
		^ self unsupported: 'llvm.fmuladd on ' , operands first type printString ].
	builder
		pushReceiver;
		pushReceiver.
	self push: operands first.
	self push: operands second.
	builder
		pushLiteral: anInstruction type bits;
		send: #floatMultiply:with:width:.
	self push: operands third.
	builder
		pushLiteral: anInstruction type bits;
		send: #floatAdd:with:width:.
	self storeResultOf: anInstruction
]

{ #category : 'emitting - floating point' }
L2PFunctionCompiler >> emitFmul: anInstruction [

	self floating: anInstruction send: #floatMultiply:with:width:
]

{ #category : 'emitting - floating point' }
L2PFunctionCompiler >> emitFneg: anInstruction [

	self floating: anInstruction send: #floatNegate:width:
]

{ #category : 'emitting - floating point' }
L2PFunctionCompiler >> emitFpext: anInstruction [

	self convertFloating: anInstruction
]

{ #category : 'emitting - floating point' }
L2PFunctionCompiler >> emitFptosi: anInstruction [

	self integerFromFloating: anInstruction signed: true
]

{ #category : 'emitting - floating point' }
L2PFunctionCompiler >> emitFptoui: anInstruction [

	self integerFromFloating: anInstruction signed: false
]

{ #category : 'emitting - floating point' }
L2PFunctionCompiler >> emitFptrunc: anInstruction [

	self convertFloating: anInstruction
]

{ #category : 'emitting - arithmetic' }
L2PFunctionCompiler >> emitFreeze: anInstruction [
	"freeze pins down an undefined value. Values here are always defined."

	self push: anInstruction operands first.
	self storeResultOf: anInstruction
]

{ #category : 'emitting - floating point' }
L2PFunctionCompiler >> emitFrem: anInstruction [

	self floating: anInstruction send: #floatRemainder:with:width:
]

{ #category : 'emitting - floating point' }
L2PFunctionCompiler >> emitFsub: anInstruction [

	self floating: anInstruction send: #floatSubtract:with:width:
]

{ #category : 'emitting - intrinsics' }
L2PFunctionCompiler >> emitFunnelShiftLeft: anInstruction [
	"fshl(a, b, n): the high half of (a:b << n). With a = b it is a rotation. The amount counts
	modulo the width, and widths are powers of two."

	| type amount |
	type := anInstruction type.
	amount := anInstruction operands third.
	self pushUnsigned: anInstruction operands first.
	self pushUnsigned: amount.
	builder
		pushLiteral: type bits - 1;
		send: #bitAnd:;
		send: #bitShift:.
	self pushUnsigned: anInstruction operands second.
	self pushUnsigned: amount.
	builder
		pushLiteral: type bits - 1;
		send: #bitAnd:;
		pushLiteral: type bits;
		send: #-;
		send: #bitShift:;
		send: #bitOr:.
	self wrapTo: type.
	self storeResultOf: anInstruction
]

{ #category : 'emitting - intrinsics' }
L2PFunctionCompiler >> emitFunnelShiftRight: anInstruction [
	"fshr(a, b, n): the low half of (a:b >> n). With a = b it is a rotation. The amount counts
	modulo the width, and widths are powers of two."

	| type amount |
	type := anInstruction type.
	amount := anInstruction operands third.
	self pushUnsigned: anInstruction operands second.
	builder pushLiteral: 0.
	self pushUnsigned: amount.
	builder
		pushLiteral: type bits - 1;
		send: #bitAnd:;
		send: #-;
		send: #bitShift:.
	self pushUnsigned: anInstruction operands first.
	builder pushLiteral: type bits.
	self pushUnsigned: amount.
	builder
		pushLiteral: type bits - 1;
		send: #bitAnd:;
		send: #-;
		send: #bitShift:;
		send: #bitOr:.
	self wrapTo: type.
	self storeResultOf: anInstruction
]

{ #category : 'emitting - memory' }
L2PFunctionCompiler >> emitGetelementptr: anInstruction [

	self push: anInstruction operands first.
	anInstruction constantOffset = 0 ifFalse: [
		builder
			pushLiteral: anInstruction constantOffset;
			send: #+ ].
	anInstruction scaledIndices do: [ :each |
		self push: each key.
		builder
			pushLiteral: each value;
			send: #*;
			send: #+ ].
	(anInstruction constantOffset < 0 or: [ anInstruction scaledIndices isNotEmpty ]) ifTrue: [
		self wrapTo: anInstruction type ].
	self storeResultOf: anInstruction
]

{ #category : 'emitting - control' }
L2PFunctionCompiler >> emitHostCall: aDescription for: anInstruction [
	"Something only the host can do: send it to self under a selector made for it. Whoever
	runs the translated code implements that selector (L2PModuleCompiler>>hostHooks lists them)."

	builder pushReceiver.
	anInstruction operands do: [ :each | self push: each ].
	builder send: (linker hostSelectorFor: aDescription argumentCount: anInstruction operands size).
	anInstruction hasResult
		ifTrue: [ self storeResultOf: anInstruction ]
		ifFalse: [ builder popTop ]
]

{ #category : 'emitting - arithmetic' }
L2PFunctionCompiler >> emitIcmp: anInstruction [
	"Equality compares the values as they are kept. An ordering needs both sides read the way
	the predicate says, signed or unsigned."

	| predicate type selector |
	predicate := anInstruction predicate.
	type := anInstruction operands first type.
	selector := (Dictionary newFromPairs: #( #eq #= #ne #~= #ult #< #ule #<= #ugt #> #uge #>= #slt #< #sle #<= #sgt #> #sge #>= ))
		            at: predicate.
	((#( #eq #ne ) includes: predicate) or: [ type isPointer or: [ self isPlainInteger: type ] ]) ifFalse: [
		^ self unsupported: 'icmp ' , predicate , ' on ' , type printString ].
	(self comparesWordsInMemory: anInstruction) ifTrue: [
		self pushDifferenceOfLoads: anInstruction operands.
		builder
			pushLiteral: 0;
			send: selector.
		^ self storeResultOf: anInstruction ].
	anInstruction operands do: [ :each |
		(#( #eq #ne ) includes: predicate)
			ifTrue: [ self push: each ]
			ifFalse: [
				(#( #slt #sle #sgt #sge ) includes: predicate)
					ifTrue: [ self pushSigned: each ]
					ifFalse: [ self pushUnsigned: each ] ] ].
	builder send: selector.
	self storeResultOf: anInstruction
]

{ #category : 'emitting - helpers' }
L2PFunctionCompiler >> emitIf: trueBlock else: falseBlockOrNil [
	"Consume the Boolean on the stack and run the code one of the blocks emits. Both must
	leave the stack as they found it."

	| otherwise end |
	otherwise := self newLabel.
	builder jumpAheadTo: otherwise if: false.
	trueBlock value.
	falseBlockOrNil ifNil: [ ^ builder jumpAheadTarget: otherwise ].
	end := self newLabel.
	builder
		jumpAheadTo: end;
		jumpAheadTarget: otherwise.
	falseBlockOrNil value.
	builder jumpAheadTarget: end
]

{ #category : 'emitting - control' }
L2PFunctionCompiler >> emitInlineAssemblyCall: anInstruction [
	"Assembler text without an instruction does nothing: C code uses it to hide a value
	from the optimizer. The value goes in and comes out unchanged."

	"Any other assembler text is for the machine the bitcode was compiled for: left to the host."
	(self isAssemblyWithoutInstructions: anInstruction callee template) ifFalse: [
		^ self emitHostCall: anInstruction callee template for: anInstruction ].
	anInstruction hasResult ifFalse: [ ^ self ].
	anInstruction operands size = 1 ifFalse: [
		^ self unsupported: 'empty inline assembly with a result and ' , anInstruction operands size printString , ' operands' ].
	self push: anInstruction operands first.
	self storeResultOf: anInstruction
]

{ #category : 'emitting - control' }
L2PFunctionCompiler >> emitIntrinsic: anInstruction [
	"Intrinsic names end with the types they are used on (llvm.umin.i32); the part before
	selects what to emit."

	| name |
	name := anInstruction callee name.
	"Markers and hints: nothing to do."
	(#( 'llvm.lifetime.' 'llvm.va_end' 'llvm.prefetch.' 'llvm.assume' 'llvm.experimental.noalias.scope.decl' 'llvm.invariant.' 'llvm.dbg.' )
		 anySatisfy: [ :prefix | name beginsWith: prefix ]) ifTrue: [ ^ self ].
	"Intrinsics of the architecture the bitcode was compiled for: left to the host."
	(name beginsWith: 'llvm.wasm.') ifTrue: [ ^ self emitHostCall: name for: anInstruction ].
	(self emitFloatingIntrinsic: anInstruction named: name) ifTrue: [ ^ self ].
	name = 'llvm.trap' ifTrue: [
		^ builder
			  pushReceiver;
			  send: #unreachable;
			  popTop ].
	#( 'llvm.va_start' #emitVariableArgumentsStart: 'llvm.fshr.' #emitFunnelShiftRight: 'llvm.threadlocal.address.' #emitThreadLocalAddress: 'llvm.stacksave' #emitStackSave: 'llvm.stackrestore' #emitStackRestore: 'llvm.va_copy' #emitVariableArgumentsCopy: 'llvm.returnaddress' #emitReturnAddress: 'llvm.ptrmask.' #emitPointerMask: 'llvm.ucmp.' #emitUnsignedThreeWayComparison: 'llvm.scmp.' #emitSignedThreeWayComparison: 'llvm.bitreverse.' #emitBitReverse: 'llvm.ctpop.' #emitPopulationCount: 'llvm.ctlz.' #emitCountLeadingZeros: 'llvm.cttz.' #emitCountTrailingZeros: 'llvm.uadd.sat.' #emitSaturatingAddition: 'llvm.sadd.with.overflow.' #emitSignedAdditionWithOverflow: 'llvm.smul.with.overflow.' #emitSignedMultiplicationWithOverflow: 'llvm.memmove.' #emitMemoryMove: 'llvm.smin.' #emitSignedMinimum: 'llvm.smax.' #emitSignedMaximum: 'llvm.umin.' #emitUnsignedMinimum: 'llvm.umax.' #emitUnsignedMaximum: 'llvm.abs.' #emitAbsolute: 'llvm.usub.sat.' #emitSaturatingSubtraction: 'llvm.ssub.with.overflow.' #emitSignedSubtractionWithOverflow: 'llvm.uadd.with.overflow.' #emitUnsignedAdditionWithOverflow: 'llvm.umul.with.overflow.' #emitUnsignedMultiplicationWithOverflow: 'llvm.memcpy.' #emitMemoryCopy: 'llvm.memset.' #emitMemoryFill: 'llvm.bswap.' #emitByteSwap: 'llvm.fshl.' #emitFunnelShiftLeft: )
		pairsDo: [ :prefix :selector |
			(name beginsWith: prefix) ifTrue: [
				^ (anInstruction operands allSatisfy: [ :each |
					   each type isBoolean or: [ each type isPointer or: [ self isPlainInteger: each type ] ] ])
					  ifTrue: [ self perform: selector with: anInstruction ]
					  ifFalse: [ self unsupported: 'the intrinsic ' , name ] ] ].
	self unsupported: 'the intrinsic ' , name
]

{ #category : 'emitting - arithmetic' }
L2PFunctionCompiler >> emitInttoptr: anInstruction [

	self push: anInstruction operands first.
	anInstruction operands first type bits > anInstruction type bits ifTrue: [ self wrapTo: anInstruction type ].
	self storeResultOf: anInstruction
]

{ #category : 'emitting - memory' }
L2PFunctionCompiler >> emitLoad: anInstruction [

	(self canAccess: anInstruction accessType) ifFalse: [
		^ self unsupported: 'a load of ' , anInstruction accessType printString ].
	self pushLoadOf: anInstruction accessType at: anInstruction operands first.
	self storeResultOf: anInstruction
]

{ #category : 'emitting - arithmetic' }
L2PFunctionCompiler >> emitLshr: anInstruction [
	"A logical shift works on the unsigned value. Shifting a wide value by zero gives the
	unsigned value back, which may need to become signed again."

	(self isPlainInteger: anInstruction type) ifFalse: [
		^ self unsupported: 'lshr on ' , anInstruction type printString ].
	self pushUnsigned: anInstruction operands first.
	self pushNegatedShiftAmount: anInstruction operands second.
	builder send: #bitShift:.
	(self isWide: anInstruction type) ifTrue: [ self normalizeWide: anInstruction type ].
	self storeResultOf: anInstruction
]

{ #category : 'emitting - intrinsics' }
L2PFunctionCompiler >> emitMemoryCopy: anInstruction [
	"memcpy(destination, source, length): the regions do not overlap. ByteArray indices start at 1."

	| destination source length |
	destination := anInstruction operands first.
	source := anInstruction operands second.
	length := anInstruction operands third.
	builder pushInstVar: 1.
	self push: destination.
	builder
		pushLiteral: 1;
		send: #+.
	self push: destination.
	self pushUnsigned: length.
	builder
		send: #+;
		pushInstVar: 1.
	self push: source.
	builder
		pushLiteral: 1;
		send: #+;
		send: #replaceFrom:to:with:startingAt:;
		popTop
]

{ #category : 'emitting - intrinsics' }
L2PFunctionCompiler >> emitMemoryFill: anInstruction [
	"memset(destination, byte, length). Nearly every one clears a structure: a few stores do
	that when the length is known and short, and the machine copies zeros over the rest.
	Anything else is from:to:put:, which does nothing for an empty range."

	| destination byte length |
	destination := anInstruction operands first.
	byte := anInstruction operands second.
	length := anInstruction operands third.
	(byte isConstantInteger and: [ byte value = 0 ]) ifTrue: [
		(length isConstantInteger and: [ (self storesToClear: length value) size <= self maxStoresToClear ]) ifTrue: [
			^ self emitStoresClearing: length value at: destination ].
		builder pushReceiver.
		self push: destination.
		self pushUnsigned: length.
		^ builder
			  send: #clearMemoryAt:size:;
			  popTop ].
	builder pushInstVar: 1.
	self push: destination.
	builder
		pushLiteral: 1;
		send: #+.
	self push: destination.
	self push: anInstruction operands third.
	builder send: #+.
	self push: anInstruction operands second.
	builder
		send: #from:to:put:;
		popTop
]

{ #category : 'emitting - intrinsics' }
L2PFunctionCompiler >> emitMemoryMove: anInstruction [
	"memmove(destination, source, length): the regions may overlap, so the source is copied
	out first."

	| destination source length |
	destination := anInstruction operands first.
	source := anInstruction operands second.
	length := anInstruction operands third.
	builder pushInstVar: 1.
	self push: destination.
	builder
		pushLiteral: 1;
		send: #+.
	self push: destination.
	self pushUnsigned: length.
	builder
		send: #+;
		pushInstVar: 1.
	self push: source.
	builder
		pushLiteral: 1;
		send: #+.
	self push: source.
	self pushUnsigned: length.
	builder
		send: #+;
		send: #copyFrom:to:;
		pushLiteral: 1;
		send: #replaceFrom:to:with:startingAt:;
		popTop
]

{ #category : 'emitting - arithmetic' }
L2PFunctionCompiler >> emitMul: anInstruction [
	"The product of two 32-bit values can pass 2^60 and become a large integer before it is
	wrapped. When both factors are below 2^30 it cannot; otherwise one factor is split into
	16-bit halves, and every partial product stays small."

	| type first second split end |
	type := anInstruction type.
	first := anInstruction operands first.
	second := anInstruction operands second.
	(self splitsMultiplication: anInstruction) ifFalse: [
		^ self binary: anInstruction send: #* wrap: #wrapGrownTo: ].
	split := self newLabel.
	end := self newLabel.
	self push: first.
	self push: second.
	builder
		send: #bitOr:;
		pushLiteral: 16r3FFFFFFF;
		send: #<=;
		jumpAheadTo: split if: false.
	self push: first.
	self push: second.
	builder send: #*.
	self wrapTo: type.
	self storeResultOf: anInstruction.
	builder
		jumpAheadTo: end;
		jumpAheadTarget: split.
	self push: first.
	builder
		pushLiteral: 16rFFFF;
		send: #bitAnd:.
	self push: second.
	builder send: #*.
	self push: first.
	builder
		pushLiteral: -16;
		send: #bitShift:.
	self push: second.
	builder
		send: #*;
		pushLiteral: 16rFFFF;
		send: #bitAnd:;
		pushLiteral: 16;
		send: #bitShift:;
		send: #+.
	self wrapTo: type.
	self storeResultOf: anInstruction.
	builder jumpAheadTarget: end
]

{ #category : 'emitting - arithmetic' }
L2PFunctionCompiler >> emitOr: anInstruction [

	anInstruction type isBoolean ifTrue: [ ^ self logical: anInstruction send: #| ].
	self binary: anInstruction send: #bitOr: wrap: nil
]

{ #category : 'emitting - control' }
L2PFunctionCompiler >> emitPhi: anInstruction [
	"Nothing here: phis are assigned on the edges that enter the block (see jumpFrom:to:)."


]

{ #category : 'emitting - intrinsics' }
L2PFunctionCompiler >> emitPointerMask: anInstruction [
	"Clear bits of an address; clang uses it to align the va_list pointer."

	self push: anInstruction operands first.
	self push: anInstruction operands second.
	builder send: #bitAnd:.
	self storeResultOf: anInstruction
]

{ #category : 'emitting - intrinsics' }
L2PFunctionCompiler >> emitPopulationCount: anInstruction [
	"The number of 1 bits. Pharo has no primitive for it; the machine counts them."

	builder pushReceiver.
	self pushUnsigned: anInstruction operands first.
	builder send: #populationCountOf:.
	self storeResultOf: anInstruction
]

{ #category : 'emitting - arithmetic' }
L2PFunctionCompiler >> emitPtrtoint: anInstruction [
	"A pointer already is an integer."

	(self isPlainInteger: anInstruction type) ifFalse: [
		^ self unsupported: 'ptrtoint to ' , anInstruction type printString ].
	self push: anInstruction operands first.
	anInstruction type bits < anInstruction operands first type bits ifTrue: [ self wrapTo: anInstruction type ].
	self storeResultOf: anInstruction
]

{ #category : 'emitting - control' }
L2PFunctionCompiler >> emitRet: anInstruction [

	usesStack ifTrue: [
		builder
			pushTemp: self savedStackPointerTemp;
			storeInstVar: 2;
			popTop ].
	anInstruction operands
		ifEmpty: [ builder pushReceiver ]
		ifNotEmpty: [ :operands | self push: operands first ].
	builder returnTop
]

{ #category : 'emitting - intrinsics' }
L2PFunctionCompiler >> emitReturnAddress: anInstruction [
	"__builtin_return_address, the kernel's _RET_IP_: where the caller will continue. Code has
	no addresses here. The kernel only records or prints the value, and gets zero."

	builder pushLiteral: 0.
	self storeResultOf: anInstruction
]

{ #category : 'emitting - intrinsics' }
L2PFunctionCompiler >> emitSaturatingAddition: anInstruction [
	"Unsigned a + b, or the largest value when the sum does not fit."

	self pushUnsigned: anInstruction operands first.
	self pushUnsigned: anInstruction operands second.
	builder
		send: #+;
		pushLiteral: anInstruction type mask;
		send: #min:.
	(self isWide: anInstruction type) ifTrue: [ self normalizeWide: anInstruction type ].
	self storeResultOf: anInstruction
]

{ #category : 'emitting - intrinsics' }
L2PFunctionCompiler >> emitSaturatingSubtraction: anInstruction [
	"Unsigned a - b, or 0 when b is larger."

	self pushUnsigned: anInstruction operands first.
	self pushUnsigned: anInstruction operands second.
	builder
		send: #-;
		pushLiteral: 0;
		send: #max:.
	(self isWide: anInstruction type) ifTrue: [ self normalizeWide: anInstruction type ].
	self storeResultOf: anInstruction
]

{ #category : 'emitting - arithmetic' }
L2PFunctionCompiler >> emitSdiv: anInstruction [
	"C division truncates towards zero: quo:, not //."

	self signedBinary: anInstruction send: #quo:
]

{ #category : 'emitting - control' }
L2PFunctionCompiler >> emitSelect: anInstruction [

	| otherwise end |
	otherwise := self newLabel.
	end := self newLabel.
	self push: anInstruction operands first.
	builder jumpAheadTo: otherwise if: false.
	self push: anInstruction operands second.
	self storeResultOf: anInstruction.
	builder jumpAheadTo: end.
	builder jumpAheadTarget: otherwise.
	self push: anInstruction operands third.
	self storeResultOf: anInstruction.
	builder jumpAheadTarget: end
]

{ #category : 'emitting - arithmetic' }
L2PFunctionCompiler >> emitSext: anInstruction [

	| source |
	source := anInstruction operands first.
	source type isBoolean ifTrue: [
		^ self
			  store: ((self isWide: anInstruction type)
					   ifTrue: [ -1 ]
					   ifFalse: [ anInstruction type mask ])
			  or: 0
			  when: source
			  into: anInstruction ].
	(self isPlainInteger: source type) ifFalse: [ ^ self unsupported: 'sext from ' , source type printString ].
	self pushSigned: source.
	(self isWide: anInstruction type) ifFalse: [ self wrapTo: anInstruction type ].
	self storeResultOf: anInstruction
]

{ #category : 'emitting - arithmetic' }
L2PFunctionCompiler >> emitShl: anInstruction [
	"Narrow, by a constant: drop the bits that would leave the width before shifting, so the
	result never grows past it. Otherwise: shift, then wrap."

	| amount type |
	amount := anInstruction operands second.
	type := anInstruction type.
	(self isPlainInteger: type) ifFalse: [ ^ self unsupported: 'shl on ' , type printString ].
	self push: anInstruction operands first.
	(amount isConstantInteger and: [ (self isWide: type) not ])
		ifTrue: [
			builder
				pushLiteral: (type mask bitShift: amount value negated);
				send: #bitAnd:;
				pushLiteral: amount value;
				send: #bitShift: ]
		ifFalse: [
			self pushAmountOfLeftShift: amount.
			builder send: #bitShift:.
			self wrapGrownTo: type ].
	self storeResultOf: anInstruction
]

{ #category : 'emitting - intrinsics' }
L2PFunctionCompiler >> emitSignedAdditionWithOverflow: anInstruction [

	self signedWithOverflow: anInstruction send: #+
]

{ #category : 'emitting - intrinsics' }
L2PFunctionCompiler >> emitSignedMaximum: anInstruction [

	self choose: anInstruction when: #> pushing: #pushSigned:
]

{ #category : 'emitting - intrinsics' }
L2PFunctionCompiler >> emitSignedMinimum: anInstruction [

	self choose: anInstruction when: #< pushing: #pushSigned:
]

{ #category : 'emitting - intrinsics' }
L2PFunctionCompiler >> emitSignedMultiplicationWithOverflow: anInstruction [

	self signedWithOverflow: anInstruction send: #*
]

{ #category : 'emitting - intrinsics' }
L2PFunctionCompiler >> emitSignedSubtractionWithOverflow: anInstruction [

	self signedWithOverflow: anInstruction send: #-
]

{ #category : 'emitting - intrinsics' }
L2PFunctionCompiler >> emitSignedThreeWayComparison: anInstruction [
	"scmp(a, b): -1, 0 or 1 as a is below, equal to or above b, read as signed."

	#( #> #< ) do: [ :selector |
		self pushSigned: anInstruction operands first.
		self pushSigned: anInstruction operands second.
		builder
			send: selector;
			send: #asBit ].
	builder send: #-.
	self wrapSignedTo: anInstruction type.
	self storeResultOf: anInstruction
]

{ #category : 'emitting - floating point' }
L2PFunctionCompiler >> emitSitofp: anInstruction [

	self floatingFromInteger: anInstruction signed: true
]

{ #category : 'emitting - arithmetic' }
L2PFunctionCompiler >> emitSrem: anInstruction [
	"The C remainder has the sign of the dividend: rem:, not \\\\."

	self signedBinary: anInstruction send: #rem:
]

{ #category : 'emitting - intrinsics' }
L2PFunctionCompiler >> emitStackRestore: anInstruction [
	"llvm.stackrestore(p): give back what was taken from the C stack since the stacksave
	that answered p. The compiler brackets a scope that holds an array of variable length
	with the two."

	self push: anInstruction operands first.
	builder
		storeInstVar: 2;
		popTop
]

{ #category : 'emitting - intrinsics' }
L2PFunctionCompiler >> emitStackSave: anInstruction [
	"llvm.stacksave(): the stack pointer, for a later llvm.stackrestore."

	builder pushInstVar: 2.
	self storeResultOf: anInstruction
]

{ #category : 'emitting' }
L2PFunctionCompiler >> emitStopInsteadOf: anInstruction because: aString [
	"The instruction cannot be translated. In its place the method stops and says why; the
	send does not return. What it would answer stands for the instruction's value where the
	user expects one on the stack. At the end of a block it is returned, so that the block
	still ends."

	builder
		pushReceiver;
		pushLiteral: function name;
		pushLiteral: aString;
		send: #unsupportedInstructionIn:because:.
	linker noteStopIn: function.
	anInstruction == anInstruction block instructions last ifTrue: [ ^ builder returnTop ].
	(anInstruction hasResult and: [ plan isOnStack: anInstruction ]) ifFalse: [ builder popTop ]
]

{ #category : 'emitting - memory' }
L2PFunctionCompiler >> emitStore: anInstruction [

	| selector |
	anInstruction accessType isBoolean ifTrue: [ ^ self emitStoreOfBoolean: anInstruction ].
	selector := self selectorToRead: anInstruction accessType.
	selector ifNil: [ ^ self unsupported: 'a store of ' , anInstruction accessType printString ].
	builder pushInstVar: 1.
	self push: anInstruction operands second.
	self push: anInstruction operands first.
	builder
		send: (selector , 'put:') asSymbol;
		popTop
]

{ #category : 'emitting - memory' }
L2PFunctionCompiler >> emitStoreOfBoolean: anInstruction [
	"An i1 in memory is a byte holding 0 or 1."

	| otherwise end |
	otherwise := self newLabel.
	end := self newLabel.
	self push: anInstruction operands first.
	builder jumpAheadTo: otherwise if: false.
	#( 1 0 ) do: [ :byte |
		builder pushInstVar: 1.
		self push: anInstruction operands second.
		builder
			pushLiteral: byte;
			send: #uint8AtOffset:put:;
			popTop ]
		separatedBy: [
			builder
				jumpAheadTo: end;
				jumpAheadTarget: otherwise ].
	builder jumpAheadTarget: end
]

{ #category : 'emitting - intrinsics' }
L2PFunctionCompiler >> emitStoresClearing: aSize at: aPointer [
	"Write zeros with as few stores as the size allows, the widest first. An address does
	not have to be aligned."

	(self storesToClear: aSize) do: [ :store |
		builder pushInstVar: 1.
		self push: aPointer.
		store key = 0 ifFalse: [
			builder
				pushLiteral: store key;
				send: #+ ].
		builder
			pushLiteral: 0;
			send: store value;
			popTop ]
]

{ #category : 'emitting - arithmetic' }
L2PFunctionCompiler >> emitSub: anInstruction [

	self binary: anInstruction send: #- wrap: #wrapSignedTo:
]

{ #category : 'emitting - control' }
L2PFunctionCompiler >> emitSwitch: anInstruction [
	"Sista V1 has no jump through a table, so a few cases are a chain of comparisons and more
	are a search by halves."

	| type |
	type := anInstruction operands first type.
	(self isPlainInteger: type) ifFalse: [ ^ self unsupported: 'switch on ' , type printString ].
	self switch: anInstruction emitting: true jump: [ :target | self jumpFrom: anInstruction block to: target ]
]

{ #category : 'emitting - arithmetic' }
L2PFunctionCompiler >> emitTrunc: anInstruction [

	(anInstruction type isBoolean or: [ self isPlainInteger: anInstruction type ]) ifFalse: [
		^ self unsupported: 'trunc to ' , anInstruction type printString ].
	self push: anInstruction operands first.
	anInstruction type isBoolean
		ifTrue: [
			builder
				pushLiteral: 1;
				send: #bitAnd:;
				pushLiteral: 1;
				send: #= ]
		ifFalse: [ self wrapTo: anInstruction type ].
	self storeResultOf: anInstruction
]

{ #category : 'emitting - arithmetic' }
L2PFunctionCompiler >> emitUdiv: anInstruction [

	self unsignedBinary: anInstruction send: #//
]

{ #category : 'emitting - floating point' }
L2PFunctionCompiler >> emitUitofp: anInstruction [

	self floatingFromInteger: anInstruction signed: false
]

{ #category : 'emitting - control' }
L2PFunctionCompiler >> emitUnreachable: anInstruction [
	"The program said it never gets here. If it does, stop it."

	builder
		pushReceiver;
		send: #unreachable;
		returnTop
]

{ #category : 'emitting - intrinsics' }
L2PFunctionCompiler >> emitUnsignedAdditionWithOverflow: anInstruction [

	self unsignedWithOverflow: anInstruction send: #+
]

{ #category : 'emitting - intrinsics' }
L2PFunctionCompiler >> emitUnsignedMaximum: anInstruction [

	self choose: anInstruction when: #> pushing: #pushUnsigned:
]

{ #category : 'emitting - intrinsics' }
L2PFunctionCompiler >> emitUnsignedMinimum: anInstruction [

	self choose: anInstruction when: #< pushing: #pushUnsigned:
]

{ #category : 'emitting - intrinsics' }
L2PFunctionCompiler >> emitUnsignedMultiplicationWithOverflow: anInstruction [

	self unsignedWithOverflow: anInstruction send: #*
]

{ #category : 'emitting - intrinsics' }
L2PFunctionCompiler >> emitUnsignedThreeWayComparison: anInstruction [
	"ucmp(a, b): -1, 0 or 1 as a is below, equal to or above b."

	#( #> #< ) do: [ :selector |
		self pushUnsigned: anInstruction operands first.
		self pushUnsigned: anInstruction operands second.
		builder
			send: selector;
			send: #asBit ].
	builder send: #-.
	self wrapSignedTo: anInstruction type.
	self storeResultOf: anInstruction
]

{ #category : 'emitting - intrinsics' }
L2PFunctionCompiler >> emitThreadLocalAddress: anInstruction [
	"llvm.threadlocal.address(variable): where the running thread has its own copy."

	self push: anInstruction operands first.
	self storeResultOf: anInstruction
]

{ #category : 'emitting - arithmetic' }
L2PFunctionCompiler >> emitUrem: anInstruction [

	self unsignedBinary: anInstruction send: #\\
]

{ #category : 'emitting - intrinsics' }
L2PFunctionCompiler >> emitVariableArgumentsCopy: anInstruction [
	"va_copy(destination, source): a va_list is one pointer."

	builder pushInstVar: 1.
	self push: anInstruction operands first.
	builder pushInstVar: 1.
	self push: anInstruction operands second.
	builder
		send: #uint32AtOffset:;
		send: #uint32AtOffset:put:;
		popTop
]

{ #category : 'emitting - intrinsics' }
L2PFunctionCompiler >> emitVariableArgumentsStart: anInstruction [
	"va_start(list): the list starts at the address the caller passed as the last argument."

	function isVariadic ifFalse: [ ^ self unsupported: 'va_start in a function that is not variadic' ].
	builder pushInstVar: 1.
	self push: anInstruction operands first.
	builder
		pushTemp: self variableArgumentsTemp;
		send: #uint32AtOffset:put:;
		popTop
]

{ #category : 'emitting - control' }
L2PFunctionCompiler >> emitVariadicCall: anInstruction [
	"The call of a function like printf. The declared arguments are passed as usual. The others
	are written to the C stack, each at its own alignment in slots of at least 4 bytes, and
	their address is passed as one more argument. This is the layout that the va_arg code
	clang emits for the wasm32 triple walks through."

	| fixed |
	fixed := anInstruction fixedArgumentCount.
	fixed > 14 ifTrue: [ ^ self unsupported: 'a variadic function with more than 14 declared arguments' ].
	self
		emitCall: anInstruction
		direct: (anInstruction operands first: fixed)
		inMemory: (anInstruction operands allButFirst: fixed)
]

{ #category : 'emitting - arithmetic' }
L2PFunctionCompiler >> emitXor: anInstruction [

	anInstruction type isBoolean ifTrue: [ ^ self logical: anInstruction send: #xor: ].
	self binary: anInstruction send: #bitXor: wrap: nil
]

{ #category : 'emitting - arithmetic' }
L2PFunctionCompiler >> emitZext: anInstruction [
	"The unsigned value is its own zero extension."

	| source |
	source := anInstruction operands first.
	source type isBoolean ifTrue: [ ^ self store: 1 or: 0 when: source into: anInstruction ].
	(self isPlainInteger: source type) ifFalse: [ ^ self unsupported: 'zext from ' , source type printString ].
	self pushUnsigned: source.
	self storeResultOf: anInstruction
]

{ #category : 'emitting - floating point' }
L2PFunctionCompiler >> floating: anInstruction send: aSelector [
	"An operation of one type: the operands and the result have the same width."

	^ self floating: anInstruction send: aSelector of: anInstruction operands
]

{ #category : 'emitting - floating point' }
L2PFunctionCompiler >> floating: anInstruction send: aSelector of: operands [
	"Send the machine a floating-point message: the operands as the bits they are kept as,
	then their width."

	(operands allSatisfy: [ :each | each type isCarriedFloat ]) ifFalse: [
		^ self unsupported: anInstruction opcode , ' on ' , operands first type printString ].
	builder pushReceiver.
	operands do: [ :each | self push: each ].
	builder
		pushLiteral: operands first type bits;
		send: aSelector.
	self storeResultOf: anInstruction
]

{ #category : 'compiling' }
L2PFunctionCompiler >> fetchArgumentsInMemory [
	"The arguments from the 15th on, when there are more than 15 (emitCall:direct:inMemory:)."

	| inMemory offsets |
	function parameters size > 15 ifFalse: [ ^ self ].
	inMemory := function parameters allButFirst: 14.
	offsets := self offsetsInMemoryOf: (inMemory collect: [ :each | each type ]).
	inMemory withIndexDo: [ :each :index |
		builder
			pushInstVar: 1;
			pushTemp: self variableArgumentsTemp;
			pushLiteral: (offsets at: index);
			send: #+;
			send: (self selectorToRead: each type);
			storeTemp: (temps at: each);
			popTop ]
]

{ #category : 'emitting - floating point' }
L2PFunctionCompiler >> floatingFromInteger: anInstruction signed: isSigned [
	"An i1 is a Boolean here, and true read as signed is -1."

	| source |
	source := anInstruction operands first.
	(anInstruction type isCarriedFloat and: [ source type isBoolean or: [ self isPlainInteger: source type ] ]) ifFalse: [
		^ self unsupported: anInstruction opcode , ' from ' , source type printString , ' to ' , anInstruction type printString ].
	builder pushReceiver.
	source type isBoolean
		ifTrue: [
			self push: source.
			builder send: #asBit.
			isSigned ifTrue: [
				builder
					pushLiteral: -1;
					send: #* ] ]
		ifFalse: [
			isSigned
				ifTrue: [ self pushSigned: source ]
				ifFalse: [ self pushUnsigned: source ] ].
	builder
		pushLiteral: anInstruction type bits;
		send: #floatFromInteger:width:.
	self storeResultOf: anInstruction
]

{ #category : 'emitting - helpers' }
L2PFunctionCompiler >> halfOf: aType [
	"The value of the sign bit: 2^(N-1)."

	^ 1 bitShift: aType bits - 1
]

{ #category : 'initialization' }
L2PFunctionCompiler >> initialize [

	super initialize.
	temps := IdentityDictionary new.
	pendingAheadJumps := IdentityDictionary new.
	backJumpCounts := IdentityDictionary new.
	brokenStop := false.
	order := IdentityDictionary new.
	plan := L2PStackPlan new.
	overflowTemps := IdentityDictionary new
]

{ #category : 'emitting - floating point' }
L2PFunctionCompiler >> integerFromFloating: anInstruction signed: isSigned [

	| source |
	source := anInstruction operands first.
	(source type isCarriedFloat and: [ (self isPlainInteger: anInstruction type) ]) ifFalse: [
		^ self unsupported: anInstruction opcode , ' from ' , source type printString , ' to ' , anInstruction type printString ].
	builder pushReceiver.
	self push: source.
	builder
		pushLiteral: source type bits;
		pushLiteral: anInstruction type bits;
		pushLiteral: isSigned;
		send: #integerFromFloat:width:bits:signed:.
	self storeResultOf: anInstruction
]

{ #category : 'emitting - helpers' }
L2PFunctionCompiler >> isAssemblyWithoutInstructions: aString [
	"Whether the text of an inline assembly is empty or holds only comments, which start
	with # in the assembler of the triple the bitcode is compiled for. Some C code writes
	a comment there to say why the value is hidden."

	^ aString lines allSatisfy: [ :each |
		  | line |
		  line := each trimBoth.
		  line isEmpty or: [ line first = $# ] ]
]

{ #category : 'testing' }
L2PFunctionCompiler >> isPlainInteger: aType [
	"An integer this compiler computes with: not an i1 (kept as a Boolean), at most 128 bits.
	(128-bit values only pass through arithmetic and arguments: the compiler's helpers for
	64-bit division and multiplication use them. They cannot be loaded or stored.)"

	^ aType isInteger and: [ aType isBoolean not and: [ aType bits <= 128 ] ]
]

{ #category : 'testing' }
L2PFunctionCompiler >> isWide: aType [
	"Whether values of this type are kept signed. Up to 60 bits an unsigned value is always a
	SmallInteger. Above that, half of the unsigned range would be large integers, among them
	every small negative number, so these types are kept signed instead: then only values
	beyond 2^60 in either direction are large. The bits of a double are kept like an i64."

	^ (aType isInteger or: [ aType isCarriedFloat ]) and: [ aType bits > 60 ]
]

{ #category : 'emitting - control' }
L2PFunctionCompiler >> jumpFrom: aBlock to: aTarget [

	self phiCopiesFrom: aBlock to: aTarget.
	(order at: aTarget) <= (order at: aBlock)
		ifTrue: [ builder jumpBackTo: (self labelOf: aTarget) ]
		ifFalse: [
			pendingAheadJumps at: aTarget put: (pendingAheadJumps at: aTarget ifAbsent: [ 0 ]) + 1.
			builder jumpAheadTo: (self labelOf: aTarget) ]
]

{ #category : 'emitting - control' }
L2PFunctionCompiler >> labelOf: aBlock [
	"The builder keeps labels by identity; the block itself will do."

	^ aBlock
]

{ #category : 'emitting - helpers' }
L2PFunctionCompiler >> logical: anInstruction send: aSelector [
	"and, or, xor on i1: the operands are Booleans."

	self push: anInstruction operands first.
	self push: anInstruction operands second.
	builder send: aSelector.
	self storeResultOf: anInstruction
]

{ #category : 'compiling' }
L2PFunctionCompiler >> maxDirectTemps [
	"A method frame has 56 slots for its temporaries and its expression stack together. Keep
	16 for the stack: calls push up to 15 arguments and a receiver."

	^ 40
]

{ #category : 'emitting - intrinsics' }
L2PFunctionCompiler >> maxStoresToClear [
	"64 bytes. One send to the machine and one copy take as long as ten stores, and a store
	is nine bytes of a method that the JIT refuses when it grows too large."

	^ 8
]

{ #category : 'compiling' }
L2PFunctionCompiler >> maxTempVectors [
	"Each is a temporary less for the values the code names most often."

	^ 24
]

{ #category : 'compiling' }
L2PFunctionCompiler >> maxTempsPerVector [
	"The bytecode that makes the Array of a temp vector says its size in seven bits."

	^ 127
]

{ #category : 'compiling' }
L2PFunctionCompiler >> methodWithFewLiterals: anIR [
	"The JIT takes methods with up to 255 literals and leaves the others to the interpreter.
	For a method with more, generate the bytecode again with the small integers in it: the
	constants of a large function are mostly such. Not for every method, since pushing one of
	the first 32 literals is a byte shorter. The same second encoder writes the jumps that
	are too far for the usual one, which refuses the method."

	| method |
	anIR compilationContext: (anIR compilationContext copy
			 bytecodeGeneratorClass: L2PBytecodeGenerator;
			 yourself).
	method := [ anIR compiledMethod ] on: Error do: [ nil ].
	(method notNil and: [ method numLiterals <= self class maxLiteralsOfTheJIT ]) ifTrue: [ ^ method ].
	anIR compilationContext: (anIR compilationContext copy
			 encoderClass: L2PLiteralSparingEncoder;
			 yourself).
	^ anIR generate
]

{ #category : 'emitting - control' }
L2PFunctionCompiler >> newLabel [
	"A label inside the code of one instruction. The builder keeps labels by identity."

	^ Object new
]

{ #category : 'emitting - helpers' }
L2PFunctionCompiler >> normalizeWide: aType [
	"Bring the integer on the stack into the signed range of a wide type. A SmallInteger is
	always in range, and checking that takes two comparisons of small integers; only a large
	integer goes through ((v + half) wrapped) - half."

	| slow done |
	slow := self newLabel.
	done := self newLabel.
	builder
		pushDup;
		pushLiteral: SmallInteger maxVal;
		send: #<=;
		jumpAheadTo: slow if: false;
		pushDup;
		pushLiteral: SmallInteger minVal;
		send: #>=;
		jumpAheadTo: done if: true;
		jumpAheadTarget: slow;
		pushLiteral: (self halfOf: aType);
		send: #+;
		pushLiteral: aType mask;
		send: #bitAnd:;
		pushLiteral: (self halfOf: aType);
		send: #-;
		jumpAheadTarget: done
]

{ #category : 'emitting - helpers' }
L2PFunctionCompiler >> offsetsInMemoryOf: types [
	"Where the arguments of these types are that a caller writes to the C stack, and at the
	end how much they take: each at its own alignment in slots of at least 4 bytes. This is
	the layout that the va_arg code clang emits for the wasm32 triple walks through."

	| size offsets |
	size := 0.
	offsets := types asOrderedCollection collect: [ :each |
		           | alignment offset |
		           alignment := each alignment max: 4.
		           offset := size + alignment - 1 // alignment * alignment.
		           size := offset + (each byteSize + 3 // 4 * 4).
		           offset ].
	offsets add: size.
	^ offsets
]

{ #category : 'compiling' }
L2PFunctionCompiler >> overflowVectorTemp: aNumber [

	^ ('overflow' , aNumber printString) asSymbol
]

{ #category : 'emitting - control' }
L2PFunctionCompiler >> phiCopiesFrom: aBlock to: aTarget [
	"Assign the phis of the target for this edge. They change together: a phi may read another
	phi of the same block and must see the value from before the edge. So a phi is assigned
	only once no assignment still waiting reads it. What remains then reads in a circle: those
	values are all pushed first, and stored after. An undefined value is assigned too, as 0: a
	program may store it, or pass it on, where nobody looks at it, and a temporary that was
	never assigned is nil, which no memory takes."

	| copies free |
	copies := OrderedCollection new.
	aTarget phis do: [ :phi |
		| value |
		value := phi operands at: (phi blocks indexOf: aBlock).
		value == phi ifFalse: [ copies add: phi -> value ] ].
	[
	free := copies
		        detect: [ :each | copies noneSatisfy: [ :other | other ~~ each and: [ other value == each key ] ] ]
		        ifNone: [ nil ].
	free notNil ] whileTrue: [
		self push: free value.
		self storeResultOf: free key.
		copies remove: free ].
	copies do: [ :each | self push: each value ].
	copies reverseDo: [ :each | self storeResultOf: each key ]
]

{ #category : 'emitting - helpers' }
L2PFunctionCompiler >> performWithArguments: aCount [
	"Send the selector on the stack, which is under aCount arguments, to the receiver under it."

	aCount <= 4
		ifTrue: [
			builder send: (#( #perform: #perform:with: #perform:with:with: #perform:with:with:with: #perform:with:with:with:with: )
					 at: aCount + 1) ]
		ifFalse: [
			builder
				pushConsArray: aCount;
				send: #perform:withArguments: ]
]

{ #category : 'emitting - helpers' }
L2PFunctionCompiler >> push: aValue [
	"Push the value in the form its type is kept in: unsigned up to 60 bits, signed above."

	(temps includesKey: aValue) ifTrue: [ ^ self pushTempOf: aValue ].
	(plan isOnStack: aValue) ifTrue: [ ^ self emit: aValue ].
	aValue isConstantInteger ifTrue: [
		aValue type isBoolean ifTrue: [ ^ builder pushLiteral: aValue value = 1 ].
		^ builder pushLiteral: ((self isWide: aValue type)
				   ifTrue: [ aValue signedValue ]
				   ifFalse: [ aValue value ]) ].
	aValue isUndefined ifTrue: [
		^ builder pushLiteral: (aValue type isBoolean
				   ifTrue: [ false ]
				   ifFalse: [ 0 ]) ].
	(linker threadLocalIn: aValue) ifTrue: [ ^ self pushThreadLocal: aValue ].
	linker relativeData ifTrue: [ ^ self pushPlaced: aValue ].
	builder pushLiteral: (linker addressOf: aValue)
]

{ #category : 'emitting - helpers' }
L2PFunctionCompiler >> pushAmountOfLeftShift: aValue [
	"How far to shift left, below the width of the type. The result of a shift by more is
	undefined, but the shift itself is not forbidden: the compiler moves it in front of the
	test that was to keep it from happening (x ? 1 << (x - 1) : 0) and drops the result. A
	shift by 2^32 - 1 would then ask the image for an integer of half a gigabyte. So the
	amount is cut to the width, unless an and did that already."

	| mask |
	mask := (1 bitShift: (aValue type bits - 1) highBit) - 1.
	aValue isConstantInteger ifTrue: [ ^ builder pushLiteral: (aValue value bitAnd: mask) ].
	self push: aValue.
	(aValue isInstruction and: [
		 aValue opcode == #and and: [
			 aValue operands second isConstantInteger and: [ aValue operands second value <= mask ] ] ]) ifTrue: [ ^ self ].
	builder
		pushLiteral: mask;
		send: #bitAnd:
]

{ #category : 'emitting - memory' }
L2PFunctionCompiler >> pushDifferenceOfLoads: twoLoads [
	"Push 0 when the two 64-bit words in memory are the same and another small integer when
	not. The words are compared half by half and never put together: one with random bits,
	such as the secret by which an allocator knows its own pages, would be a large integer."

	#( 0 4 ) do: [ :offset |
		twoLoads do: [ :each |
			builder pushInstVar: 1.
			self push: each operands first.
			offset = 0 ifFalse: [
				builder
					pushLiteral: offset;
					send: #+ ].
			builder send: #uint32AtOffset: ].
		builder send: #- ].
	builder send: #bitOr:
]

{ #category : 'emitting - memory' }
L2PFunctionCompiler >> pushLoadOf: aType at: aPointer [
	"Push what memory holds at that address, in the form the type is kept in.
	An i1 in memory is a byte holding 0 or 1.
	A 64-bit value is read as two halves, the high one signed: (high << 32) + low is the signed
	value, and a SmallInteger whenever it fits. The ByteArray primitive that reads 64 bits
	signed is not used: on VM 10.2.1 (aarch64) it answers wrong integers for values outside
	the SmallInteger range."

	builder pushInstVar: 1.
	self push: aPointer.
	(self isWide: aType) ifTrue: [
		builder
			pushLiteral: 4;
			send: #+;
			send: #int32AtOffset:;
			pushLiteral: 32;
			send: #bitShift:;
			pushInstVar: 1.
		self push: aPointer.
		^ builder
			  send: #uint32AtOffset:;
			  send: #+ ].
	aType isBoolean ifTrue: [
		^ builder
			  send: #uint8AtOffset:;
			  pushLiteral: 0;
			  send: #~= ].
	builder send: (self selectorToRead: aType)
]

{ #category : 'emitting - helpers' }
L2PFunctionCompiler >> pushNegatedShiftAmount: aValue [
	"bitShift: shifts right when its argument is negative."

	aValue isConstantInteger ifTrue: [ ^ builder pushLiteral: aValue value negated ].
	builder pushLiteral: 0.
	self pushUnsigned: aValue.
	builder send: #-
]

{ #category : 'emitting - helpers' }
L2PFunctionCompiler >> pushPlaced: aValue [
	"Push a constant address of a program that can be placed. The address of a global is the
	machine's dataBase, its fourth variable, plus the address the global was laid out at:
	one push and one addition of small integers more than a number in the method.

	A constant can also hold the place of the globals another number of times, or be narrower
	than an address: what the compiler leaves of p - table + 1 in 8 bits is the low byte of
	p plus the constant 1 - table, which holds the place -1 times. Such a constant is the
	place times that number plus the rest, cut to the width of its type."

	| bases type |
	bases := linker basesIn: aValue.
	bases = 0 ifTrue: [ ^ builder pushLiteral: (linker addressOf: aValue) ].
	type := aValue type.
	builder pushInstVar: 4.
	bases = 1 ifFalse: [
		builder
			pushLiteral: bases;
			send: #* ].
	builder
		pushLiteral: (linker offsetOf: aValue);
		send: #+.
	((bases = 1 and: [ type isInteger not or: [ type bits = 32 ] ]) or: [ self isWide: type ]) ifTrue: [ ^ self ].
	builder
		pushLiteral: (type isInteger
				 ifTrue: [ type mask ]
				 ifFalse: [ 16rFFFFFFFF ]);
		send: #bitAnd:
]

{ #category : 'emitting - helpers' }
L2PFunctionCompiler >> pushSigned: aValue [
	"Push the value as a signed Smalltalk integer. A wide value is kept that way. A narrow one
	is kept unsigned: ((v + half) wrapped) - half."

	| type |
	type := aValue type.
	aValue isConstantInteger ifTrue: [ ^ builder pushLiteral: aValue signedValue ].
	self push: aValue.
	(self isWide: type) ifTrue: [ ^ self ].
	builder
		pushLiteral: (self halfOf: type);
		send: #+.
	self wrapTo: type.
	builder
		pushLiteral: (self halfOf: type);
		send: #-
]

{ #category : 'emitting - helpers' }
L2PFunctionCompiler >> pushThreadLocal: aValue [
	"Push the address of the running thread's own copy of a thread-local variable: the
	machine's threadPointer, its fifth variable, plus the distance from there, which is the
	same for every thread and negative (L2PModuleCompiler>>threadOffsetOf:)."

	builder
		pushInstVar: 5;
		pushLiteral: (linker threadOffsetOf: aValue);
		send: #+
]

{ #category : 'emitting - helpers' }
L2PFunctionCompiler >> pushTempOf: aValue [

	| name |
	name := temps at: aValue.
	overflowTemps
		at: name
		ifPresent: [ :vector | builder pushRemoteTemp: name inVector: vector ]
		ifAbsent: [ builder pushTemp: name ]
]

{ #category : 'emitting - helpers' }
L2PFunctionCompiler >> pushUnsigned: aValue [
	"Push the value as an unsigned Smalltalk integer. A narrow value is kept that way. A wide
	one is kept signed; it is its own unsigned value unless it is negative, and only then is
	the large-integer arithmetic needed."

	| done |
	aValue isConstantInteger ifTrue: [ ^ builder pushLiteral: aValue value ].
	self push: aValue.
	(self isWide: aValue type) ifFalse: [ ^ self ].
	done := self newLabel.
	builder
		pushDup;
		pushLiteral: 0;
		send: #>=;
		jumpAheadTo: done if: true;
		pushLiteral: aValue type mask;
		send: #bitAnd:;
		jumpAheadTarget: done
]

{ #category : 'testing' }
L2PFunctionCompiler >> pushesOnce: aValue into: aUser [
	"Whether the code emitted for aUser pushes this operand exactly once. Only then may the
	operand be computed in place, on the stack (L2PStackPlan). When in doubt, no."

	| opcode |
	opcode := aUser opcode.
	(#( #add #sub #and #or #xor #shl #lshr #ashr #icmp #zext #sext #trunc #getelementptr #ptrtoint #inttoptr #select #br #ret #freeze ) includes: opcode)
		ifTrue: [ ^ true ].
	opcode == #mul ifTrue: [ ^ (self splitsMultiplication: aUser) not ].
	opcode == #store ifTrue: [ ^ aUser accessType isBoolean not and: [ (self selectorToRead: aUser accessType) notNil ] ].
	opcode == #load ifTrue: [ ^ (self isWide: aUser accessType) not ].
	opcode == #call ifTrue: [
		^ aUser fixedArgumentCount isNil and: [
			  aUser callee isInlineAssembly not and: [ aUser callee isFunction not or: [ aUser callee isIntrinsic not ] ] ] ].
	^ false
]

{ #category : 'compiling' }
L2PFunctionCompiler >> savedStackPointerTemp [

	^ #savedStackPointer
]

{ #category : 'emitting - helpers' }
L2PFunctionCompiler >> selectorToRead: aType [
	"64-bit values are read and written signed, the way they are kept. A float or a double is
	read and written as the integer its bits make."

	(aType isPointer or: [ aType isCarriedFloat or: [ self isPlainInteger: aType ] ]) ifFalse: [ ^ nil ].
	^ (Dictionary newFromPairs: #( 8 #uint8AtOffset: 16 #uint16AtOffset: 32 #uint32AtOffset: 64 #int64AtOffset: ))
		  at: aType bits
		  ifAbsent: [ nil ]
]

{ #category : 'emitting - helpers' }
L2PFunctionCompiler >> signedBinary: anInstruction send: aSelector [

	(self isPlainInteger: anInstruction type) ifFalse: [
		^ self unsupported: anInstruction opcode , ' on ' , anInstruction type printString ].
	self pushSigned: anInstruction operands first.
	self pushSigned: anInstruction operands second.
	builder send: aSelector.
	self wrapSignedTo: anInstruction type.
	self storeResultOf: anInstruction
]

{ #category : 'emitting - helpers' }
L2PFunctionCompiler >> signedWithOverflow: anInstruction send: aSelector [
	"The result is a pair: the wrapped result, and whether the true result did not fit.
	The pair is an Array; extractvalue reads it. The true result is parked in the instruction's
	own temporary while the pair is built: it did not fit when wrapping changed its signed value."

	| type |
	type := anInstruction operands first type.
	self pushSigned: anInstruction operands first.
	self pushSigned: anInstruction operands second.
	builder send: aSelector.
	self storeKeepingResultOf: anInstruction.
	self wrapTo: type.
	builder pushDup.
	(self isWide: type) ifFalse: [
		builder
			pushLiteral: (self halfOf: type);
			send: #+.
		self wrapTo: type.
		builder
			pushLiteral: (self halfOf: type);
			send: #- ].
	self pushTempOf: anInstruction.
	builder
		send: #~=;
		pushConsArray: 2.
	self storeResultOf: anInstruction
]

{ #category : 'testing' }
L2PFunctionCompiler >> splitsMultiplication: anInstruction [
	"Whether this multiplication takes the path that splits a factor into halves (see emitMul:)."

	| type small |
	type := anInstruction type.
	small := [ :value | value isConstantInteger and: [ value value < (1 bitShift: 28) ] ].
	^ (self isPlainInteger: type) and: [
		  type bits > 30 and: [
			  (self isWide: type) not and: [
				  (small value: anInstruction operands first) not and: [ (small value: anInstruction operands second) not ] ] ] ]
]

{ #category : 'emitting - helpers' }
L2PFunctionCompiler >> store: trueValue or: falseValue when: aBoolean into: anInstruction [
	"Turn an i1 into an integer."

	| otherwise end |
	otherwise := self newLabel.
	end := self newLabel.
	self push: aBoolean.
	builder
		jumpAheadTo: otherwise if: false;
		pushLiteral: trueValue.
	self storeResultOf: anInstruction.
	builder
		jumpAheadTo: end;
		jumpAheadTarget: otherwise;
		pushLiteral: falseValue.
	self storeResultOf: anInstruction.
	builder jumpAheadTarget: end
]

{ #category : 'emitting - helpers' }
L2PFunctionCompiler >> storeKeepingResultOf: anInstruction [
	"Store the top of the stack as the result, and leave it on the stack."

	| name |
	name := temps at: anInstruction.
	overflowTemps
		at: name
		ifPresent: [ :vector | builder storeRemoteTemp: name inVector: vector ]
		ifAbsent: [ builder storeTemp: name ]
]

{ #category : 'emitting - memory' }
L2PFunctionCompiler >> storeOf: aType at: aPointer value: aBlock [
	"Write to memory what the code emitted by aBlock leaves on the stack."

	builder pushInstVar: 1.
	self push: aPointer.
	aBlock value.
	builder
		send: ((self selectorToRead: aType) , 'put:') asSymbol;
		popTop
]

{ #category : 'emitting - helpers' }
L2PFunctionCompiler >> storeResultOf: anInstruction [
	"The result of an instruction is on the stack: put it where it lives. For a value kept on
	the stack, that is where it is."

	(plan isOnStack: anInstruction) ifTrue: [ ^ self ].
	self storeKeepingResultOf: anInstruction.
	builder popTop
]

{ #category : 'emitting - intrinsics' }
L2PFunctionCompiler >> storesToClear: aSize [
	"The stores that clear aSize bytes: offset -> selector."

	| stores offset |
	stores := OrderedCollection new.
	offset := 0.
	#( 8 #int64AtOffset:put: 4 #uint32AtOffset:put: 2 #uint16AtOffset:put: 1 #uint8AtOffset:put: ) pairsDo: [ :width :selector |
		aSize - offset // width timesRepeat: [
			stores add: offset -> selector.
			offset := offset + width ] ].
	^ stores
]

{ #category : 'emitting - control' }
L2PFunctionCompiler >> switch: anInstruction emitting: aBoolean jump: aBlock [
	"Go through the code of a switch: aBlock is called with the target of every jump it has,
	in order. Comparisons are emitted only when aBoolean says so: countBackJumps needs the
	same jumps before anything is emitted."

	| cases ranges |
	cases := (2 to: anInstruction operands size) collect: [ :index |
		         | constant value |
		         constant := anInstruction operands at: index.
		         value := (self isWide: constant type)
			                  ifTrue: [ constant signedValue ]
			                  ifFalse: [ constant value ].
		         { value. value. (anInstruction blocks at: index) } ].
	cases size <= 4 ifTrue: [
		^ self switch: anInstruction over: cases emitting: aBoolean jump: aBlock ].
	"Neighbours that go to the same place are one range."
	ranges := OrderedCollection new.
	(cases asArray sorted: [ :a :b | a first <= b first ]) do: [ :each |
		(ranges isNotEmpty and: [ ranges last second + 1 = each first and: [ ranges last third == each third ] ])
			ifTrue: [ ranges last at: 2 put: each first ]
			ifFalse: [ ranges add: each ] ].
	self switch: anInstruction over: ranges emitting: aBoolean jump: aBlock
]

{ #category : 'emitting - control' }
L2PFunctionCompiler >> switch: anInstruction over: ranges emitting: aBoolean jump: aBlock [
	"Each of the ranges is the first value, the last value and where they go. See
	switch:emitting:jump:."

	| value half upper |
	value := anInstruction operands first.
	ranges size <= 4 ifTrue: [
		ranges do: [ :range |
			| next |
			next := self newLabel.
			aBoolean ifTrue: [
				self push: value.
				builder
					pushLiteral: range first;
					send: (range first = range second
							 ifTrue: [ #= ]
							 ifFalse: [ #>= ]);
					jumpAheadTo: next if: false.
				range first = range second ifFalse: [
					self push: value.
					builder
						pushLiteral: range second;
						send: #<=;
						jumpAheadTo: next if: false ] ].
			aBlock value: range third.
			aBoolean ifTrue: [
				builder jumpAheadTarget: next.
				range first = range second ifFalse: [ builder jumpAheadTarget: next ] ] ].
		^ aBlock value: anInstruction blocks first ].
	half := ranges size // 2.
	upper := self newLabel.
	aBoolean ifTrue: [
		self push: value.
		builder
			pushLiteral: (ranges at: half + 1) first;
			send: #<;
			jumpAheadTo: upper if: false ].
	self switch: anInstruction over: (ranges first: half) emitting: aBoolean jump: aBlock.
	aBoolean ifTrue: [ builder jumpAheadTarget: upper ].
	self switch: anInstruction over: (ranges allButFirst: half) emitting: aBoolean jump: aBlock
]

{ #category : 'compiling' }
L2PFunctionCompiler >> tempNameOfSlot: anInteger [

	^ (SlotNames ifNil: [ SlotNames := Dictionary new ])
		  at: anInteger
		  ifAbsentPut: [ ('t' , anInteger printString) asSymbol ]
]

{ #category : 'emitting - helpers' }
L2PFunctionCompiler >> unsignedBinary: anInstruction send: aSelector [
	"An operation whose result depends on reading the operands as unsigned, and stays within
	the width: division, remainder."

	(self isPlainInteger: anInstruction type) ifFalse: [
		^ self unsupported: anInstruction opcode , ' on ' , anInstruction type printString ].
	self pushUnsigned: anInstruction operands first.
	self pushUnsigned: anInstruction operands second.
	builder send: aSelector.
	(self isWide: anInstruction type) ifTrue: [ self normalizeWide: anInstruction type ].
	self storeResultOf: anInstruction
]

{ #category : 'emitting - helpers' }
L2PFunctionCompiler >> unsignedWithOverflow: anInstruction send: aSelector [
	"The result is a pair: the wrapped sum or product, and whether the true one did not fit."

	| type |
	type := anInstruction operands first type.
	self pushUnsigned: anInstruction operands first.
	self pushUnsigned: anInstruction operands second.
	builder send: aSelector.
	self storeKeepingResultOf: anInstruction.
	self wrapTo: type.
	self pushTempOf: anInstruction.
	builder
		pushLiteral: type mask;
		send: #>;
		pushConsArray: 2.
	self storeResultOf: anInstruction
]

{ #category : 'reporting' }
L2PFunctionCompiler >> unsupported: aString [
	"Something that is not translated. Sent from an emitter, it is that instruction's refusal:
	see emit:."

	refusal := aString.
	linker noteUnsupported: aString in: function name
]

{ #category : 'compiling' }
L2PFunctionCompiler >> variableArgumentsTemp [
	"The extra argument of a variadic function: the address of its undeclared arguments."

	^ #variableArguments
]

{ #category : 'compiling' }
L2PFunctionCompiler >> withoutStackPlan [

	withoutStackPlan := true
]

{ #category : 'emitting - helpers' }
L2PFunctionCompiler >> wrapGrownTo: aType [
	"Wrap a value that is not negative but may have grown past the width: a sum or a product
	of narrow values."

	(self isWide: aType) ifTrue: [ ^ self normalizeWide: aType ].
	self wrapTo: aType
]

{ #category : 'emitting - helpers' }
L2PFunctionCompiler >> wrapSignedTo: aType [
	"Wrap a value that may be negative: a difference, a signed value."

	(self isWide: aType) ifTrue: [ ^ self normalizeWide: aType ].
	self wrapTo: aType
]

{ #category : 'emitting - helpers' }
L2PFunctionCompiler >> wrapTo: aType [
	"Keep the low bits of the value on the stack: the C wrap-around. For a narrow type the
	result is unsigned and the mask is a SmallInteger. A wide type is kept signed."

	(self isWide: aType) ifTrue: [ ^ self normalizeWide: aType ].
	builder
		pushLiteral: aType mask;
		send: #bitAnd:
]
