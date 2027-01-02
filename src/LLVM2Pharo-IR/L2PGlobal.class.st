"
I am a global variable. As an operand I stand for my address. My initializer is a constant, or nil when I am only declared. When I am thread-local, every thread has a variable of its own, and my initializer is what each starts with.
"
Class {
	#name : 'L2PGlobal',
	#superclass : 'L2PValue',
	#instVars : [
		'valueType',
		'initializer',
		'alignment',
		'isConstant',
		'section',
		'isThreadLocal'
	],
	#category : 'LLVM2Pharo-IR',
	#package : 'LLVM2Pharo-IR'
}

{ #category : 'accessing' }
L2PGlobal >> alignment [

	^ alignment
]

{ #category : 'accessing' }
L2PGlobal >> alignment: anInteger [

	alignment := anInteger
]

{ #category : 'accessing' }
L2PGlobal >> initializer [

	^ initializer
]

{ #category : 'accessing' }
L2PGlobal >> initializer: aConstant [

	initializer := aConstant
]

{ #category : 'accessing' }
L2PGlobal >> isConstant [

	^ isConstant
]

{ #category : 'accessing' }
L2PGlobal >> isConstant: aBoolean [

	isConstant := aBoolean
]

{ #category : 'testing' }
L2PGlobal >> isDeclaration [

	^ initializer isNil
]

{ #category : 'testing' }
L2PGlobal >> isGlobal [

	^ true
]

{ #category : 'testing' }
L2PGlobal >> isThreadLocal [

	^ isThreadLocal == true
]

{ #category : 'accessing' }
L2PGlobal >> isThreadLocal: aBoolean [

	isThreadLocal := aBoolean
]

{ #category : 'printing' }
L2PGlobal >> printOperandOn: aStream [

	aStream nextPut: $@; nextPutAll: name
]

{ #category : 'accessing' }
L2PGlobal >> section [
	"The section my source asked for, or the conventional one for what I am: .rodata for a
	constant, .bss when I start as zeros, .data otherwise."

	(section notNil and: [ section isNotEmpty ]) ifTrue: [ ^ section ].
	isConstant ifTrue: [ ^ '.rodata' ].
	^ ((initializer isKindOf: L2PConstantAggregate) and: [ initializer elements isEmpty ])
		  ifTrue: [ '.bss' ]
		  ifFalse: [ '.data' ]
]

{ #category : 'accessing' }
L2PGlobal >> section: aStringOrNil [

	section := aStringOrNil
]

{ #category : 'accessing' }
L2PGlobal >> valueType [
	"The type of what I hold (my own type is always a pointer)."

	^ valueType
]

{ #category : 'accessing' }
L2PGlobal >> valueType: aType [

	valueType := aType
]
