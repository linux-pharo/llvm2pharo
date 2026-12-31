"
I check that the reader turns the bitcode of tests/c/basics.c into the module the translator expects. I look at properties that hold for any recent clang, not at exact instruction lists.
"
Class {
	#name : 'L2PBitcodeReaderTest',
	#superclass : 'TestCase',
	#instVars : [
		'module'
	],
	#category : 'LLVM2Pharo-Tests',
	#package : 'LLVM2Pharo-Tests'
}

{ #category : 'running' }
L2PBitcodeReaderTest >> setUp [

	super setUp.
	module := L2PBitcodeReader readFile: (L2PFixtures bitcodeNamed: 'basics')
]

{ #category : 'tests' }
L2PBitcodeReaderTest >> testAllocaKnowsTheSizeOfTheStruct [

	| alloca |
	alloca := (module functionNamed: 'struct_ptr') instructions detect: [ :each | each opcode == #alloca ].
	self assert: alloca accessType byteSize equals: 16.
	self assert: alloca operands first value equals: 1
]

{ #category : 'tests' }
L2PBitcodeReaderTest >> testArgumentsAndResultHaveIntegerWidths [

	| function |
	function := module functionNamed: 'mul64'.
	self assert: (function parameters collect: [ :each | each type bits ]) asArray equals: #( 64 64 ).
	self assert: function returnType bits equals: 64.
	self assert: (module functionNamed: 'mix_loop') returnType bits equals: 32
]

{ #category : 'tests' }
L2PBitcodeReaderTest >> testBitcodeCanBeReadFromBytes [

	| fromBytes |
	fromBytes := L2PBitcodeReader readBytes: (L2PFixtures bitcodeNamed: 'basics') asFileReference binaryReadStream upToEnd.
	self assert: fromBytes listing equals: module listing.
	self should: [ L2PBitcodeReader readBytes: #[ 1 2 3 4 ] ] raise: L2PReadError
]

{ #category : 'tests' }
L2PBitcodeReaderTest >> testEveryBlockEndsWithATerminator [

	module definedFunctions do: [ :function |
		function blocks do: [ :block |
			self assert: block terminator isTerminator.
			self assert: (block instructions allButLast noneSatisfy: [ :each | each isTerminator ]) ] ]
]

{ #category : 'tests' }
L2PBitcodeReaderTest >> testFunctionPointerTableInitializer [

	| table |
	table := module globalNamed: 'op_table'.
	self assert: table valueType byteSize equals: 16.
	self assert: (table initializer elements collect: [ :each | each key ]) asArray equals: #( 0 4 8 12 ).
	self assert: (table initializer elements collect: [ :each | each value name ]) asArray equals: #( 'op_add' 'op_sub' 'op_and_shift' 'op_min' )
]

{ #category : 'tests' }
L2PBitcodeReaderTest >> testGetelementptrIsReducedToBytes [

	| geps |
	geps := (module functionNamed: 'account_apply') instructions select: [ :each | each opcode == #getelementptr ].
	self assert: (geps collect: [ :each | each constantOffset ]) asSet equals: #( 2 4 8 ) asSet.
	geps := (module functionNamed: 'func_ptr') instructions select: [ :each | each opcode == #getelementptr ].
	self assert: geps isNotEmpty.
	geps do: [ :each |
		self assert: each operands first equals: (module globalNamed: 'op_table').
		self assert: each scaledIndices first value equals: 4 ]
]

{ #category : 'tests' }
L2PBitcodeReaderTest >> testIndirectCallHasAValueAsCallee [

	| calls |
	calls := (module functionNamed: 'apply') instructions select: [ :each | each opcode == #call ].
	self assert: calls size equals: 2.
	calls do: [ :each |
		self deny: each callee isFunction.
		self assert: each operands size equals: 2 ]
]

{ #category : 'tests' }
L2PBitcodeReaderTest >> testListingNamesEveryFunction [

	| listing |
	listing := module listing.
	module functions do: [ :each | self assert: (listing includesSubstring: '@' , each name) ]
]

{ #category : 'tests' }
L2PBitcodeReaderTest >> testLoopHasPhisAndABackEdge [

	| function |
	function := module functionNamed: 'mix_loop'.
	self assert: (function blocks anySatisfy: [ :block | block phis isNotEmpty ]).
	self assert: (function blocks anySatisfy: [ :block |
			 block successors anySatisfy: [ :successor | successor index <= block index ] ]).
	function blocks do: [ :block |
		block phis do: [ :phi | self assert: phi operands size equals: phi blocks size ] ]
]

{ #category : 'tests' }
L2PBitcodeReaderTest >> testMissingFileIsReported [

	self
		should: [ L2PBitcodeReader readFile: (L2PFixtures bitcodeNamed: 'no-such-file') ]
		raise: L2PReadError
]

{ #category : 'tests' }
L2PBitcodeReaderTest >> testNotBitcodeIsReportedWithTheReaderVersion [

	| source |
	source := (L2PFixtures rootDirectory / 'tests' / 'c' / 'basics.c') fullName.
	self
		should: [ L2PBitcodeReader readFile: source ]
		raise: L2PReadError
		withExceptionDo: [ :error |
			self assert: (error messageText includesSubstring: L2PLibLLVM uniqueInstance version).
			self assert: (error messageText includesSubstring: 'LLVM2PHARO_LIBLLVM') ]
]

{ #category : 'tests' }
L2PBitcodeReaderTest >> testOpcodeCountsCoverTheModule [

	| counts |
	counts := module opcodeCounts.
	self assert: counts size equals: (module functions inject: 0 into: [ :sum :each | sum + each instructions size ]).
	self assert: (counts occurrencesOf: #ret) equals: module definedFunctions size
]

{ #category : 'tests' }
L2PBitcodeReaderTest >> testTargetIsThe32BitTripleWeBorrow [

	self assert: (module targetTriple beginsWith: 'wasm32').
	self assert: module pointerBytes equals: 4
]
