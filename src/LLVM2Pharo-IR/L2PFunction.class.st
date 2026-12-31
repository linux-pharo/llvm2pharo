"
I am a function: parameters and basic blocks. As an operand I stand for my address (a function pointer). Without blocks I am only declared; the body lives elsewhere (another module, an LLVM intrinsic, or the host).
"
Class {
	#name : 'L2PFunction',
	#superclass : 'L2PValue',
	#instVars : [
		'returnType',
		'parameters',
		'blocks',
		'isVariadic'
	],
	#category : 'LLVM2Pharo-IR',
	#package : 'LLVM2Pharo-IR'
}

{ #category : 'accessing' }
L2PFunction >> blocks [

	^ blocks
]

{ #category : 'initialization' }
L2PFunction >> initialize [

	super initialize.
	parameters := OrderedCollection new.
	blocks := OrderedCollection new
]

{ #category : 'accessing' }
L2PFunction >> instructions [

	^ blocks flatCollect: [ :each | each instructions ]
]

{ #category : 'testing' }
L2PFunction >> isDeclaration [

	^ blocks isEmpty
]

{ #category : 'testing' }
L2PFunction >> isFunction [

	^ true
]

{ #category : 'testing' }
L2PFunction >> isIntrinsic [

	^ name beginsWith: 'llvm.'
]

{ #category : 'testing' }
L2PFunction >> isVariadic [
	"Whether I take more arguments than I declare, as printf does."

	^ isVariadic == true
]

{ #category : 'accessing' }
L2PFunction >> isVariadic: aBoolean [

	isVariadic := aBoolean
]

{ #category : 'accessing' }
L2PFunction >> parameters [

	^ parameters
]

{ #category : 'printing' }
L2PFunction >> printListingOn: aStream [

	aStream
		nextPutAll: (self isDeclaration ifTrue: [ 'declare ' ] ifFalse: [ 'define ' ]);
		print: returnType;
		nextPutAll: ' @';
		nextPutAll: name;
		nextPut: $(.
	parameters
		do: [ :each |
			aStream print: each type; space.
			each printOperandOn: aStream ]
		separatedBy: [ aStream nextPutAll: ', ' ].
	aStream nextPut: $); cr.
	blocks do: [ :each | each printListingOn: aStream ]
]

{ #category : 'printing' }
L2PFunction >> printOperandOn: aStream [

	aStream nextPut: $@; nextPutAll: name
]

{ #category : 'accessing' }
L2PFunction >> returnType [

	^ returnType
]

{ #category : 'accessing' }
L2PFunction >> returnType: aType [

	returnType := aType
]

{ #category : 'accessing' }
L2PFunction >> reversePostorder [
	"My blocks in an order where every block comes after a block that branches to it, except
	for the back edges of loops: the entry first, and a loop's body right after its head.
	Blocks that cannot be reached from the entry are left out."

	| visited finished visit |
	visited := IdentitySet new.
	finished := OrderedCollection new.
	visit := nil.
	visit := [ :block |
	         (visited includes: block) ifFalse: [
		         visited add: block.
		         block successors do: [ :each | visit value: each ].
		         finished add: block ] ].
	blocks ifNotEmpty: [ visit value: blocks first ].
	^ finished reversed
]
