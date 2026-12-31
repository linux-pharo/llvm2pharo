"
I turn one L2PFunction into a CompiledMethod (Sista V1 bytecode), using OCIRBuilder.

How a function maps to a method:
- Every argument and every instruction result is a method temporary.
- An integer of N bits is kept unsigned, between 0 and 2^N - 1. Arithmetic wraps with bitAnd:. Signed operations first move the value into signed range. An i1 is a Boolean.
- A pointer is an integer: an offset into the machine's memory (a ByteArray, instance variable 1). load and store are the ByteArray's uintNAtOffset: primitives.
- A basic block is a label, a branch is a jump. Sista V1 has conditional jumps forwards only, so a conditional branch is a conditional jump over an unconditional one.
- A phi is assigned on the edges: before jumping into a block, the values for its phis are pushed and then stored, so that they are read before any of them is overwritten.
- A call is a send to self. An indirect call looks the selector up in the function table (instance variable 3) and uses perform:.
- An alloca takes space from the C stack in memory (stack pointer, instance variable 2). The stack pointer is saved on entry and put back before every return.

I implement the instructions that the code this project targets really contains, and nothing ahead of need. For anything else I tell the module compiler what I met and go on, so that it can report every case at once; the method I answer is then not installed.
"
Class {
	#name : 'L2PFunctionCompiler',
	#superclass : 'Object',
	#instVars : [
		'linker',
		'function',
		'builder',
		'temps',
		'labelCount',
		'pendingAheadJumps',
		'backJumpCounts',
		'usesStack'
	],
	#category : 'LLVM2Pharo-Compiler',
	#package : 'LLVM2Pharo-Compiler'
}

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

