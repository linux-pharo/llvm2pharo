"
I know where the test inputs are. They are built outside the image by scripts/build-fixtures.sh, which puts them under build/ in the checkout named by the environment variable LLVM2PHARO_ROOT.
"
Class {
	#name : 'L2PFixtures',
	#superclass : 'Object',
	#category : 'LLVM2Pharo-Tests',
	#package : 'LLVM2Pharo-Tests'
}

{ #category : 'accessing' }
L2PFixtures class >> bitcodeNamed: aName [

	^ (self buildDirectory / 'c' / (aName , '.bc')) fullName
]

{ #category : 'accessing' }
L2PFixtures class >> buildDirectory [

	^ self rootDirectory / 'build'
]

{ #category : 'accessing' }
L2PFixtures class >> expectedCallsNamed: aName [
	"The reference results written by tests/reference/make-expected.mjs: one Array per call,
	holding the function name, then the arguments and the result as unsigned integers."

	^ (self buildDirectory / 'c' / (aName , '.expected')) contents lines collect: [ :line |
		  | words |
		  words := line substrings.
		  { words first } , (words allButFirst collect: [ :each | each asInteger ]) ]
]

{ #category : 'accessing' }
L2PFixtures class >> layoutFileNamed: aName [
	"The layout rules that go with a test program, or nil when it has none."

	| file |
	file := self rootDirectory / 'tests' / 'c' / (aName , '.sections').
	^ file exists
		  ifTrue: [ file fullName ]
		  ifFalse: [ nil ]
]

{ #category : 'accessing' }
L2PFixtures class >> rootDirectory [

	^ (OSEnvironment current
		   at: 'LLVM2PHARO_ROOT'
		   ifAbsent: [ self error: 'Set LLVM2PHARO_ROOT to the llvm2pharo checkout (scripts/test.sh does it).' ])
		  asFileReference
]
