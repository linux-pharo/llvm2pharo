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
L2PModuleCompilerTest >> testFunctionNumbersCanStartHigher [

	| machineClass machine |
	machineClass := L2PModuleCompiler new
		                firstFunctionNumber: 2;
		                compile: (L2PBitcodeReader readFile: (L2PFixtures bitcodeNamed: 'basics')).
	machine := machineClass new.
	self assert: (machineClass functionSelectors at: 1) isNil.
	self
		assert: (machine memory uint32AtOffset: 65536) - 1
		equals: (L2PReferenceTest machineClass new memory uint32AtOffset: 65536).
	self
		assert: (machineClass functionSelectors at: (machine memory uint32AtOffset: 65536))
		equals: #fn_op_add:_:.
	self
		assert: (machine call: 'func_ptr' withArguments: #( 12 5 6 ))
		equals: (L2PReferenceTest machineClass new call: 'func_ptr' withArguments: #( 12 5 6 ))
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
L2PModuleCompilerTest >> testGlobalsCanStartElsewhere [

	| module measure compiler machineClass machine |
	module := L2PBitcodeReader readFile: (L2PFixtures bitcodeNamed: 'basics').
	measure := L2PModuleCompiler new
		           firstDataAddress: 0;
		           yourself.
	measure layOut: module.
	self assert: measure dataEnd >= 16.
	self assert: measure dataAlignment >= 4.
	compiler := L2PModuleCompiler new
		            firstDataAddress: 16r20000;
		            yourself.
	machineClass := compiler compile: module.
	self assert: compiler dataEnd equals: 16r20000 + measure dataEnd.
	self assert: compiler dataAlignment equals: measure dataAlignment.
	self assert: machineClass initialMemoryAddress equals: 16r20000.
	self assert: machineClass initialMemory size equals: measure dataEnd.
	machine := machineClass new.
	self
		assert: (machineClass functionSelectors at: (machine memory uint32AtOffset: 16r20000))
		equals: #fn_op_add:_:.
	self
		assert: (machine call: 'func_ptr' withArguments: #( 12 5 6 ))
		equals: (L2PReferenceTest machineClass new call: 'func_ptr' withArguments: #( 12 5 6 ))
]

{ #category : 'tests' }
L2PModuleCompilerTest >> testTheClassKeepsOnlyTheBytesOfTheGlobals [

	| machineClass memory |
	machineClass := L2PReferenceTest machineClass.
	self assert: machineClass memorySize equals: 1024 * 1024.
	self assert: machineClass initialMemoryAddress equals: 65536.
	self assert: machineClass initialMemory size < 65536.
	memory := machineClass newMemory.
	self assert: memory size equals: 1024 * 1024.
	self assert: (memory copyFrom: 65537 to: 65536 + machineClass initialMemory size) equals: machineClass initialMemory.
	memory uint8AtOffset: 70000 put: 7.
	memory uint32AtOffset: 65536 put: 0.
	machineClass restore: memory.
	self assert: memory equals: machineClass newMemory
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
