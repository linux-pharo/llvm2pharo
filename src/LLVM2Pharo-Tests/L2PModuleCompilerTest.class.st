"
I check what the module compiler does around the translated methods: the memory image, the function table, and the report it gives for code outside the scope.
"
Class {
	#name : 'L2PModuleCompilerTest',
	#superclass : 'TestCase',
	#category : 'LLVM2Pharo-Tests',
	#package : 'LLVM2Pharo-Tests'
}

{ #category : 'helpers' }
L2PModuleCompilerTest >> methodAnswering: anInteger named: aSelector [

	| builder method |
	builder := OCIRBuilder new.
	builder numArgs: 0.
	"A send, so that the method is not one of those that only answer a constant."
	builder
		pushLiteral: anInteger - 1;
		pushLiteral: 1;
		send: #+;
		returnTop.
	method := builder ir compiledMethod.
	method selector: aSelector.
	^ method
]

{ #category : 'tests' }
L2PModuleCompilerTest >> testAFunctionStopsAtTheInstructionThatCannotBeTranslated [

	| compiler machine stopsWith |
	compiler := L2PModuleCompiler new.
	compiler stubUnsupported: true.
	machine := (compiler compile: (L2PBitcodeReader readFile: (L2PFixtures bitcodeNamed: 'partly'))) new.
	stopsWith := [ :text :block |
	             self
		             should: block
		             raise: Error
		             withExceptionDo: [ :error | self assert: (error messageText includesSubstring: text) ] ].
	self
		assert: (compiler partlyTranslatedFunctions collect: [ :each | each name ]) asSet
		equals: #( 'twice_or_half' 'is_negative' 'seven_or_sign' 'sum_then_jump' 'count_down' ) asSet.
	self
		assert: (compiler reasonsFor: (compiler partlyTranslatedFunctions detect: [ :each | each name = 'twice_or_half' ]))
		equals: #( 'a load of fp128' 'fdiv on fp128' 'fptosi from fp128 to i32' 'sitofp from i32 to fp128' ).
	"The paths without such an instruction work, also once the JIT has compiled the methods,
	which it does with the stops in them."
	20 timesRepeat: [
		self assert: (machine call: 'twice_or_half' withArguments: #( 21 0 )) equals: 42.
		self assert: (machine call: 'seven_or_sign' withArguments: #( 64 1 )) equals: 7.
		self assert: (machine call: 'sum_then_jump' withArguments: #( 10 0 )) equals: 385.
		self assert: (machine call: 'count_down' withArguments: #( 5 1 )) equals: 15 ].
	"The others stop at the first one they get to: an instruction on its own, one that is the
	argument of a call, and two that end a block, the second inside a loop."
	stopsWith
		value: 'twice_or_half got to what was not translated: sitofp from i32'
		value: [ machine call: 'twice_or_half' withArguments: #( 21 1 ) ].
	stopsWith
		value: 'seven_or_sign got to what was not translated: a load of'
		value: [ machine call: 'seven_or_sign' withArguments: #( 64 0 ) ].
	stopsWith
		value: 'sum_then_jump got to what was not translated: the instruction indirectbr'
		value: [ machine call: 'sum_then_jump' withArguments: #( 2 0 ) ].
	stopsWith
		value: 'count_down got to what was not translated: the instruction indirectbr'
		value: [ machine call: 'count_down' withArguments: #( 5 0 ) ]
]

{ #category : 'tests' }
L2PModuleCompilerTest >> testAFunctionThatCannotBeTranslatedAsAWholeIsLeftAsAStub [

	| compiler machine |
	compiler := L2PModuleCompiler new.
	compiler stubUnsupported: true.
	machine := (compiler compile: (L2PBitcodeReader readFile: (L2PFixtures bitcodeNamed: 'partly'))) new.
	self assert: (compiler stubbedFunctions collect: [ :each | each name ]) asArray equals: #( 'crowd' 'forty' ).
	self assert: ((compiler reasonsFor: compiler stubbedFunctions first) first beginsWith: 'a function with more than').
	self assert: (compiler reasonsFor: compiler stubbedFunctions second) equals: #( 'a function with 40 arguments' ).
	self
		should: [ machine call: 'crowd' withArguments: #(  ) ]
		raise: Error
		withExceptionDo: [ :error | self assert: (error messageText includesSubstring: 'crowd was not translated: a function with more than') ]
]

{ #category : 'tests' }
L2PModuleCompilerTest >> testAFunctionWithManyValuesKeepsSomeInAnArray [
	"The reference run checks what it answers; this, that it is the case it is meant for."

	| machineClass |
	machineClass := L2PReferenceTest machineClassOf: 'control'.
	self assert: ((machineClass >> (machineClass selectorOf: 'two_strings_of_beads')) symbolicBytecodes anySatisfy: [ :each |
			 each description beginsWith: 'push: (Array new:' ])
]

{ #category : 'tests' }
L2PModuleCompilerTest >> testAProgramKeepsItsFunctionsWhenAnotherHasTheSameNames [
	"The methods of a program are installed without telling the VM to forget where sends of
	their selectors led. What it remembers about one program must not answer for another."

	| classes call machines |
	call := L2PMachine newAnonymousSubclass.
	call class
		compile: 'sendTo: aMachine
	^ aMachine fn_answer'.
	classes := #( 1 2 3 4 5 6 7 8 ) collect: [ :number |
		           | class |
		           class := L2PMachine newAnonymousSubclass.
		           class installMethods: { (#fn_answer -> (self methodAnswering: number named: #fn_answer)) }.
		           "Warm: the send in sendTo: is machine code and linked to this class, then to
		           several, then to none in particular."
		           100 timesRepeat: [ self assert: (call sendTo: class basicNew) equals: number ].
		           class ].
	machines := classes collect: [ :each | each basicNew ].
	Smalltalk garbageCollect.
	machines doWithIndex: [ :each :number | self assert: (call sendTo: each) equals: number ]
]

{ #category : 'tests' }
L2PModuleCompilerTest >> testAProgramsMethodReplacesTheOneItInherits [
	"Programs come and go, and a new one gets the index of one that was collected: a send
	linked for the old class then looks as if it was linked for the new one."

	| host call class index programs reused |
	host := L2PMachine newAnonymousSubclass.
	host installMethods: { (#fn_answer -> (self methodAnswering: 1 named: #fn_answer)) }.
	reused := 0.
	4 timesRepeat: [
		call := L2PMachine newAnonymousSubclass.
		call class compile: 'sendTo: aMachine
	^ aMachine fn_answer'.
		class := host newAnonymousSubclass.
		100 timesRepeat: [ self assert: (call sendTo: class basicNew) equals: 1 ].
		index := class basicIdentityHash.
		class := nil.
		2 timesRepeat: [ Smalltalk garbageCollect ].
		programs := (1 to: 8) collect: [ :number |
			            | each |
			            each := host newAnonymousSubclass.
			            each installMethods: { (#fn_answer -> (self methodAnswering: number * 10 named: #fn_answer)) }.
			            each basicNew ].
		programs withIndexDo: [ :each :number |
			each class basicIdentityHash = index ifTrue: [
				reused := reused + 1.
				self assert: (call sendTo: each) equals: number * 10 ] ].
		programs := nil.
		Smalltalk garbageCollect ].
	self assert: reused > 0
]

{ #category : 'tests' }
L2PModuleCompilerTest >> testConstructorsAreInATable [

	{ false. true } do: [ :placed |
		| machineClass machine |
		machineClass := L2PModuleCompiler new
			                relativeData: placed;
			                compile: (L2PBitcodeReader readFile: (L2PFixtures bitcodeNamed: 'threads')).
		machine := placed
			           ifTrue: [ machineClass newAt: 16r20000 ]
			           ifFalse: [ machineClass new ].
		self assert: (machine call: 'construct') equals: 123 ]
]

{ #category : 'tests' }
L2PModuleCompilerTest >> testCodeOutsideTheScopeIsReportedByNameAndPlace [

	self
		should: [ L2PModuleCompiler compileFile: (L2PFixtures bitcodeNamed: 'outside-scope') ]
		raise: L2PUnsupported
		withExceptionDo: [ :error |
			self assert: (error entries collect: [ :each | each value ]) asSet equals: #( 'scale' 'halve_twice' ) asSet.
			self assert: (error counts inject: 0 into: [ :sum :each | sum + each value ]) equals: error entries size.
			self assert: (error counts detect: [ :each | each key = 'fdiv on fp128' ]) value equals: 2.
			self assert: (error messageText includesSubstring: 'halve_twice') ]
]

{ #category : 'tests' }
L2PModuleCompilerTest >> testCodeOutsideTheScopeStopsWhenItIsReached [

	| compiler machine |
	compiler := L2PModuleCompiler new.
	compiler stubUnsupported: true.
	machine := (compiler compile: (L2PBitcodeReader readFile: (L2PFixtures bitcodeNamed: 'outside-scope'))) new.
	self assert: compiler stubbedFunctions isEmpty.
	self assert: (compiler partlyTranslatedFunctions collect: [ :each | each name ]) asSet equals: #( 'scale' 'halve_twice' ) asSet.
	self assert: compiler unsupportedEntries isNotEmpty.
	self
		should: [ machine call: 'scale' withArguments: #( 1 2 ) ]
		raise: Error
		withExceptionDo: [ :error | self assert: (error messageText includesSubstring: 'scale got to what was not translated: ') ]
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
L2PModuleCompilerTest >> testTemporariesAreNumberedByUse [
	"The first temporaries have the shortest bytecodes, so the values that are named most
	often go there. A phi is named on every edge into its block."

	| module |
	module := L2PBitcodeReader readFile: (L2PFixtures bitcodeNamed: 'control').
	#( 'clearings' 'choices' 'funnels' 'rare' ) do: [ :name |
		| function allocator uses |
		function := module functionNamed: name.
		allocator := L2PTempAllocator new.
		allocator allocate: function layout: function reversePostorder plan: L2PStackPlan new.
		uses := Array new: allocator slotCount withAll: 0.
		function instructions do: [ :each |
			(each opcode == #phi
				 ifTrue: [ each operands , (each operands collect: [ :operand | each ]) ]
				 ifFalse: [ each hasResult ifTrue: [ each valuesRead copyWith: each ] ifFalse: [ each valuesRead ] ]) do: [ :value |
				value isInstruction ifTrue: [
					uses at: (allocator slotOf: value) put: (uses at: (allocator slotOf: value)) + 1 ] ] ].
		self assert: uses size > 3.
		self assert: (uses isSortedBy: [ :a :b | a >= b ]) ]
]

{ #category : 'tests' }
L2PModuleCompilerTest >> testAProgramOfAnySizeLooksUpWhatItDoesNotHave [

	0 to: 40 do: [ :size |
		| class |
		class := L2PMachine newAnonymousSubclass.
		class installMethods: ((1 to: size) collect: [ :number |
				 | selector |
				 selector := ('fn_answer' , number printString) asSymbol.
				 selector -> (self methodAnswering: number named: selector) ]).
		self assert: class selectors size equals: size.
		self deny: (class includesSelector: #fn_missing).
		self assert: (class canUnderstand: #memory) equals: (L2PMachine canUnderstand: #memory).
		1 to: size do: [ :number |
			self assert: (class basicNew perform: ('fn_answer' , number printString) asSymbol) equals: number ] ]
]

{ #category : 'tests' }
L2PModuleCompilerTest >> testMethodsAreInstalledTogetherOnlyInANewClass [

	| class methods |
	methods := { (#fn_answer -> (self methodAnswering: 1 named: #fn_answer)) }.
	class := L2PMachine newAnonymousSubclass.
	class installMethods: methods.
	self assert: class selectors asArray equals: #( #fn_answer ).
	self should: [ class installMethods: methods ] raise: Error
]

{ #category : 'tests' }
L2PModuleCompilerTest >> testThreadsHaveTheirOwnVariables [
	"Two threads in one memory: each gets a copy of what the thread-local variables start
	with, right below its thread pointer, as a C library makes it. A program whose data is
	placed when it starts does the same, and the address in the copy is the placed one."

	{ false. true } do: [ :placed |
		| machineClass machine start size alignment room pointers results |
		machineClass := L2PModuleCompiler new
			                relativeData: placed;
			                compile: (L2PBitcodeReader readFile: (L2PFixtures bitcodeNamed: 'threads')).
		machine := placed
			           ifTrue: [ machineClass newAt: 16r20000 ]
			           ifFalse: [ machineClass new ].
		start := machine call: 'template_start'.
		size := machine call: 'template_size'.
		alignment := machine call: 'template_alignment'.
		self assert: alignment equals: 64.
		self assert: start \\ alignment equals: 0.
		room := size + alignment - 1 // alignment * alignment.
		pointers := #( 16r40000 16r42000 ).
		pointers do: [ :each |
			machine memory
				replaceFrom: each - room + 1
				to: each - room + size
				with: machine memory
				startingAt: start + 1 ].
		results := #( 1 2 1 1 2 1 ) collect: [ :thread |
			           machine threadPointer: (pointers at: thread).
			           machine call: 'count' withArguments: { thread } ].
		self assert: results equals: #( 6001 6002 7003 8004 7005 9006 ).
		self assert: (#( 1 2 ) collect: [ :thread |
				 machine threadPointer: (pointers at: thread).
				 self assert: (machine call: 'address_of_mixed') \\ 64 equals: 0.
				 self assert: ((machine call: 'address_of_calls') between: (pointers at: thread) - room and: (pointers at: thread) - 4).
				 { (machine call: 'sum' withArguments: { thread }). (machine call: 'mixed') } ]) equals: { { 4. 7 + (4 * (1 + $s asInteger)) }. { 4. 7 + (2 * (1 + $s asInteger)) } } ]
]

{ #category : 'tests' }
L2PModuleCompilerTest >> testAtomicOperationsThatChoose [

	| machine minus |
	machine := (L2PModuleCompiler new compile: (L2PBitcodeReader readFile: (L2PFixtures bitcodeNamed: 'threads'))) new.
	minus := 16rFFFFFFFF.
	{
		{ 'signed_max'. 3. minus. 3 }. { 'signed_max'. minus. 3. 3 }.
		{ 'signed_min'. 3. minus. minus }. { 'signed_min'. minus. 3. minus }.
		{ 'unsigned_max'. 3. minus. minus }. { 'unsigned_max'. minus. 3. minus }.
		{ 'unsigned_min'. 3. minus. 3 }. { 'unsigned_min'. minus. 3. 3 }.
		{ 'unsigned_min'. 7. 7. 7 } } do: [ :each |
		self assert: (machine call: each first withArguments: { each second. each third }) equals: each fourth ]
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
