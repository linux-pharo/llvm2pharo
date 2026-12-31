"
I am an undef or poison value. Any bit pattern is a correct reading of me; the translator uses zero.
"
Class {
	#name : 'L2PUndef',
	#superclass : 'L2PValue',
	#category : 'LLVM2Pharo-IR',
	#package : 'LLVM2Pharo-IR'
}

{ #category : 'testing' }
L2PUndef >> isUndefined [

	^ true
]

{ #category : 'printing' }
L2PUndef >> printOperandOn: aStream [

	aStream nextPutAll: 'undef'
]
