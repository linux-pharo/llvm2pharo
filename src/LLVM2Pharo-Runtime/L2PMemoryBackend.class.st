"
I let translated code write every 64-bit value in an image that has no FFI.

A translated program writes its memory with the accessors of ByteArray (uint32AtOffset:put:, int64AtOffset:put: and the others). Each is a VM primitive, and when the primitive refuses, the image asks the current FFI backend to do the work. The primitives for 64 bits refuse a value that is not a SmallInteger, that is, any value beyond 61 bits. In an image with the FFI, its backend then writes the value. A minimal image has only NullFFIBackend, which fails, so there a program could not write such a value at all.

I am a backend that does this one thing, reading and writing integers in an object's bytes, in Smalltalk. I say I am available with a priority between NullFFIBackend and the real backend: an image with the FFI keeps its own, an image without it finds me, also after it is saved and started again. Everything else a backend is asked for fails here as it does in NullFFIBackend.
"
Class {
	#name : 'L2PMemoryBackend',
	#superclass : 'FFIBackend',
	#category : 'LLVM2Pharo-Runtime',
	#package : 'LLVM2Pharo-Runtime'
}

{ #category : 'class initialization' }
L2PMemoryBackend class >> initialize [
	"Have the backend chosen again, now that I can be found."

	FFIBackend reset
]

{ #category : 'testing' }
L2PMemoryBackend class >> isAvailable [

	^ true
]

{ #category : 'accessing' }
L2PMemoryBackend class >> priority [
	"Above NullFFIBackend (0), below the backend of an image that has the FFI (10)."

	^ 1
]

{ #category : 'instance creation' }
L2PMemoryBackend >> allocate: byteSize [

	^ self primitiveFailed
]

{ #category : 'instance creation' }
L2PMemoryBackend >> free: anExternalAddress [

	^ self primitiveFailed
]

{ #category : 'accessing' }
L2PMemoryBackend >> integerOfObject: anObject at: byteOffset put: value size: nBytes signed: aBoolean [
	"Write value into nBytes bytes of anObject from the 1-based byteOffset on, low byte first,
	a negative value as its two's complement. Fail as the primitive does, before writing
	anything, when the bytes are not all inside the object or the value does not fit."

	| bits unsigned |
	(byteOffset isInteger and: [ byteOffset >= 1 and: [ byteOffset + nBytes - 1 <= anObject size ] ]) ifFalse: [
		^ self primitiveFailed ].
	value isInteger ifFalse: [ ^ self primitiveFailed ].
	bits := nBytes * 8.
	unsigned := aBoolean
		            ifTrue: [
			            (value between: (1 bitShift: bits - 1) negated and: (1 bitShift: bits - 1) - 1) ifFalse: [
				            ^ self primitiveFailed ].
			            value < 0
				            ifTrue: [ value + (1 bitShift: bits) ]
				            ifFalse: [ value ] ]
		            ifFalse: [
			            (value between: 0 and: (1 bitShift: bits) - 1) ifFalse: [ ^ self primitiveFailed ].
			            value ].
	1 to: nBytes do: [ :index | anObject byteAt: byteOffset + index - 1 put: (unsigned byteAt: index) ].
	^ value
]

{ #category : 'accessing' }
L2PMemoryBackend >> integerOfObject: anObject at: byteOffset size: nBytes signed: aBoolean [
	"The integer in nBytes bytes of anObject from the 1-based byteOffset on, low byte first."

	| unsigned |
	(byteOffset isInteger and: [ byteOffset >= 1 and: [ byteOffset + nBytes - 1 <= anObject size ] ]) ifFalse: [
		^ self primitiveFailed ].
	unsigned := 0.
	nBytes to: 1 by: -1 do: [ :index | unsigned := (unsigned bitShift: 8) + (anObject byteAt: byteOffset + index - 1) ].
	^ (aBoolean and: [ unsigned >= (1 bitShift: nBytes * 8 - 1) ])
		  ifTrue: [ unsigned - (1 bitShift: nBytes * 8) ]
		  ifFalse: [ unsigned ]
]

{ #category : 'instance creation' }
L2PMemoryBackend >> loadSymbol: moduleSymbol module: module [

	^ self error: 'This image has no FFI'
]

{ #category : 'callbacks' }
L2PMemoryBackend >> lookupCallbackByAddress: address [

	^ self error: 'This image has no FFI'
]

{ #category : 'accessing' }
L2PMemoryBackend >> on: anObject float32At: offset [

	^ self primitiveFailed
]

{ #category : 'accessing' }
L2PMemoryBackend >> on: anObject float32At: offset put: value [

	^ self primitiveFailed
]

{ #category : 'accessing' }
L2PMemoryBackend >> on: anObject float64At: offset [

	^ self primitiveFailed
]

{ #category : 'accessing' }
L2PMemoryBackend >> on: anObject float64At: offset put: value [

	^ self primitiveFailed
]
