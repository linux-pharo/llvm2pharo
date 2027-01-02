"
I compare translated methods with a reference run. The same C file is compiled to WebAssembly and run by node (scripts/build-fixtures.sh), which writes down the result of every exported function for 1,000 generated inputs. The floating-point program is compiled for the processor that runs the tests instead, whose NaNs are the ones to expect, and gets 10,000. I translate the bitcode of that C file and expect the same result for every one of those calls.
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

{ #category : 'accessing' }
L2PReferenceTest class >> defaultTimeLimit [
	"The first test of a program translates it, which for the larger ones takes longer than
	SUnit's ten seconds on a busy machine."

	^ 1 minute
]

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
L2PReferenceTest class >> placeableClassOf: aProgramName [
	"The program translated so that its variables can be placed (L2PModuleCompiler>>relativeData:),
	and laid out at 1 GiB, an address that the memories of these tests do not have."

	^ (machineClasses ifNil: [ machineClasses := Dictionary new ])
		  at: aProgramName , ', placeable'
		  ifAbsentPut: [
			  | compiler |
			  compiler := L2PModuleCompiler new.
			  compiler
				  relativeData: true;
				  firstDataAddress: 16r40000000.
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
L2PReferenceTest >> testAddressesFromABase [
	"A program that can be placed answers every call like the reference wherever its
	variables are. It is laid out at an address that no memory here has, so that a method or
	a word of the data that kept the address as laid out would read outside the memory and
	stop. Two machines of one class run in one memory, their variables in different places,
	and make every call in turn, in the order of the reference: they would disturb each
	other if they shared a variable."

	self timeLimit: 3 minutes.
	#( 'basics' 'control' ) do: [ :program |
		| machineClass first second |
		machineClass := self class placeableClassOf: program.
		self assert: machineClass canBePlaced.
		first := machineClass newAt: 16r10000.
		second := machineClass newIn: first memory at: 16r48000.
		(self class expectedCallsOf: program) do: [ :each |
			| arguments |
			arguments := each copyFrom: 2 to: each size - 1.
			self assert: (first call: each first withArguments: arguments) equals: each last.
			self assert: (second call: each first withArguments: arguments) equals: each last ] ]
]

{ #category : 'tests' }
L2PReferenceTest >> testAddressesInTheDataAreListed [
	"The words of the initial memory that hold addresses of variables are listed, and no
	others. control.c has nine of them (a pointer, four strings, two structs that point at
	each other, an address kept as a number, and another pointer), and the compiler adds
	a list of the three variables marked as used, which is laid out like any other. The
	table of function pointers is not among them: a function pointer is a number that does
	not move."

	| machineClass memory base |
	machineClass := self class placeableClassOf: 'control'.
	self assert: machineClass dataRelocations size equals: 9 + 3.
	self assert: machineClass dataRelocations equals: machineClass dataRelocations asSortedCollection asArray.
	memory := ByteArray new: 16r20000.
	base := machineClass placeDataIn: memory at: 16r8000.
	self assert: base equals: 16r8000 - machineClass dataAddress.
	machineClass dataRelocations do: [ :each |
		self assert: ((memory uint32AtOffset: base + each) between: 16r8000 and: 16r8000 + machineClass dataSize) ]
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
L2PReferenceTest >> testFloatingPoint [
	"Every instruction and intrinsic that computes with float and double answers, bit for bit,
	what the processor of the machine that runs the tests answers (tests/c/floating.c)."

	| machine calls different |
	self timeLimit: 10 minutes.
	machine := (self class machineClassOf: 'floating') new.
	calls := self class expectedCallsOf: 'floating'.
	self assert: calls size >= 10000.
	different := calls reject: [ :each |
		             (machine call: each first withArguments: (each copyFrom: 2 to: each size - 1)) = each last ].
	self
		assert: different isEmpty
		description: [
			different size printString , ' calls differ from the processor, in '
			, (different collect: [ :each | each first ]) asSet asSortedCollection asArray printString
			, '; the first: ' , different first printString ]
]

{ #category : 'tests' }
L2PReferenceTest >> testFloatsAreCarried [
	"Values of float and double are loaded, stored, passed, answered and written in constants
	as the integers their bits make, whatever they are: among the arguments are NaNs."

	#( 'pass_wide' 'pass_narrow' 'wide_entry' 'narrow_entry' 'through_a_list' ) do: [ :each |
		self assertSameAsReference: each in: 'carried' ]
]

{ #category : 'tests' }
L2PReferenceTest >> testFunctionPointers [

	self assertSameAsReference: 'func_ptr'
]

{ #category : 'tests' }
L2PReferenceTest >> testFunnelShiftsToTheRight [
	"Rotations to the right and a shift across two words: llvm.fshr on 32 and 64 bits."

	self assertSameAsReference: 'funnels' in: 'control'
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
L2PReferenceTest >> testManyConstants [
	"With its small integers as literals the method would have more than the JIT takes."

	| machineClass |
	self assertSameAsReference: 'many_constants' in: 'control'.
	machineClass := self class machineClassOf: 'control'.
	self
		assert: (machineClass >> (machineClass selectorOf: 'many_constants')) numLiterals
		<= L2PFunctionCompiler maxLiteralsOfTheJIT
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
L2PReferenceTest >> testMoreValuesThanOneArrayHolds [
	"Several temp vectors, and jumps further than 32767 bytes."

	self assertSameAsReference: 'thousand_values' in: 'control'
]

{ #category : 'tests' }
L2PReferenceTest >> testMultiply64 [

	self assertSameAsReference: 'mul64'
]

{ #category : 'tests' }
L2PReferenceTest >> testNarrowDistanceInATable [
	"The compiler's constant for it holds the address of the table with a minus sign and is
	8 bits wide. The placed program runs it in testAddressesFromABase."

	self assertSameAsReference: 'narrow_places' in: 'control'
]

{ #category : 'tests' }
L2PReferenceTest >> testOneHundredTwentyEightBitsAndReversedBits [

	self assertSameAsReference: 'rare' in: 'control'
]

{ #category : 'tests' }
L2PReferenceTest >> testPointersInTheData [

	self assertSameAsReference: 'pointers' in: 'control'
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
L2PReferenceTest >> testShiftsTheCompilerMovedInFrontOfTheirCondition [

	self assertSameAsReference: 'shift_or_zero' in: 'control'.
	self assertSameAsReference: 'wide_shift_or_zero' in: 'control'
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
L2PReferenceTest >> testMoreArgumentsThanAMethodTakes [

	self assertSameAsReference: 'eighteen_arguments' in: 'control'
]

{ #category : 'tests' }
L2PReferenceTest >> testSwitchOfManyCases [

	self assertSameAsReference: 'searched' in: 'control'
]

{ #category : 'tests' }
L2PReferenceTest >> testVariableArguments [

	self assertSameAsReference: 'variadic' in: 'control'
]

{ #category : 'tests' }
L2PReferenceTest >> testVariableArgumentsThroughPointer [

	self assertSameAsReference: 'variadic_pointer' in: 'control'
]

{ #category : 'tests' }
L2PReferenceTest >> testVariableLengthArrays [
	"Arrays whose length is known only when the function runs, two of them in a scope that
	gives its space back on every round of a loop (llvm.stacksave, llvm.stackrestore)."

	self assertSameAsReference: 'variable_arrays' in: 'control'
]
