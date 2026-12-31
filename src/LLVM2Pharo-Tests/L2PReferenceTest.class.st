"
I compare translated methods with a reference run. The same C file is compiled to WebAssembly and run by node (scripts/build-fixtures.sh), which writes down the result of every exported function for 1,000 generated inputs. I translate the bitcode of that C file and expect the same result for every one of those calls.
"
Class {
	#name : 'L2PReferenceTest',
	#superclass : 'TestCase',
	#classInstVars : [
		'machineClasses',
		'expectedCalls'
	],
	#category : 'LLVM2Pharo-Tests',
	#package : 'LLVM2Pharo-Tests'
}

{ #category : 'fixtures' }
L2PReferenceTest class >> expectedCallsOf: aProgramName [

	^ (expectedCalls ifNil: [ expectedCalls := Dictionary new ])
		  at: aProgramName
		  ifAbsentPut: [ L2PFixtures expectedCallsNamed: aProgramName ]
]

{ #category : 'fixtures' }
L2PReferenceTest class >> machineClass [

	^ self machineClassOf: 'basics'
]

{ #category : 'fixtures' }
L2PReferenceTest class >> machineClassOf: aProgramName [
	"Translating a program once is enough for all tests of this class."

	^ (machineClasses ifNil: [ machineClasses := Dictionary new ])
		  at: aProgramName
		  ifAbsentPut: [
			  | compiler |
			  compiler := L2PModuleCompiler new.
			  (L2PFixtures layoutFileNamed: aProgramName) ifNotNil: [ :file | compiler layoutFile: file ].
			  compiler compile: (L2PBitcodeReader readFile: (L2PFixtures bitcodeNamed: aProgramName)) ]
]

{ #category : 'fixtures' }
L2PReferenceTest class >> reset [

	machineClasses := nil.
	expectedCalls := nil
]

{ #category : 'asserting' }
L2PReferenceTest >> assertSameAsReference: aFunctionName [

	self assertSameAsReference: aFunctionName in: 'basics'
]

{ #category : 'asserting' }
L2PReferenceTest >> assertSameAsReference: aFunctionName in: aProgramName [

	| machine calls mismatches |
	machine := (self class machineClassOf: aProgramName) new.
	calls := (self class expectedCallsOf: aProgramName) select: [ :each | each first = aFunctionName ].
	self assert: calls size >= 1000 description: 'Expected at least 1000 reference calls of ' , aFunctionName.
	mismatches := calls reject: [ :each |
		              (machine call: aFunctionName withArguments: (each copyFrom: 2 to: each size - 1)) = each last ].
	self
		assert: mismatches isEmpty
		description: [
			| first |
			first := mismatches first.
			mismatches size printString , ' of ' , calls size printString , ' calls of ' , aFunctionName
			, ' differ from the reference; first: arguments ' , (first copyFrom: 2 to: first size - 1) printString
			, ' expected ' , first last printString , ' got '
			, (machine call: aFunctionName withArguments: (first copyFrom: 2 to: first size - 1)) printString ]
]

{ #category : 'tests' }
L2PReferenceTest >> testAddressesRelativeToABase [
	"Every call of both programs answers what the reference answered when the methods form
	addresses from the machine's base: with the variables where they were laid out, and
	with them moved. The calls of one program are made in the order of the reference, on one
	machine."

	self timeLimit: 2 minutes.
	#( 'basics' 'control' ) do: [ :program |
		| compiler machineClass |
		compiler := L2PModuleCompiler new.
		compiler relativeData: true.
		(L2PFixtures layoutFileNamed: program) ifNotNil: [ :file | compiler layoutFile: file ].
		machineClass := compiler compile: (L2PBitcodeReader readFile: (L2PFixtures bitcodeNamed: program)).
		#( 0 65536 ) do: [ :base |
			| machine |
			machine := machineClass newAt: base.
			(self class expectedCallsOf: program) do: [ :each |
				self
					assert: (machine call: each first withArguments: (each copyFrom: 2 to: each size - 1))
					equals: each last ] ] ]
]

{ #category : 'tests' }
L2PReferenceTest >> testAtomicOperations [

	self assertSameAsReference: 'atomics' in: 'control'
]

{ #category : 'tests' }
L2PReferenceTest >> testBitTricksAndOverflowChecks [

	self assertSameAsReference: 'bits' in: 'control'
]

{ #category : 'tests' }
L2PReferenceTest >> testBytesInMemory [

	self assertSameAsReference: 'bytes' in: 'control'
]

{ #category : 'tests' }
L2PReferenceTest >> testFunctionPointers [

	self assertSameAsReference: 'func_ptr'
]

{ #category : 'tests' }
L2PReferenceTest >> testIndirectCallWithSixArguments [

	self assertSameAsReference: 'many_arguments' in: 'control'
]

{ #category : 'tests' }
L2PReferenceTest >> testLoop [

	self assertSameAsReference: 'mix_loop'
]

{ #category : 'tests' }
L2PReferenceTest >> testManyValuesAliveAtOnce [

	self assertSameAsReference: 'crowd' in: 'control'
]

{ #category : 'tests' }
L2PReferenceTest >> testMemmoveBitCountsAndCheckedArithmetic [

	self assertSameAsReference: 'moves' in: 'control'
]

{ #category : 'tests' }
L2PReferenceTest >> testMultiply64 [

	self assertSameAsReference: 'mul64'
]

{ #category : 'tests' }
L2PReferenceTest >> testOneHundredTwentyEightBitsAndReversedBits [

	self assertSameAsReference: 'rare' in: 'control'
]

{ #category : 'tests' }
L2PReferenceTest >> testSectionBetweenBoundarySymbols [

	self assertSameAsReference: 'sections' in: 'control'
]

{ #category : 'tests' }
L2PReferenceTest >> testShiftsByAVariableAmount [

	self assertSameAsReference: 'shifts' in: 'control'
]

{ #category : 'tests' }
L2PReferenceTest >> testSignedAndWide [

	self assertSameAsReference: 'wide' in: 'control'
]

{ #category : 'tests' }
L2PReferenceTest >> testStructPointer [

	self assertSameAsReference: 'struct_ptr'
]

{ #category : 'tests' }
L2PReferenceTest >> testSwitchAndSignedArithmetic [

	self assertSameAsReference: 'classify' in: 'control'
]

{ #category : 'tests' }
L2PReferenceTest >> testVariableArguments [

	self assertSameAsReference: 'variadic' in: 'control'
]
