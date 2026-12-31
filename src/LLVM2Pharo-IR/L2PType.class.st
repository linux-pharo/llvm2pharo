"
I am an LLVM type, reduced to what the translator needs: my kind, my width in bits when I am an integer, and my size and alignment in bytes as the module's data layout defines them.

kind is one of #void #integer #pointer #struct #array #function #label #metadata, the name of a floating-point type (#half #float #double #x86_fp80 #fp128 #ppc_fp128), or #other. Nothing is computed with the floating-point types and with #other; they are named so that what is refused can be said, and sized so that variables of them have their place.
"
Class {
	#name : 'L2PType',
	#superclass : 'Object',
	#instVars : [
		'kind',
		'bits',
		'byteSize',
		'alignment'
	],
	#category : 'LLVM2Pharo-IR',
	#package : 'LLVM2Pharo-IR'
}

{ #category : 'instance creation' }
L2PType class >> kind: aSymbol bits: anInteger [

	^ self new setKind: aSymbol bits: anInteger
]

{ #category : 'accessing' }
L2PType >> alignment [

	^ alignment
]

{ #category : 'accessing' }
L2PType >> alignment: anInteger [

	alignment := anInteger
]

{ #category : 'accessing' }
L2PType >> bits [
	"Width in bits of an integer or a pointer; nil for other kinds."

	^ bits
]

{ #category : 'accessing' }
L2PType >> byteSize [

	^ byteSize
]

{ #category : 'accessing' }
L2PType >> byteSize: anInteger [

	byteSize := anInteger
]

{ #category : 'testing' }
L2PType >> isBoolean [

	^ kind == #integer and: [ bits = 1 ]
]

{ #category : 'testing' }
L2PType >> isInteger [

	^ kind == #integer
]

{ #category : 'testing' }
L2PType >> isPointer [

	^ kind == #pointer
]

{ #category : 'testing' }
L2PType >> isVoid [

	^ kind == #void
]

{ #category : 'accessing' }
L2PType >> kind [

	^ kind
]

{ #category : 'accessing' }
L2PType >> mask [
	"All ones over my width."

	^ (1 bitShift: bits) - 1
]

{ #category : 'printing' }
L2PType >> printOn: aStream [

	kind == #integer ifTrue: [ ^ aStream nextPut: $i; print: bits ].
	kind == #pointer ifTrue: [ ^ aStream nextPutAll: 'ptr' ].
	aStream nextPutAll: kind.
	(kind == #struct or: [ kind == #array ]) ifTrue: [
		aStream nextPut: $[; print: byteSize; nextPut: $] ]
]

{ #category : 'initialization' }
L2PType >> setKind: aSymbol bits: anInteger [

	kind := aSymbol.
	bits := anInteger
]
