"
I decide which method temporary holds each value of a function. A value needs a temporary only while it is alive, between the instruction that computes it and its last use, so values that are never alive together share one. A method has at most 63 temporaries; functions have many more values than that.

I compute liveness with the usual backward data flow over the basic blocks, reduce the life of each value to one interval of instruction positions (from the first position where it is alive to the last), and hand out slots by walking the intervals in order (linear scan). At the end I number the slots so that the ones the code names most often come first: their bytecodes are the shortest.

Two things are particular to how the function compiler emits code:
- A phi is written on the edges that enter its block, at the position of the predecessor's terminator, and its operands are read there. So the interval of a phi reaches back to those terminators.
- An instruction reads all its operands before it stores its result, so a result may take the slot of an operand that dies at that instruction. A few instructions store first (see storesBeforeItReads:) and do not get this benefit.

Arguments keep their own temporaries and are never shared.

	slots := L2PTempAllocator new allocate: aFunction layout: blocks plan: aStackPlan.
	slots slotOf: anInstruction.	""1, 2, 3, ...""
	slots slotCount
"
Class {
	#name : 'L2PTempAllocator',
	#superclass : 'Object',
	#instVars : [
		'function',
		'layout',
		'plan',
		'positions',
		'liveIn',
		'liveOut',
		'starts',
		'ends',
		'slots',
		'slotCount'
	],
	#category : 'LLVM2Pharo-Compiler',
	#package : 'LLVM2Pharo-Compiler'
}

