"
I am a parameter of a function.
"
Class {
	#name : 'L2PArgument',
	#superclass : 'L2PValue',
	#instVars : [
		'index'
	],
	#category : 'LLVM2Pharo-IR',
	#package : 'LLVM2Pharo-IR'
}

{ #category : 'accessing' }
L2PArgument >> index [
	"My position in the parameter list, starting at 1."

	^ index
]

{ #category : 'accessing' }
L2PArgument >> index: anInteger [

	index := anInteger
]
