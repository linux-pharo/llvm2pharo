"
I check the backend that writes integers into bytes without the FFI against the accessors of ByteArray, which in the image the tests run in are served by the VM and the real FFI.
"
Class {
	#name : 'L2PMemoryBackendTest',
	#superclass : 'TestCase',
	#category : 'LLVM2Pharo-Tests',
	#package : 'LLVM2Pharo-Tests'
}

{ #category : 'tests' }
L2PMemoryBackendTest >> testItIsChosenOnlyWhereThereIsNoFFI [

	self assert: L2PMemoryBackend isAvailable.
	self assert: L2PMemoryBackend priority > NullFFIBackend priority.
	self assert: (FFIBackend subclasses includes: L2PMemoryBackend).
	self deny: FFIBackend current class identicalTo: L2PMemoryBackend.
	self assert: FFIBackend current class priority > L2PMemoryBackend priority
]

{ #category : 'tests' }
L2PMemoryBackendTest >> testReadingGivesWhatTheAccessorsGive [

	| bytes backend |
	bytes := #[ 16r01 16r23 16r45 16r67 16r89 16rAB 16rCD 16rEF 16rFF 16rFF 16rFF 16rFF 16rFF 16rFF 16rFF 16r7F ].
	backend := L2PMemoryBackend new.
	#( 0 3 8 ) do: [ :offset |
		self assert: (backend integerOfObject: bytes at: offset + 1 size: 8 signed: true) equals: (bytes int64AtOffset: offset).
		self assert: (backend integerOfObject: bytes at: offset + 1 size: 8 signed: false) equals: (bytes uint64AtOffset: offset).
		self assert: (backend integerOfObject: bytes at: offset + 1 size: 4 signed: true) equals: (bytes int32AtOffset: offset).
		self assert: (backend integerOfObject: bytes at: offset + 1 size: 2 signed: false) equals: (bytes uint16AtOffset: offset) ].
	self should: [ backend integerOfObject: bytes at: 10 size: 8 signed: true ] raise: PrimitiveFailed
]

{ #category : 'tests' }
L2PMemoryBackendTest >> testWhatDoesNotFitIsRefusedAndNothingIsWritten [

	| bytes backend |
	bytes := ByteArray new: 16 withAll: 7.
	backend := L2PMemoryBackend new.
	{
		[ backend integerOfObject: bytes at: 1 put: (1 bitShift: 63) size: 8 signed: true ].
		[ backend integerOfObject: bytes at: 1 put: (1 bitShift: 63) negated - 1 size: 8 signed: true ].
		[ backend integerOfObject: bytes at: 1 put: (1 bitShift: 64) size: 8 signed: false ].
		[ backend integerOfObject: bytes at: 1 put: -1 size: 8 signed: false ].
		[ backend integerOfObject: bytes at: 10 put: (1 bitShift: 62) size: 8 signed: true ].
		[ backend integerOfObject: bytes at: 0 put: (1 bitShift: 62) size: 8 signed: true ].
		[ backend integerOfObject: bytes at: 1 put: 1.5 size: 8 signed: true ] } do: [ :each |
		self should: each raise: PrimitiveFailed.
		self assert: bytes equals: (ByteArray new: 16 withAll: 7) ]
]

{ #category : 'tests' }
L2PMemoryBackendTest >> testWritingGivesWhatTheAccessorsGive [
	"Values beyond the SmallInteger range are the ones the VM's own primitives refuse."

	| backend |
	backend := L2PMemoryBackend new.
	{
		0.
		1.
		-1.
		16r0123456789ABCDEF.
		(1 bitShift: 60).
		(1 bitShift: 60) negated - 1.
		(1 bitShift: 62) + 12345.
		(1 bitShift: 63) - 1.
		(1 bitShift: 63) negated.
		(1 bitShift: 62) negated - 7 } do: [ :value |
		| own reference |
		own := ByteArray new: 24 withAll: 16rEE.
		reference := own copy.
		self assert: (backend integerOfObject: own at: 6 put: value size: 8 signed: true) equals: value.
		reference int64AtOffset: 5 put: value.
		self assert: own equals: reference ].
	{
		0.
		(1 bitShift: 63).
		(1 bitShift: 64) - 1.
		16rFEDCBA9876543210 } do: [ :value |
		| own reference |
		own := ByteArray new: 24 withAll: 16rEE.
		reference := own copy.
		backend integerOfObject: own at: 6 put: value size: 8 signed: false.
		reference uint64AtOffset: 5 put: value.
		self assert: own equals: reference ].
	#( 0 1 -1 16r7FFFFFFF -2147483648 ) do: [ :value |
		| own reference |
		own := ByteArray new: 24 withAll: 16rEE.
		reference := own copy.
		backend integerOfObject: own at: 3 put: value size: 4 signed: true.
		reference int32AtOffset: 2 put: value.
		self assert: own equals: reference ]
]
