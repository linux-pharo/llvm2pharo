"
I am the address of a global plus a constant byte offset: what a constant getelementptr expression comes down to.
"
Class {
	#name : 'L2PConstantOffset',
	#superclass : 'L2PValue',
	#instVars : [
		'base',
		'offset'
	],
	#category : 'LLVM2Pharo-IR',
	#package : 'LLVM2Pharo-IR'
}

{ #category : 'accessing' }
L2PConstantOffset >> base [

	^ base
]

{ #category : 'accessing' }
L2PConstantOffset >> base: aGlobal [

	base := aGlobal
]

{ #category : 'accessing' }
L2PConstantOffset >> offset [

	^ offset
]

{ #category : 'accessing' }
L2PConstantOffset >> offset: anInteger [

	offset := anInteger
]

{ #category : 'printing' }
L2PConstantOffset >> printOperandOn: aStream [

	base printOperandOn: aStream.
	aStream nextPut: $+; print: offset
]
