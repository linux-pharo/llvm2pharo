"
I am a constant computed from other constants, such as the sum of the address of a global and a number, or the distance between two globals. My value is only known once the globals have addresses, so the module compiler evaluates me.

opcode is #add or #sub.
"
Class {
	#name : 'L2PConstantExpression',
	#superclass : 'L2PValue',
	#instVars : [
		'opcode',
		'operands'
	],
	#category : 'LLVM2Pharo-IR',
	#package : 'LLVM2Pharo-IR'
}

{ #category : 'accessing' }
L2PConstantExpression >> opcode [

	^ opcode
]

{ #category : 'accessing' }
L2PConstantExpression >> opcode: aSymbol [

	opcode := aSymbol
]

{ #category : 'accessing' }
L2PConstantExpression >> operands [

	^ operands
]

{ #category : 'accessing' }
L2PConstantExpression >> operands: aCollection [

	operands := aCollection
]

{ #category : 'printing' }
L2PConstantExpression >> printOperandOn: aStream [

	aStream nextPutAll: opcode; nextPut: $(.
	operands do: [ :each | each printOperandOn: aStream ] separatedBy: [ aStream nextPutAll: ', ' ].
	aStream nextPut: $)
]