{ #category : 'allocating' }
L2PTempAllocator >> addValuesReadBy: anInstruction to: aCollection [

	anInstruction valuesRead do: [ :each |
		(self needsSlot: each)
			ifTrue: [ aCollection add: each ]
			ifFalse: [ (plan isOnStack: each) ifTrue: [ self addValuesReadBy: each to: aCollection ] ] ]
]

{ #category : 'allocating' }
L2PTempAllocator >> allocate: aFunction layout: aCollectionOfBlocks plan: aStackPlan [
	"The layout is the order in which the blocks will be emitted. Positions follow it.
	Values that the plan keeps on the expression stack get no slot."

	plan := aStackPlan.
	function := aFunction.
	layout := aCollectionOfBlocks.
	self numberInstructions.
	self computeLiveness.
	self computeIntervals.
	self assignSlots.
	self numberSlotsByUse
]

{ #category : 'allocating' }
L2PTempAllocator >> assignSlots [
	"Linear scan: take the intervals by increasing start, and give each the lowest free slot."

	| active free |
	active := OrderedCollection new.
	free := SortedCollection new.
	slotCount := 0.
	(starts keys asArray sorted: [ :a :b |
		 (starts at: a) < (starts at: b) or: [ (starts at: a) = (starts at: b) and: [ (positions at: a) <= (positions at: b) ] ] ])
		do: [ :value |
			| start |
			start := starts at: value.
			(active select: [ :each |
				 (self storesBeforeItReads: value)
					 ifTrue: [ (ends at: each) < start ]
					 ifFalse: [ (ends at: each) <= start ] ]) do: [ :expired |
				active remove: expired.
				free add: (slots at: expired) ].
			slots at: value put: (free
					 ifEmpty: [ slotCount := slotCount + 1 ]
					 ifNotEmpty: [ free removeFirst ]).
			active add: value ]
]

{ #category : 'allocating' }
L2PTempAllocator >> computeIntervals [

	layout do: [ :block |
		| first last |
		first := positions at: block instructions first.
		last := positions at: block terminator.
		(liveIn at: block) do: [ :each | self extend: each to: first ].
		(liveOut at: block) do: [ :each | self extend: each to: last ].
		block instructions do: [ :instruction |
			| position |
			position := positions at: instruction.
			instruction hasResult ifTrue: [ self extend: instruction to: position ].
			instruction opcode == #phi
				ifTrue: [
					instruction blocks do: [ :predecessor |
						"A block that nothing reaches is not in the layout, but a phi can still name it."
						(positions includesKey: predecessor terminator) ifTrue: [
							self extend: instruction to: (positions at: predecessor terminator) ] ] ]
				ifFalse: [ (self valuesReadBy: instruction) do: [ :each | self extend: each to: position ] ] ] ]
]

{ #category : 'allocating' }
L2PTempAllocator >> computeLiveness [
	"liveOut(B) = the values read by the phis of B's successors on the edge from B, and liveIn of
	every successor. liveIn(B) = what B reads before computing it, and liveOut(B) less what B computes."

	| reads computes edgeReads changed |
	reads := IdentityDictionary new.
	computes := IdentityDictionary new.
	edgeReads := IdentityDictionary new.
	layout do: [ :block |
		reads at: block put: IdentitySet new.
		computes at: block put: IdentitySet new.
		edgeReads at: block put: IdentitySet new.
		liveIn at: block put: IdentitySet new.
		liveOut at: block put: IdentitySet new ].
	layout do: [ :block |
		block instructions do: [ :instruction |
			instruction opcode == #phi
				ifTrue: [
					instruction operands with: instruction blocks do: [ :value :predecessor |
						((self needsSlot: value) and: [ edgeReads includesKey: predecessor ]) ifTrue: [
							(edgeReads at: predecessor) add: value ] ] ]
				ifFalse: [
					(self valuesReadBy: instruction) do: [ :value |
						((computes at: block) includes: value) ifFalse: [ (reads at: block) add: value ] ] ].
			instruction hasResult ifTrue: [ (computes at: block) add: instruction ] ] ].
	changed := true.
	[ changed ] whileTrue: [
		changed := false.
		layout reverseDo: [ :block |
			| out in |
			out := (edgeReads at: block) copy.
			block successors do: [ :successor | out addAll: (liveIn at: successor) ].
			in := (reads at: block) copy.
			out do: [ :value | ((computes at: block) includes: value) ifFalse: [ in add: value ] ].
			(out size ~= (liveOut at: block) size or: [ in size ~= (liveIn at: block) size ]) ifTrue: [
				changed := true.
				liveOut at: block put: out.
				liveIn at: block put: in ] ] ]
]

{ #category : 'allocating' }
L2PTempAllocator >> extend: aValue to: aPosition [

	(self needsSlot: aValue) ifFalse: [ ^ self ].
	starts at: aValue put: ((starts at: aValue ifAbsent: [ aPosition ]) min: aPosition).
	ends at: aValue put: ((ends at: aValue ifAbsent: [ aPosition ]) max: aPosition)
]

{ #category : 'initialization' }
L2PTempAllocator >> initialize [

	super initialize.
	positions := IdentityDictionary new.
	liveIn := IdentityDictionary new.
	liveOut := IdentityDictionary new.
	starts := IdentityDictionary new.
	ends := IdentityDictionary new.
	slots := IdentityDictionary new
]

{ #category : 'testing' }
L2PTempAllocator >> needsSlot: aValue [
	"Only instruction results are given slots here; arguments have their own. A result that
	stays on the expression stack needs none."

	^ aValue isInstruction and: [ (plan isOnStack: aValue) not ]
]

{ #category : 'allocating' }
L2PTempAllocator >> numberInstructions [

	| position |
	position := 0.
	layout do: [ :block |
		block instructions do: [ :each | positions at: each put: (position := position + 1) ] ]
]

{ #category : 'accessing' }
L2PTempAllocator >> slotCount [
	"How many temporaries the instruction results need together."

	^ slotCount
]

{ #category : 'accessing' }
L2PTempAllocator >> slotOf: anInstruction [

	^ slots at: anInstruction
]

{ #category : 'testing' }
L2PTempAllocator >> storesBeforeItReads: anInstruction [
	"Most instructions read all their operands and then store their result, so the result
	may take the slot of an operand that dies there. These do not: a phi is written on the
	edges, and an atomic operation keeps what it read in its result while it still needs
	its operands to compute and write the new value."

	^ #( #phi #atomicrmw #cmpxchg ) includes: anInstruction opcode
]

{ #category : 'allocating' }
L2PTempAllocator >> numberSlotsByUse [
	"Give the slots that are named most often the lowest numbers. The bytecodes for the first
	temporaries of a method are one byte long, those for the others two, and those for what
	the function compiler puts into an Array three; and the JIT refuses a method by its
	bytes."

	| uses numbers named |
	named := OrderedCollection new.
	layout do: [ :block |
		block instructions do: [ :each |
			each opcode == #phi
				ifTrue: [
					"Written and read on every edge into the block."
					each operands do: [ :operand |
						named add: each.
						(self needsSlot: operand) ifTrue: [ named add: operand ] ] ]
				ifFalse: [
					(plan isOnStack: each) ifFalse: [
						each hasResult ifTrue: [ named add: each ].
						self addValuesReadBy: each to: named ] ] ] ].
	uses := Array new: slotCount withAll: 0.
	named do: [ :each | uses at: (slots at: each) put: (uses at: (slots at: each)) + 1 ].
	numbers := Array new: slotCount.
	((1 to: slotCount) asArray sorted: [ :a :b |
		 (uses at: a) > (uses at: b) or: [ (uses at: a) = (uses at: b) and: [ a <= b ] ] ])
		doWithIndex: [ :slot :number | numbers at: slot put: number ].
	slots keys do: [ :each | slots at: each put: (numbers at: (slots at: each)) ]
]

{ #category : 'allocating' }
L2PTempAllocator >> valuesReadBy: anInstruction [

	"A value kept on the stack is computed where it is used, so what it reads is read there:
	by its user. At its own place it reads nothing."

	| read |
	(plan isOnStack: anInstruction) ifTrue: [ ^ #(  ) ].
	read := OrderedCollection new.
	self addValuesReadBy: anInstruction to: read.
	^ read
]
