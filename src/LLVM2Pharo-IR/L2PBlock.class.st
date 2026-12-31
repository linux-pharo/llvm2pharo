"
I am a basic block: a list of instructions that ends with a terminator (ret, br, switch, unreachable).
"
Class {
	#name : 'L2PBlock',
	#superclass : 'L2PValue',
	#instVars : [
		'function',
		'index',
		'instructions'
	],
	#category : 'LLVM2Pharo-IR',
	#package : 'LLVM2Pharo-IR'
}

{ #category : 'accessing' }
L2PBlock >> function [

	^ function
]

{ #category : 'accessing' }
L2PBlock >> function: aFunction [

	function := aFunction
]

{ #category : 'accessing' }
L2PBlock >> index [
	"My position in my function, starting at 1."

	^ index
]

{ #category : 'accessing' }
L2PBlock >> index: anInteger [

	index := anInteger
]

{ #category : 'initialization' }
L2PBlock >> initialize [

	super initialize.
	instructions := OrderedCollection new
]

{ #category : 'accessing' }
L2PBlock >> instructions [

	^ instructions
]

{ #category : 'testing' }
L2PBlock >> isBlock [

	^ true
]

{ #category : 'accessing' }
L2PBlock >> phis [

	^ instructions select: [ :each | each opcode == #phi ]
]

{ #category : 'printing' }
L2PBlock >> printListingOn: aStream [

	aStream nextPutAll: name; nextPut: $:; cr.
	instructions do: [ :each |
		aStream nextPutAll: '  '.
		each printListingOn: aStream.
		aStream cr ]
]

{ #category : 'accessing' }
L2PBlock >> successors [

	^ instructions last successors
]

{ #category : 'accessing' }
L2PBlock >> terminator [

	^ instructions last
]
