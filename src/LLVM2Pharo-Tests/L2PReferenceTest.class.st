"
I compare translated methods with a reference run. The same C file is compiled to WebAssembly and run by node (scripts/build-fixtures.sh), which writes down the result of every exported function for 1,000 generated inputs. I translate the bitcode of that C file and expect the same result for every one of those calls.
"
Class {
	#name : 'L2PReferenceTest',
	#superclass : 'TestCase',
	#classInstVars : [
		'machineClass',
		'expectedCalls'
	],
	#category : 'LLVM2Pharo-Tests',
	#package : 'LLVM2Pharo-Tests'
}

{ #category : 'fixtures' }
L2PReferenceTest class >> expectedCalls [

	^ expectedCalls ifNil: [ expectedCalls := L2PFixtures expectedCallsNamed: 'basics' ]
]

{ #category : 'fixtures' }
L2PReferenceTest class >> machineClass [
	"Translating once is enough for all tests of this class."

	^ machineClass ifNil: [
		  machineClass := L2PModuleCompiler compileFile: (L2PFixtures bitcodeNamed: 'basics') ]
]

{ #category : 'fixtures' }
L2PReferenceTest class >> reset [

	machineClass := nil.
	expectedCalls := nil
]

{ #category : 'asserting' }
L2PReferenceTest >> assertSameAsReference: aFunctionName [

	| machine calls mismatches |
	machine := self class machineClass new.
	calls := self class expectedCalls select: [ :each | each first = aFunctionName ].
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
L2PReferenceTest >> testFunctionPointers [

	self assertSameAsReference: 'func_ptr'
]

{ #category : 'tests' }
L2PReferenceTest >> testLoop [

	self assertSameAsReference: 'mix_loop'
]

{ #category : 'tests' }
L2PReferenceTest >> testMultiply64 [

	self assertSameAsReference: 'mul64'
]

{ #category : 'tests' }
L2PReferenceTest >> testStructPointer [

	self assertSameAsReference: 'struct_ptr'
]
