"
I am the encoder for a method that would have too many literals. Integers from -32768 to 32767 are pushed by the bytecode that holds the number (232, with an extension before it beyond one byte) and not from a literal.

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