{ #category : 'compiling' }
L2PFunctionCompiler >> compile: aFunction for: aModuleCompiler [

	function := aFunction.
	linker := aModuleCompiler.
	builder := OCIRBuilder new.
	builder numArgs: function parameters size.
	self declareTemps.
	self countBackJumps.
	usesStack ifTrue: [
		builder
			pushInstVar: 2;
			storeTemp: self savedStackPointerTemp;
			popTop ].
	function blocks do: [ :each | self emitBlock: each ].
	^ builder ir compiledMethod
]

{ #category : 'compiling' }
L2PFunctionCompiler >> countBackJumps [
	"OCIRBuilder wants a backward jump target announced once for every jump that will come back to it."

	function blocks do: [ :block |
		block successors do: [ :successor |
			successor index <= block index ifTrue: [
				backJumpCounts at: successor put: (backJumpCounts at: successor ifAbsent: [ 0 ]) + 1 ] ] ]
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
	"Arguments must come first. Then one temporary per instruction result."

	function parameters do: [ :each | self declareTempFor: each ].
	usesStack := function instructions anySatisfy: [ :each | each opcode == #alloca ].
	usesStack ifTrue: [ builder addTemp: self savedStackPointerTemp ].
	function instructions do: [ :each | each hasResult ifTrue: [ self declareTempFor: each ] ].
	temps size + 1 > self maxTemps ifTrue: [
		self unsupported: 'a function with more than ' , self maxTemps printString , ' values' ]
]

{ #category : 'emitting' }
L2PFunctionCompiler >> emit: anInstruction [

	| selector |
	selector := ('emit' , anInstruction opcode capitalized , ':') asSymbol.
	(self respondsTo: selector) ifFalse: [ ^ self unsupported: 'the instruction ' , anInstruction opcode ].
	self perform: selector with: anInstruction
]

{ #category : 'emitting - arithmetic' }
L2PFunctionCompiler >> emitAdd: anInstruction [

	self binary: anInstruction send: #+ wrap: #wrapGrownTo:
]

{ #category : 'emitting - memory' }
L2PFunctionCompiler >> emitAlloca: anInstruction [
	"Take the space from the C stack, 16 bytes aligned as the wasm32 ABI keeps it."

	| count |
	count := anInstruction operands first.
	(count isConstantInteger and: [ anInstruction accessType byteSize notNil ]) ifFalse: [
		^ self unsupported: 'an alloca of variable size' ].
	builder
		pushInstVar: 2;
		pushLiteral: anInstruction accessType byteSize * count value;
		send: #-;
		pushLiteral: -16;
		send: #bitAnd:;
		storeInstVar: 2.
	self storeResultOf: anInstruction
]

{ #category : 'emitting - arithmetic' }
L2PFunctionCompiler >> emitAnd: anInstruction [

	self binary: anInstruction send: #bitAnd: wrap: nil
]

{ #category : 'emitting - arithmetic' }
L2PFunctionCompiler >> emitAshr: anInstruction [

	| amount |
	amount := anInstruction operands second.
	((self isPlainInteger: anInstruction type) and: [ amount isConstantInteger ]) ifFalse: [
		^ self unsupported: 'ashr by a variable amount or on ' , anInstruction type printString ].
	self pushSigned: anInstruction operands first.
	builder
		pushLiteral: amount value negated;
		send: #bitShift:.
	self wrapSignedTo: anInstruction type.
	self storeResultOf: anInstruction
]

{ #category : 'emitting' }
L2PFunctionCompiler >> emitBlock: aBlock [

	(pendingAheadJumps removeKey: aBlock ifAbsent: [ 0 ]) timesRepeat: [
		builder jumpAheadTarget: (self labelOf: aBlock) ].
	(backJumpCounts at: aBlock ifAbsent: [ 0 ]) timesRepeat: [
		builder jumpBackTarget: (self labelOf: aBlock) ].
	aBlock instructions do: [ :each | self emit: each ]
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

{ #category : 'emitting - control' }
L2PFunctionCompiler >> emitCall: anInstruction [

	| callee |
	callee := anInstruction callee.
	(callee isFunction and: [ callee isIntrinsic ]) ifTrue: [ ^ self emitIntrinsic: anInstruction ].
	builder pushReceiver.
	callee isFunction
		ifTrue: [
			anInstruction operands do: [ :each | self push: each ].
			builder send: (linker selectorOf: callee) ]
		ifFalse: [
			anInstruction operands size > 4 ifTrue: [
				^ self unsupported: 'an indirect call with more than 4 arguments' ].
			builder pushInstVar: 3.
			self push: callee.
			builder send: #at:.
			anInstruction operands do: [ :each | self push: each ].
			builder send: (#( #perform: #perform:with: #perform:with:with: #perform:with:with:with: #perform:with:with:with:with: )
					 at: anInstruction operands size + 1) ].
	anInstruction hasResult
		ifTrue: [ self storeResultOf: anInstruction ]
		ifFalse: [ builder popTop ]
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
	(anInstruction constantOffset < 0 or: [ anInstruction scaledIndices notEmpty ]) ifTrue: [
		self wrapTo: anInstruction type ].
	self storeResultOf: anInstruction
]

{ #category : 'emitting - arithmetic' }
L2PFunctionCompiler >> emitIcmp: anInstruction [

	anInstruction predicate == #eq ifFalse: [
		^ self unsupported: 'icmp ' , anInstruction predicate ].
	anInstruction operands first type isBoolean ifTrue: [ ^ self unsupported: 'icmp on i1' ].
	self push: anInstruction operands first.
	self push: anInstruction operands second.
	builder send: #=.
	self storeResultOf: anInstruction
]

{ #category : 'emitting - control' }
L2PFunctionCompiler >> emitIntrinsic: anInstruction [

	| name |
	name := anInstruction callee name.
	(name beginsWith: 'llvm.lifetime.') ifTrue: [ ^ self ].
	(name beginsWith: 'llvm.smin.') ifTrue: [ ^ self emitSignedMinimum: anInstruction ].
	self unsupported: 'the intrinsic ' , name
]

{ #category : 'emitting - memory' }
L2PFunctionCompiler >> emitLoad: anInstruction [

	| selector |
	selector := self selectorToRead: anInstruction accessType.
	selector ifNil: [ ^ self unsupported: 'a load of ' , anInstruction accessType printString ].
	builder pushInstVar: 1.
	self push: anInstruction operands first.
	builder send: selector.
	self storeResultOf: anInstruction
]

{ #category : 'emitting - arithmetic' }
L2PFunctionCompiler >> emitLshr: anInstruction [

	| amount |
	amount := anInstruction operands second.
	((self isPlainInteger: anInstruction type) and: [ amount isConstantInteger ]) ifFalse: [
		^ self unsupported: 'lshr by a variable amount or on ' , anInstruction type printString ].
	self push: anInstruction operands first.
	builder
		pushLiteral: amount value negated;
		send: #bitShift:.
	self storeResultOf: anInstruction
]

{ #category : 'emitting - arithmetic' }
L2PFunctionCompiler >> emitMul: anInstruction [

	self binary: anInstruction send: #* wrap: #wrapGrownTo:
]

{ #category : 'emitting - arithmetic' }
L2PFunctionCompiler >> emitOr: anInstruction [

	self binary: anInstruction send: #bitOr: wrap: nil
]

{ #category : 'emitting - control' }
L2PFunctionCompiler >> emitPhi: anInstruction [
	"Nothing here: phis are assigned on the edges that enter the block (see jumpFrom:to:)."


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

	(self isPlainInteger: anInstruction operands first type) ifFalse: [
		^ self unsupported: 'sext from ' , anInstruction operands first type printString ].
	self pushSigned: anInstruction operands first.
	self wrapSignedTo: anInstruction type.
	self storeResultOf: anInstruction
]

{ #category : 'emitting - arithmetic' }
L2PFunctionCompiler >> emitShl: anInstruction [
	"Drop the bits that would leave the width before shifting, so the result never grows past it."

	| amount type |
	amount := anInstruction operands second.
	type := anInstruction type.
	((self isPlainInteger: type) and: [ amount isConstantInteger ]) ifFalse: [
		^ self unsupported: 'shl by a variable amount or on ' , type printString ].
	self push: anInstruction operands first.
	builder
		pushLiteral: (type mask bitShift: amount value negated);
		send: #bitAnd:;
		pushLiteral: amount value;
		send: #bitShift:.
	self storeResultOf: anInstruction
]

{ #category : 'emitting - arithmetic' }
L2PFunctionCompiler >> emitSignedMinimum: anInstruction [
	"Adding half the range turns signed order into unsigned order; adding it again turns it back."

	| type |
	type := anInstruction type.
	anInstruction operands do: [ :each |
		self push: each.
		builder
			pushLiteral: (self halfOf: type);
			send: #+.
		self wrapTo: type ].
	builder
		send: #min:;
		pushLiteral: (self halfOf: type);
		send: #+.
	self wrapTo: type.
	self storeResultOf: anInstruction
]

{ #category : 'emitting - memory' }
L2PFunctionCompiler >> emitStore: anInstruction [

	| selector |
	selector := self selectorToRead: anInstruction accessType.
	selector ifNil: [ ^ self unsupported: 'a store of ' , anInstruction accessType printString ].
	builder pushInstVar: 1.
	self push: anInstruction operands second.
	self push: anInstruction operands first.
	builder
		send: (selector , 'put:') asSymbol;
		popTop
]

{ #category : 'emitting - arithmetic' }
L2PFunctionCompiler >> emitSub: anInstruction [

	self binary: anInstruction send: #- wrap: #wrapSignedTo:
]

{ #category : 'emitting - arithmetic' }
L2PFunctionCompiler >> emitTrunc: anInstruction [

	(self isPlainInteger: anInstruction type) ifFalse: [
		^ self unsupported: 'trunc to ' , anInstruction type printString ].
	self push: anInstruction operands first.
	self wrapTo: anInstruction type.
	self storeResultOf: anInstruction
]

{ #category : 'emitting - arithmetic' }
L2PFunctionCompiler >> emitUdiv: anInstruction [

	self binary: anInstruction send: #// wrap: nil
]

{ #category : 'emitting - arithmetic' }
L2PFunctionCompiler >> emitXor: anInstruction [

	self binary: anInstruction send: #bitXor: wrap: nil
]

{ #category : 'emitting - arithmetic' }
L2PFunctionCompiler >> emitZext: anInstruction [
	"An unsigned value already is its own zero extension."

	(self isPlainInteger: anInstruction operands first type) ifFalse: [
		^ self unsupported: 'zext from ' , anInstruction operands first type printString ].
	self push: anInstruction operands first.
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
	labelCount := 0
]

{ #category : 'testing' }
L2PFunctionCompiler >> isPlainInteger: aType [
	"An integer this compiler computes with: not an i1 (kept as a Boolean), at most 64 bits."

	^ aType isInteger and: [ aType isBoolean not and: [ aType bits <= 64 ] ]
]

{ #category : 'emitting - control' }
L2PFunctionCompiler >> jumpFrom: aBlock to: aTarget [

	self phiCopiesFrom: aBlock to: aTarget.
	aTarget index <= aBlock index
		ifTrue: [ builder jumpBackTo: (self labelOf: aTarget) ]
		ifFalse: [
			pendingAheadJumps at: aTarget put: (pendingAheadJumps at: aTarget ifAbsent: [ 0 ]) + 1.
			builder jumpAheadTo: (self labelOf: aTarget) ]
]

{ #category : 'emitting - control' }
L2PFunctionCompiler >> labelOf: aBlock [

	^ ('block' , aBlock index printString) asSymbol
]

{ #category : 'compiling' }
L2PFunctionCompiler >> maxTemps [
	"The method header has 6 bits for the number of temporaries."

	^ 63
]

{ #category : 'emitting - control' }
L2PFunctionCompiler >> newLabel [

	labelCount := labelCount + 1.
	^ ('label' , labelCount printString) asSymbol
]

{ #category : 'emitting - control' }
L2PFunctionCompiler >> phiCopiesFrom: aBlock to: aTarget [
	"Push every incoming value first, then store them, last pushed first. A phi may read another
	phi of the same block, and must see the value from before this edge."

	| copies |
	copies := OrderedCollection new.
	aTarget phis do: [ :phi |
		| value |
		value := phi operands at: (phi blocks indexOf: aBlock).
		value isUndefined ifFalse: [ copies add: phi -> value ] ].
	copies do: [ :each | self push: each value ].
	copies reverseDo: [ :each | self storeResultOf: each key ]
]

{ #category : 'emitting - helpers' }
L2PFunctionCompiler >> push: aValue [

	(temps includesKey: aValue) ifTrue: [ ^ builder pushTemp: (temps at: aValue) ].
	aValue isConstantInteger ifTrue: [
		^ builder pushLiteral: (aValue type isBoolean
				   ifTrue: [ aValue value = 1 ]
				   ifFalse: [ aValue value ]) ].
	aValue isUndefined ifTrue: [
		^ builder pushLiteral: (aValue type isBoolean
				   ifTrue: [ false ]
				   ifFalse: [ 0 ]) ].
	builder pushLiteral: (linker addressOf: aValue)
]

{ #category : 'emitting - helpers' }
L2PFunctionCompiler >> pushSigned: aValue [
	"Push the value as a signed Smalltalk integer: ((v + half) wrapped) - half."

	| type |
	type := aValue type.
	self push: aValue.
	builder
		pushLiteral: (self halfOf: type);
		send: #+.
	self wrapTo: type.
	builder
		pushLiteral: (self halfOf: type);
		send: #-
]

{ #category : 'compiling' }
L2PFunctionCompiler >> savedStackPointerTemp [

	^ #savedStackPointer
]

{ #category : 'emitting - helpers' }
L2PFunctionCompiler >> selectorToRead: aType [

	(aType isPointer or: [ self isPlainInteger: aType ]) ifFalse: [ ^ nil ].
	^ (Dictionary newFromPairs: #( 8 #uint8AtOffset: 16 #uint16AtOffset: 32 #uint32AtOffset: 64 #uint64AtOffset: ))
		  at: aType bits
		  ifAbsent: [ nil ]
]

{ #category : 'emitting - helpers' }
L2PFunctionCompiler >> storeResultOf: anInstruction [

	builder
		storeTemp: (temps at: anInstruction);
		popTop
]

{ #category : 'reporting' }
L2PFunctionCompiler >> unsupported: aString [

	linker noteUnsupported: aString in: function name
]

{ #category : 'emitting - helpers' }
L2PFunctionCompiler >> wrapGrownTo: aType [
	"Wrap a value that is not negative but may have grown past the width: a sum or a product.
	Up to 60 bits the mask is a SmallInteger and bitAnd: is fast. A wider mask is a large
	integer, and bitAnd: with it is slow even for a small receiver, so first check whether the
	value is still a SmallInteger: then it is below 2^60 and needs no wrapping."

	| done |
	aType mask isLarge ifFalse: [ ^ self wrapTo: aType ].
	done := self newLabel.
	builder
		pushDup;
		pushLiteral: SmallInteger maxVal;
		send: #<=;
		jumpAheadTo: done if: true.
	self wrapTo: aType.
	builder jumpAheadTarget: done
]

{ #category : 'emitting - helpers' }
L2PFunctionCompiler >> wrapSignedTo: aType [
	"Wrap a value that fits the width but may be negative: a difference, a signed value.
	For a wide type, only a negative value needs the slow large-integer bitAnd:."

	| done |
	aType mask isLarge ifFalse: [ ^ self wrapTo: aType ].
	done := self newLabel.
	builder
		pushDup;
		pushLiteral: 0;
		send: #<;
		jumpAheadTo: done if: false.
	self wrapTo: aType.
	builder jumpAheadTarget: done
]

{ #category : 'emitting - helpers' }
L2PFunctionCompiler >> wrapTo: aType [
	"Keep the low bits of the value on the stack: the C wrap-around."

	builder
		pushLiteral: aType mask;
		send: #bitAnd:
]
