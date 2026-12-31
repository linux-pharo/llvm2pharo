"
I am an LLVM module read into the image: globals and functions, in the order of the bitcode file. Nothing in me points back into libLLVM, so I stay valid after the library has disposed of its own copy.
"
Class {
	#name : 'L2PModule',
	#superclass : 'Object',
	#instVars : [
		'name',
		'targetTriple',
		'pointerBytes',
		'globals',
		'functions',
		'unsupportedEntries',
		'aliases'
	],
	#category : 'LLVM2Pharo-IR',
	#package : 'LLVM2Pharo-IR'
}

{ #category : 'accessing' }
L2PModule >> aliases [
	"Other names for my functions and globals: name -> the function or global."

	^ aliases
]

{ #category : 'accessing' }
L2PModule >> definedFunctions [

	^ functions reject: [ :each | each isDeclaration ]
]

{ #category : 'accessing' }
L2PModule >> functionNamed: aString [

	^ functions detect: [ :each | each name = aString ]
]

{ #category : 'accessing' }
L2PModule >> functions [

	^ functions
]

{ #category : 'accessing' }
L2PModule >> globalNamed: aString [

	^ globals detect: [ :each | each name = aString ]
]

{ #category : 'accessing' }
L2PModule >> globals [

	^ globals
]

{ #category : 'initialization' }
L2PModule >> initialize [

	super initialize.
	globals := OrderedCollection new.
	functions := OrderedCollection new.
	unsupportedEntries := OrderedCollection new.
	aliases := Dictionary new
]

{ #category : 'printing' }
L2PModule >> listing [
	"A readable dump of everything I hold, close to what llvm-dis prints."

	^ String streamContents: [ :stream | self printListingOn: stream ]
]

{ #category : 'accessing' }
L2PModule >> name [

	^ name
]

{ #category : 'accessing' }
L2PModule >> name: aString [

	name := aString
]

{ #category : 'accessing' }
L2PModule >> noteUnsupported: what in: where [

	unsupportedEntries add: what -> where
]

{ #category : 'statistics' }
L2PModule >> opcodeCounts [
	"How often each opcode occurs, as a Bag. Intrinsic calls are counted under the intrinsic's name."

	| counts |
	counts := Bag new.
	functions do: [ :function |
		function instructions do: [ :each |
			counts add: ((each opcode == #call and: [ each callee isFunction and: [ each callee isIntrinsic ] ])
					 ifTrue: [ each callee name ]
					 ifFalse: [ each opcode ]) ] ].
	^ counts
]

{ #category : 'accessing' }
L2PModule >> pointerBytes [

	^ pointerBytes
]

{ #category : 'accessing' }
L2PModule >> pointerBytes: anInteger [

	pointerBytes := anInteger
]

{ #category : 'printing' }
L2PModule >> printListingOn: aStream [

	aStream nextPutAll: 'target '; nextPutAll: targetTriple; cr.
	globals do: [ :each |
		each printOperandOn: aStream.
		aStream nextPutAll: ' : '; print: each valueType; cr ].
	functions do: [ :each | each printListingOn: aStream ]
]

{ #category : 'accessing' }
L2PModule >> targetTriple [

	^ targetTriple
]

{ #category : 'accessing' }
L2PModule >> targetTriple: aString [

	targetTriple := aString
]

{ #category : 'accessing' }
L2PModule >> unsupportedEntries [
	"What the reader met and could not represent: associations what -> where."

	^ unsupportedEntries
]
