"
I am the encoder for a method that the usual one cannot write as it is: one with too many literals, or with a jump further than 32767 bytes.

Integers from -32768 to 32767 are pushed by the bytecode that holds the number (232, with an extension before it beyond one byte) and not from a literal.

A jump whose distance does not fit in 16 bits gets a second extension byte before it. The first of them is signed and the following ones are not, which is how the VM reads them.

The bytecode generator asks my class for the special literals, the objects that have a bytecode of their own; in me these integers are among them.
"
Class {
	#name : 'L2PLiteralSparingEncoder',
	#superclass : 'EncoderForSistaV1',
	#category : 'LLVM2Pharo-Compiler',
	#package : 'LLVM2Pharo-Compiler'
}

{ #category : 'special literals' }
L2PLiteralSparingEncoder class >> identityIncludes: anObject [
	"Asked of what specialLiterals answers. A list of all of them would be searched from its
	beginning for every literal."

	^ (super specialLiterals identityIncludes: anObject) or: [
		  anObject class == SmallInteger and: [ anObject between: -32768 and: 32767 ] ]
]

{ #category : 'special literals' }
L2PLiteralSparingEncoder class >> specialLiterals [

	^ self
]

{ #category : 'jumps' }
L2PLiteralSparingEncoder >> genJumpLong: distance [
	"A negative distance is a jump backwards, for which the bytecode generator has already
	taken off the size of a jump with one extension (backJumpBytecodeSize). With two
	extensions the jump is two bytes longer, and so that much further back."

	(distance between: -32768 and: 32767) ifTrue: [ ^ super genJumpLong: distance ].
	self genFarJump: 237 distance: (distance < 0 ifTrue: [ distance - 2 ] ifFalse: [ distance ])
]

{ #category : 'jumps' }
L2PLiteralSparingEncoder >> genBranchPopTrueLong: distance [

	(distance between: -32768 and: 32767) ifTrue: [ ^ super genBranchPopTrueLong: distance ].
	self genFarJump: 238 distance: distance
]

{ #category : 'jumps' }
L2PLiteralSparingEncoder >> genBranchPopFalseLong: distance [

	(distance between: -32768 and: 32767) ifTrue: [ ^ super genBranchPopFalseLong: distance ].
	self genFarJump: 239 distance: distance
]

{ #category : 'jumps' }
L2PLiteralSparingEncoder >> genFarJump: aBytecode distance: distance [
	"The distance is the byte after the bytecode plus 256 times what the extensions say,
	225 with the higher byte first."

	self genSignedSingleExtendB: (distance bitShift: -16).
	stream
		nextPut: 225;
		nextPut: ((distance bitShift: -8) bitAnd: 255);
		nextPut: aBytecode;
		nextPut: (distance bitAnd: 255)
]
