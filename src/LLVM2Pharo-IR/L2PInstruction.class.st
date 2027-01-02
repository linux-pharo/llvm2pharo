"
I am one LLVM instruction. My opcode is a symbol (#add, #icmp, #br, #call, #getelementptr and so on, the names LLVM prints). As an operand I stand for my result.

What my operands hold depends on my opcode:
- ret: the value, or nothing.
- br: the condition, or nothing; `blocks` holds the target, or the true target then the false target.
- switch: the value, then one constant per case; `blocks` holds the default target, then one target per case.
- phi: one value per incoming edge; `blocks` holds the matching predecessor blocks.
- call: the arguments; `callee` is the called function or, for an indirect call, the value holding its address. When the called function is variadic, `fixedArgumentCount` says how many of the arguments are declared ones.
- icmp: the two values; `predicate` is #eq #ne #ugt #uge #ult #ule #sgt #sge #slt #sle.
- fcmp: the two values; `predicate` is #false #oeq #ogt #oge #olt #ole #one #ord #uno #ueq #ugt #uge #ult #ule #une #true, in the order of their numbers in LLVM.
- load: the address. store: the value, then the address. `accessType` is the type read or written.
- alloca: the element count; `accessType` is the element type.
- getelementptr: the base address, then the indices. The reader has already turned the indices into bytes: `constantOffset` plus, for each pair in `scaledIndices`, value * scale.
- extractvalue: the aggregate; `indices` holds the member numbers, starting at 0.
- atomicrmw: the address, then the value; `predicate` is the operation (#xchg #add #sub #and #nand #or #xor #max #min #umax #umin). cmpxchg: the address, the expected value, the new value. For both, `accessType` is the type in memory.
- everything else: the operands in LLVM's order.
"
Class {
	#name : 'L2PInstruction',
	#superclass : 'L2PValue',
	#instVars : [
		'block',
		'opcode',
		'operands',
		'blocks',
		'predicate',
		'callee',
		'accessType',
		'constantOffset',
		'scaledIndices',
		'indices',
		'fixedArgumentCount'
	],
	#category : 'LLVM2Pharo-IR',
	#package : 'LLVM2Pharo-IR'
}

{ #category : 'accessing' }
L2PInstruction >> accessType [

	^ accessType
]

{ #category : 'accessing' }
L2PInstruction >> accessType: aType [

	accessType := aType
]

{ #category : 'accessing' }
L2PInstruction >> block [

	^ block
]

{ #category : 'accessing' }
L2PInstruction >> block: aBlock [

	block := aBlock
]

{ #category : 'accessing' }
L2PInstruction >> blocks [

	^ blocks ifNil: [ #(  ) ]
]

{ #category : 'accessing' }
L2PInstruction >> blocks: aCollection [

	blocks := aCollection
]

{ #category : 'accessing' }
L2PInstruction >> callee [

	^ callee
]

{ #category : 'accessing' }
L2PInstruction >> callee: aValue [

	callee := aValue
]

{ #category : 'accessing' }
L2PInstruction >> constantOffset [

	^ constantOffset
]

{ #category : 'accessing' }
L2PInstruction >> constantOffset: anInteger [

	constantOffset := anInteger
]

{ #category : 'accessing' }
L2PInstruction >> fixedArgumentCount [
	"For a call of a variadic function: how many arguments are declared parameters. Otherwise nil."

	^ fixedArgumentCount
]

{ #category : 'accessing' }
L2PInstruction >> fixedArgumentCount: anInteger [

	fixedArgumentCount := anInteger
]

{ #category : 'testing' }
L2PInstruction >> hasResult [

	^ type isVoid not
]

{ #category : 'accessing' }
L2PInstruction >> indices [

	^ indices
]

{ #category : 'accessing' }
L2PInstruction >> indices: anArray [

	indices := anArray
]

{ #category : 'testing' }
L2PInstruction >> isInstruction [

	^ true
]

{ #category : 'testing' }
L2PInstruction >> isTerminator [

	^ #( #ret #br #switch #unreachable #indirectbr ) includes: opcode
]

{ #category : 'accessing' }
L2PInstruction >> opcode [

	^ opcode
]

{ #category : 'accessing' }
L2PInstruction >> opcode: aSymbol [

	opcode := aSymbol
]

{ #category : 'accessing' }
L2PInstruction >> operands [

	^ operands ifNil: [ #(  ) ]
]

{ #category : 'accessing' }
L2PInstruction >> operands: aCollection [

	operands := aCollection
]

{ #category : 'accessing' }
L2PInstruction >> predicate [

	^ predicate
]

{ #category : 'accessing' }
L2PInstruction >> predicate: aSymbol [

	predicate := aSymbol
]

{ #category : 'printing' }
L2PInstruction >> printListingOn: aStream [

	self hasResult ifTrue: [
		self printOperandOn: aStream.
		aStream nextPutAll: ' = ' ].
	aStream nextPutAll: opcode.
	predicate ifNotNil: [ aStream space; nextPutAll: predicate ].
	self hasResult ifTrue: [ aStream space; print: type ].
	accessType ifNotNil: [ aStream nextPutAll: ' of '; print: accessType ].
	callee ifNotNil: [
		aStream space.
		callee printOperandOn: aStream ].
	self operands do: [ :each |
		aStream space.
		each printOperandOn: aStream ].
	constantOffset ifNotNil: [
		aStream nextPutAll: ' +'; print: constantOffset.
		scaledIndices do: [ :each |
			aStream nextPutAll: ' +'.
			each key printOperandOn: aStream.
			aStream nextPut: $*; print: each value ] ].
	self blocks do: [ :each | aStream nextPutAll: ' ->'; nextPutAll: each name ]
]

{ #category : 'accessing' }
L2PInstruction >> scaledIndices [
	"Associations value -> scale in bytes."

	^ scaledIndices ifNil: [ #(  ) ]
]

{ #category : 'accessing' }
L2PInstruction >> scaledIndices: aCollection [

	scaledIndices := aCollection
]

{ #category : 'accessing' }
L2PInstruction >> successors [

	^ opcode == #phi
		  ifTrue: [ #(  ) ]
		  ifFalse: [ self blocks ]
]

{ #category : 'accessing' }
L2PInstruction >> valuesRead [
	"Every value I need when I run: my operands, the address I call through, and the indices
	of a getelementptr."

	| read |
	read := OrderedCollection withAll: self operands.
	callee ifNotNil: [ read add: callee ].
	self scaledIndices do: [ :each | read add: each key ].
	^ read
]
