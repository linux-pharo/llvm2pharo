"
I write the same bytecodes as Pharo's own generator, and take less time for a method with thousands of jumps.

To know how far a jump goes, my superclass adds up the sizes of all the sequences between the jump and its target, again for every jump and every time some jump became longer. I add up the sizes once each time I go through the jumps and take a difference for each. In the last pass no size changes, so the distances are right when I stop.
"
Class {
	#name : 'L2PBytecodeGenerator',
	#superclass : 'OCIRBytecodeGenerator',
	#instVars : [
		'starts'
	],
	#category : 'LLVM2Pharo-Compiler',
	#package : 'LLVM2Pharo-Compiler'
}

{ #category : 'private' }
L2PBytecodeGenerator >> from: fromSeqId goto: toSeqId [

	| from to |
	"While the sequences are still being written there is nothing to take a difference of."
	starts ifNil: [ ^ super from: fromSeqId goto: toSeqId ].
	from := seqOrder at: fromSeqId.
	to := seqOrder at: toSeqId ifAbsent: [ ^ self ].
	from + 1 = to ifTrue: [ ^ self ].
	from < to
		ifTrue: [ self jumpForward: (starts at: to) - (starts at: from + 1) ]
		ifFalse: [ self jumpBackward: (starts at: from) - (starts at: to) + bytes size ]
]

{ #category : 'private' }
L2PBytecodeGenerator >> placeSequences [
	"Where each sequence starts, in their order, and where the last one ends."

	| next |
	next := 0.
	starts := Array new: orderSeq size + 1.
	orderSeq doWithIndex: [ :sequence :index |
		starts at: index put: next.
		next := next + (seqBytes at: sequence) size ].
	starts at: orderSeq size + 1 put: next
]

{ #category : 'private' }
L2PBytecodeGenerator >> updateJumpOffsets [

	| changed |
	[
	self placeSequences.
	changed := false.
	orderSeq do: [ :each | (self updateJump: each) ifTrue: [ changed := true ] ].
	changed ] whileTrue
]
