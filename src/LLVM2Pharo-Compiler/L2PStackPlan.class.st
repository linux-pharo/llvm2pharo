"
I decide which values of a function need no temporary at all: a value that is used once, by an instruction of the same block, can be computed where it is used and stay on the expression stack. The function compiler then emits the value's code at the place of its use, and a comparison used by a branch ends up directly in front of the jump.

A value may stay on the stack when all of this holds:
- it is used exactly once, by an instruction of its own block that is not a phi;
- its own instruction only computes (it is in `pureOpcodes`): moving it changes nothing but where it runs;
- its user pushes it exactly once (`pushesOnce:into:`), so the code is not emitted twice;
- if it reads memory, nothing between it and the place where it will really run can write memory. That place is its root: the first user up the chain that is not itself on the stack;
- the chain from the root down to it is short (`maxDepth`), so the expression stack stays shallow.

One pass over each block, last instruction first: users come after the values they use, so the root of a user is known when the value is looked at.

	plan := L2PStackPlan new analyze: aFunction layout: blocks for: aFunctionCompiler.
	plan isOnStack: anInstruction
"
Class {
	#name : 'L2PStackPlan',
	#superclass : 'Object',
	#instVars : [
		'compiler',
		'useCounts',
		'onStack',
		'depths'
	],
	#category : 'LLVM2Pharo-Compiler',
	#package : 'LLVM2Pharo-Compiler'
}

{ #category : 'analyzing' }
L2PStackPlan >> analyze: aFunction layout: aCollectionOfBlocks for: aFunctionCompiler [

	compiler := aFunctionCompiler.
	aCollectionOfBlocks do: [ :block |
		block instructions do: [ :each |
			each valuesRead do: [ :value |
				value isInstruction ifTrue: [ useCounts at: value put: (useCounts at: value ifAbsent: [ 0 ]) + 1 ] ] ] ].
	aCollectionOfBlocks do: [ :block | self analyzeBlock: block ]
]

{ #category : 'analyzing' }
L2PStackPlan >> analyzeBlock: aBlock [

	| instructions writersBefore position user roots |
	instructions := aBlock instructions.
	"writersBefore at: n is how many of the first n - 1 instructions may write memory."
	writersBefore := Array new: instructions size + 1.
	writersBefore at: 1 put: 0.
	instructions doWithIndex: [ :each :index |
		writersBefore at: index + 1 put: (writersBefore at: index) + ((self pureOpcodes includes: each opcode)
				 ifTrue: [ 0 ]
				 ifFalse: [ 1 ]) ].
	position := IdentityDictionary new.
	instructions doWithIndex: [ :each :index | position at: each put: index ].
	"The single user of each value of this block that is used once, by an instruction of this block."
	user := IdentityDictionary new.
	instructions do: [ :each |
		each opcode == #phi ifFalse: [
			each valuesRead do: [ :value |
				((position includesKey: value) and: [ (useCounts at: value) = 1 ]) ifTrue: [ user at: value put: each ] ] ] ].
	roots := IdentityDictionary new.
	instructions reverseDo: [ :each |
		(user at: each ifAbsent: [ nil ]) ifNotNil: [ :itsUser |
			| root depth |
			root := roots at: itsUser ifAbsent: [ itsUser ].
			depth := (depths at: itsUser ifAbsent: [ 0 ]) + 1.
			((self pureOpcodes includes: each opcode) and: [
				 (each opcode ~~ #phi and: [ each hasResult ]) and: [
					 depth <= self maxDepth and: [
						 (compiler pushesOnce: each into: itsUser) and: [
							 each opcode ~~ #load or: [ (writersBefore at: (position at: root)) = (writersBefore at: (position at: each) + 1) ] ] ] ] ])
				ifTrue: [
					onStack add: each.
					roots at: each put: root.
					depths at: each put: depth ] ] ]
]

{ #category : 'initialization' }
L2PStackPlan >> initialize [

	super initialize.
	useCounts := IdentityDictionary new.
	onStack := IdentitySet new.
	depths := IdentityDictionary new
]

{ #category : 'testing' }
L2PStackPlan >> isOnStack: aValue [

	^ onStack includes: aValue
]

{ #category : 'accessing' }
L2PStackPlan >> maxDepth [
	"How many values may be nested inside one another on the stack."

	^ 4
]

{ #category : 'accessing' }
L2PStackPlan >> onStackCount [

	^ onStack size
]

{ #category : 'accessing' }
L2PStackPlan >> pureOpcodes [
	"Instructions that only compute a value from their operands and from memory: they write
	nothing, call nothing, and cannot fail. Everything else may write memory. (A phi is in
	the list because it writes no memory; it is assigned on the edges and never stays on the stack.)"

	^ #( #add #sub #mul #and #or #xor #shl #lshr #ashr #icmp #zext #sext #trunc #getelementptr #ptrtoint #inttoptr #select #load #phi #freeze )
]
