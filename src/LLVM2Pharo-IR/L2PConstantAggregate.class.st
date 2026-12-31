"
I am a constant array or struct, as found in the initializer of a global. I hold my elements with their byte offsets from my start. A zero initializer is an aggregate without elements.
"
Class {
	#name : 'L2PConstantAggregate',
	#superclass : 'L2PValue',
	#instVars : [
		'elements'
	],
	#category : 'LLVM2Pharo-IR',
	#package : 'LLVM2Pharo-IR'
}

{ #category : 'accessing' }
L2PConstantAggregate >> elements [
	"Associations offset -> constant."

	^ elements ifNil: [ #(  ) ]
]

{ #category : 'accessing' }
L2PConstantAggregate >> elements: aCollection [

	elements := aCollection
]

{ #category : 'printing' }
L2PConstantAggregate >> printOperandOn: aStream [

	aStream nextPutAll: 'aggregate('; print: self elements size; nextPut: $)
]
