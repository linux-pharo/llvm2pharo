"
I am signalled when the input uses something this tool does not handle. The tool covers what the Linux kernel needs and stops on the rest, naming what it met and where, instead of guessing.
"
Class {
	#name : 'L2PUnsupported',
	#superclass : 'Error',
	#category : 'LLVM2Pharo-IR',
	#package : 'LLVM2Pharo-IR'
}

{ #category : 'signalling' }
L2PUnsupported class >> signal: what in: where [

	^ self new signal: what , ' is not supported (in ' , where , ')'
]
