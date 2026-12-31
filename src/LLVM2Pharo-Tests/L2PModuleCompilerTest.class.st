"
I check what the module compiler does around the translated methods: the memory image, the function table, and the report it gives for code outside the scope.
"
Class {
	#name : 'L2PModuleCompilerTest',
	#superclass : 'TestCase',
	#category : 'LLVM2Pharo-Tests',
	#package : 'LLVM2Pharo-Tests'
}

{ #category : 'tests' }
L2PModuleCompilerTest >> testAFunctionThatCannotBeTranslatedCanBeLeftAsAStub [

	| compiler machine |
	compiler := L2PModuleCompiler new.
	compiler stubUnsupported: true.
	machine := (compiler compile: (L2PBitcodeReader readFile: (L2PFixtures bitcodeNamed: 'outside-scope'))) new.
	self assert: (compiler stubbedFunctions collect: [ :each | each name ]) asSet equals: #( 'scale' 'halve_twice' ) asSet.
	self assert: compiler unsupportedEntries isNotEmpty.
	self
		should: [ machine call: 'scale' withArguments: #( 1 2 ) ]
		raise: Error
		withExceptionDo: [ :error | self assert: (error messageText includesSubstring: 'scale was not translated') ]
]

{ #category : 'tests' }
L2PModuleCompilerTest >> testCodeOutsideTheScopeIsReportedByNameAndPlace [

	self
		should: [ L2PModuleCompiler compileFile: (L2PFixtures bitcodeNamed: 'outside-scope') ]
		raise: L2PUnsupported
		withExceptionDo: [ :error |
			self assert: (error entries collect: [ :each | each value ]) asSet equals: #( 'scale' 'halve_twice' ) asSet.
			self assert: (error counts inject: 0 into: [ :sum :each | sum + each value ]) equals: error entries size.
			self assert: (error counts detect: [ :each | each key = 'the instruction fdiv' ]) value equals: 2.
			self assert: (error messageText includesSubstring: 'halve_twice') ]
]

{ #category : 'tests' }
L2PModuleCompilerTest >> testEachMachineHasItsOwnMemory [

	| machineClass first second |
	machineClass := L2PReferenceTest machineClass.
	first := machineClass new.
	second := machineClass new.
	first memory uint8AtOffset: 70000 put: 7.
	self assert: (second memory uint8AtOffset: 70000) equals: 0.
	self assert: first stackPointer equals: first memory size
]

{ #category : 'tests' }
L2PModuleCompilerTest >> testFunctionPointersInDataAreFunctionNumbers [

	| machineClass machine tableAddress |
	machineClass := L2PReferenceTest machineClass.
	machine := machineClass new.
	tableAddress := 65536.
	self
		assert: ((0 to: 3) collect: [ :index |
				 machineClass functionSelectors at: (machine memory uint32AtOffset: tableAddress + (index * 4)) ]) asArray
		equals: #( #fn_op_add:_: #fn_op_sub:_: #fn_op_and_shift:_: #fn_op_min:_: )
]

{ #category : 'tests' }
L2PModuleCompilerTest >> testTheMachineClassCanHaveAHostSuperclass [

	| host machineClass |
	host := L2PMachine newAnonymousSubclass.
	machineClass := L2PModuleCompiler new
		                machineSuperclass: host;
		                compile: (L2PBitcodeReader readFile: (L2PFixtures bitcodeNamed: 'basics')).
	self assert: machineClass superclass identicalTo: host.
	self
		assert: (machineClass new call: 'mul64' withArguments: #( 3 5 ))
		equals: (L2PReferenceTest machineClass new call: 'mul64' withArguments: #( 3 5 ))
]

{ #category : 'tests' }
L2PModuleCompilerTest >> testTheStackPointerComesBackAfterACall [

	| machine |
	machine := L2PReferenceTest machineClass new.
	machine call: 'struct_ptr' withArguments: #( 1 2 3 ).
	self assert: machine stackPointer equals: machine memory size
]
