"
I am anything an instruction can take as an operand: a constant, an argument, a global, a function, a basic block or the result of another instruction.
"
Class {
	#name : 'L2PValue',
	#superclass : 'Object',
	#instVars : [
		'type',
		'name'
	],
	#category : 'LLVM2Pharo-IR',
	#package : 'LLVM2Pharo-IR'
}

{ #category : 'testing' }
L2PValue >> isBlock [

	^ false
]

{ #category : 'testing' }
L2PValue >> isConstantInteger [

	^ false
]

{ #category : 'testing' }
L2PValue >> isFunction [

	^ false
]

{ #category : 'testing' }
L2PValue >> isGlobal [

	^ false
]

{ #category : 'testing' }
L2PValue >> isInlineAssembly [

	^ false
]

{ #category : 'testing' }
L2PValue >> isInstruction [

	^ false
]

{ #category : 'testing' }
L2PValue >> isUndefined [

	^ false
]

{ #category : 'accessing' }
L2PValue >> name [

	^ name
]

{ #category : 'accessing' }
L2PValue >> name: aString [

	name := aString
]

{ #category : 'printing' }
L2PValue >> printOn: aStream [

	self printOperandOn: aStream
]

{ #category : 'printing' }
L2PValue >> printOperandOn: aStream [
	"Print me the way I appear as an operand in a listing."

	aStream nextPut: $%; nextPutAll: name asString
]

{ #category : 'accessing' }
L2PValue >> type [

	^ type
]

{ #category : 'accessing' }
L2PValue >> type: aType [

	type := aType
]
