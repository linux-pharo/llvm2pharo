"
I am inline assembly used as the target of a call. I only carry the assembler text: the translator accepts the empty text, which C code uses to hide a value from the optimizer, and refuses everything else.
"
Class {
	#name : 'L2PInlineAssembly',
	#superclass : 'L2PValue',
	#instVars : [
		'template'
	],
	#category : 'LLVM2Pharo-IR',
	#package : 'LLVM2Pharo-IR'
}

{ #category : 'testing' }
L2PInlineAssembly >> isInlineAssembly [

	^ true
]

{ #category : 'printing' }
L2PInlineAssembly >> printOperandOn: aStream [

	aStream nextPutAll: 'asm '; print: template
]

{ #category : 'accessing' }
L2PInlineAssembly >> template [

	^ template
]

{ #category : 'accessing' }
L2PInlineAssembly >> template: aString [

	template := aString
]
