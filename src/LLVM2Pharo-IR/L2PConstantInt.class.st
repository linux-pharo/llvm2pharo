"
I am an integer constant, or a null pointer (value 0 with a pointer type). My value is kept unsigned: between 0 and 2^width - 1.
"
Class {
	#name : 'L2PConstantInt',
	#superclass : 'L2PValue',
	#instVars : [
		'value'
	],
	#category : 'LLVM2Pharo-IR',
	#package : 'LLVM2Pharo-IR'
}

{ #category : 'testing' }
L2PConstantInt >> isConstantInteger [

	^ true
]

{ #category : 'printing' }
L2PConstantInt >> printOperandOn: aStream [

	type isPointer ifTrue: [ ^ aStream nextPutAll: 'null' ].
	type isBoolean ifTrue: [ ^ aStream nextPutAll: (value = 1) printString ].
	aStream print: self signedValue
]

{ #category : 'accessing' }
L2PConstantInt >> signedValue [

	^ value >= (1 bitShift: type bits - 1)
		  ifTrue: [ value - (1 bitShift: type bits) ]
		  ifFalse: [ value ]
]

{ #category : 'accessing' }
L2PConstantInt >> value [

	^ value
]

{ #category : 'accessing' }
L2PConstantInt >> value: anInteger [

	value := anInteger
]
