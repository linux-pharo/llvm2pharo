"
I check the way a translated program travels to another image: L2PMethodFileWriter writes it to bytes, L2PMethodFileLoader makes a class from the bytes, and that class must behave as the original does. I also damage the bytes in every way the loader says it notices, and expect it to say so.
"
Class {
	#name : 'L2PMethodFileTest',
	#superclass : 'TestCase',
	#classInstVars : [
		'fileBytes'
	],
	#category : 'LLVM2Pharo-Tests',
	#package : 'LLVM2Pharo-Tests'
}

{ #category : 'fixtures' }
L2PMethodFileTest class >> fileBytes [
	"Writing the program once is enough for all tests of this class."

	^ fileBytes ifNil: [ fileBytes := L2PMethodFileWriter bytesOf: self originalClass ]
]

{ #category : 'fixtures' }
L2PMethodFileTest class >> originalClass [

	^ L2PReferenceTest machineClassOf: 'basics'
]

{ #category : 'fixtures' }
L2PMethodFileTest class >> reset [

	fileBytes := nil
]

{ #category : 'asserting' }
L2PMethodFileTest >> assertLoading: aByteArray failsMentioning: aString [

	self
		should: [ L2PMethodFileLoader loadBytes: aByteArray ]
		raise: L2PMethodFileError
		withExceptionDo: [ :error |
			self
				assert: (error messageText includesSubstring: aString)
				description: 'Expected the message to mention "' , aString , '", it is: ' , error messageText ]
]

{ #category : 'fixtures' }
L2PMethodFileTest >> bytes [

	^ self class fileBytes copy
]

{ #category : 'fixtures' }
L2PMethodFileTest >> bytesWithSection: aTag content: aByteArray [
	"The file with one more section before END., and the checksum that goes with it."

	| body |
	body := (self bytes allButLast: 9) , aTag asByteArray , (ByteArray with: aByteArray size) , aByteArray.
	^ self withEnd: body
]

{ #category : 'tests' }
L2PMethodFileTest >> testAMethodWithAPrimitiveKeepsIt [
	"The assembler gives the shortest methods a primitive: answer a constant, the receiver,
	or a variable of the receiver. Translated functions that do nothing else are such methods."

	| program loaded |
	program := L2PMachine newAnonymousSubclass.
	{
		(#fn_zero -> [ :builder | builder pushLiteral: 0 ]).
		(#fn_memory -> [ :builder | builder pushInstVar: 1 ]) } do: [ :each |
		| builder method |
		builder := OCIRBuilder new.
		builder numArgs: 0.
		each value value: builder.
		builder returnTop.
		method := builder ir compiledMethod.
		method selector: each key.
		program addSelectorSilently: each key withMethod: method ].
	program
		initialMemory: (ByteArray new: 4096);
		functionSelectors: #( #fn_zero #fn_memory );
		selectorsByName: (Dictionary new
				 at: 'zero' put: #fn_zero;
				 yourself);
		signaturesByName: (Dictionary new
				 at: 'zero' put: #( 32 );
				 yourself).
	self assert: (program >> #fn_zero) primitive > 0.
	self assert: (program >> #fn_memory) primitive > 0.
	loaded := L2PMethodFileLoader loadBytes: (L2PMethodFileWriter bytesOf: program).
	#( #fn_zero #fn_memory ) do: [ :each |
		self assert: (loaded >> each) primitive equals: (program >> each) primitive.
		self assert: (loaded >> each) header equals: (program >> each) header ].
	self assert: (loaded new call: 'zero') equals: 0.
	self assert: loaded new fn_memory size equals: 4096
]

{ #category : 'tests' }
L2PMethodFileTest >> testAProgramPlacedElsewhereKeepsItsPlace [
	"Data that does not start at the usual address, and function numbers that start at 2."

	| original loaded |
	original := L2PModuleCompiler new
		            firstDataAddress: 16r20000;
		            firstFunctionNumber: 2;
		            compile: (L2PBitcodeReader readFile: (L2PFixtures bitcodeNamed: 'basics')).
	loaded := L2PMethodFileLoader loadBytes: (L2PMethodFileWriter bytesOf: original).
	self assert: loaded functionSelectors equals: original functionSelectors.
	self assert: loaded functionSelectors first isNil.
	self assert: loaded initialMemoryAddress >= 16r20000.
	self assert: loaded newMemory equals: original newMemory.
	self
		assert: (loaded new call: 'func_ptr' withArguments: #( 12 5 6 ))
		equals: (original new call: 'func_ptr' withArguments: #( 12 5 6 ))
]

{ #category : 'tests' }
L2PMethodFileTest >> testAProgramThatCanBePlacedTravels [
	"A program whose methods take the addresses of its data from a base becomes a file of
	kind 1. What loading it gives holds the same methods and knows the same about the data,
	and two machines of the loaded class answer like the reference in one memory, their data
	in different places. The program was laid out at 1 GiB, where these memories have nothing."

	| original file loaded first second |
	self timeLimit: 3 minutes.
	original := L2PReferenceTest placeableClassOf: 'control'.
	file := L2PMethodFileWriter bytesOf: original.
	self assert: (file uint32AtOffset: 8) equals: 1.
	self assert: (file uint32AtOffset: 12) equals: original dataSize.
	self assert: (file uint32AtOffset: 16) equals: original dataAlignment.
	self assert: (file uint32AtOffset: 20) equals: 16r40000000.
	loaded := L2PMethodFileLoader loadBytes: file.
	self assert: loaded canBePlaced.
	self assert: loaded dataAddress equals: original dataAddress.
	self assert: loaded dataSize equals: original dataSize.
	self assert: loaded dataAlignment equals: original dataAlignment.
	self assert: loaded dataRelocations equals: original dataRelocations.
	self assert: loaded selectors asSet equals: original selectors asSet.
	original methods do: [ :each |
		| copy |
		copy := loaded >> each selector.
		self assert: copy header equals: each header.
		self assert: copy literals equals: each literals.
		self assert: copy bytecodes equals: each bytecodes ].
	first := loaded newAt: 16r10000.
	second := loaded newIn: first memory at: 16r48000.
	(L2PReferenceTest expectedCallsOf: 'control') do: [ :each |
		| arguments |
		arguments := each copyFrom: 2 to: each size - 1.
		self assert: (first call: each first withArguments: arguments) equals: each last.
		self assert: (second call: each first withArguments: arguments) equals: each last ]
]

{ #category : 'tests' }
L2PMethodFileTest >> testAUnknownSectionThatMayBeSkippedIsSkipped [

	| loaded |
	loaded := L2PMethodFileLoader loadBytes: (self bytesWithSection: 'note' content: #[ 1 2 3 ]).
	self assert: loaded methods size equals: self class originalClass methods size
]

{ #category : 'tests' }
L2PMethodFileTest >> testAnswersLikeTheReferenceAfterLoading [

	| machine calls different |
	machine := (L2PMethodFileLoader loadBytes: self bytes) new.
	calls := L2PReferenceTest expectedCallsOf: 'basics'.
	self assert: calls size >= 4000.
	different := calls reject: [ :each | (machine call: each first withArguments: (each copyFrom: 2 to: each size - 1)) = each last ].
	self assert: different isEmpty description: different size printString , ' calls differ from the reference after loading'
]

{ #category : 'tests' }
L2PMethodFileTest >> testCodeForAnInstructionSetTheVMLacksIsSkipped [
	"A second CODE section for an invented instruction set, holding a broken version of one
	method. Without that set the portable method stays; with it the method is replaced."

	| selector content file loader plain replaced |
	selector := self class originalClass selectorOf: 'op_add'.
	content := (WriteStream on: ByteArray new)
		           nextPut: 6;
		           nextPutAll: 'future' asByteArray;
		           nextPut: 1;
		           nextPut: selector size;
		           nextPutAll: selector asByteArray;
		           nextPutAll: #[ 2 2 0 0 0 1 92 ];
		           contents.
	file := self bytesWithSection: 'CODE' content: content.
	loader := L2PMethodFileLoader new.
	plain := loader loadBytes: file.
	self assert: loader skippedInstructionSets asArray equals: #( 'future' ).
	self assert: (plain new call: 'op_add' withArguments: #( 3 4 )) equals: 7.
	replaced := L2PMethodFileLoader new
		            instructionSets: #( 'future' );
		            loadBytes: file.
	self assert: (replaced >> selector) size < (plain >> selector) size
]

{ #category : 'tests' }
L2PMethodFileTest >> testLoadedClassHoldsWhatTheOriginalHolds [

	| original loaded |
	original := self class originalClass.
	loaded := L2PMethodFileLoader loadBytes: self bytes.
	self assert: loaded superclass identicalTo: original superclass.
	self assert: loaded memorySize equals: original memorySize.
	self assert: loaded newMemory equals: original newMemory.
	self assert: loaded functionSelectors equals: original functionSelectors.
	self assert: loaded methods size equals: original methods size.
	original methods do: [ :each |
		| copy |
		copy := loaded >> each selector.
		self assert: copy header equals: each header.
		self assert: copy literals equals: each literals.
		self assert: copy bytecodes equals: each bytecodes.
		self assert: copy size equals: each size.
		self assert: copy selector equals: each selector.
		self assert: copy methodClass identicalTo: loaded ].
	#( 'mix_loop' 'mul64' 'struct_ptr' ) do: [ :name |
		self assert: (loaded selectorOf: name) equals: (original selectorOf: name).
		self assert: (loaded signatureOf: name) equals: (original signatureOf: name) ]
]

{ #category : 'tests' }
L2PMethodFileTest >> testLoadsAProgramOfWhichSomeFunctionsCannotBeMethods [
	"One function that no method can hold must not keep the others from being loaded."

	| compiler loaded |
	compiler := L2PModuleCompiler new stubUnsupported: true.
	loaded := (L2PMethodFileLoader loadBytes: (L2PMethodFileWriter new bytesOf:
				            (compiler compile: (L2PBitcodeReader readFile: (L2PFixtures bitcodeNamed: 'partly'))))) new.
	self assert: compiler stubbedFunctions isNotEmpty.
	self assert: (loaded call: 'twice_or_half' withArguments: #( 21 0 )) equals: 42.
	self should: [ loaded call: 'crowd' withArguments: #(  ) ] raise: Error
]

{ #category : 'tests' }
L2PMethodFileTest >> testLoadsWithoutWhatTheClassAboveLacksWhenAskedTo [

	| content loader loaded |
	content := (WriteStream on: ByteArray new)
		           nextPut: 1;
		           nextPut: 9;
		           nextPutAll: 'host_fly:' asByteArray;
		           nextPut: 8;
		           nextPutAll: 'llvm.fly' asByteArray;
		           contents.
	loader := L2PMethodFileLoader new.
	loader acceptMissingSelectors: true.
	loaded := loader loadBytes: (self bytesWithSection: 'NEED' content: content).
	self assert: loader missingSelectors equals: #( #host_fly: ).
	self assert: (loader descriptionOfRequired: #host_fly:) equals: 'llvm.fly'.
	self assert: loaded missingSelectors equals: #( #host_fly: ).
	self assert: (loaded requiredSelectors at: #host_fly:) equals: 'llvm.fly'.
	self assert: (loaded new call: 'op_add' withArguments: #( 3 4 )) equals: 7
]

{ #category : 'tests' }
L2PMethodFileTest >> testNamesAMethodWhosePrimitiveIsNotInItsBytecode [
	"The same broken method as in testCodeForAnInstructionSetTheVMLacksIsSkipped, now said
	to have a primitive."

	| selector content |
	selector := self class originalClass selectorOf: 'op_add'.
	content := (WriteStream on: ByteArray new)
		           nextPut: 6;
		           nextPutAll: 'future' asByteArray;
		           nextPut: 1;
		           nextPut: selector size;
		           nextPutAll: selector asByteArray;
		           nextPutAll: #[ 2 2 0 9 0 1 92 ];
		           contents.
	self
		should: [
			L2PMethodFileLoader new
				instructionSets: #( 'future' );
				loadBytes: (self bytesWithSection: 'CODE' content: content) ]
		raise: L2PMethodFileError
		withExceptionDo: [ :error |
			self assert: (error messageText includesSubstring: selector).
			self assert: (error messageText includesSubstring: 'primitive 9') ]
]

{ #category : 'tests' }
L2PMethodFileTest >> testNamesASectionItDoesNotKnow [

	self assertLoading: (self bytesWithSection: 'XTRA' content: #[ 1 2 3 ]) failsMentioning: 'XTRA'
]

{ #category : 'tests' }
L2PMethodFileTest >> testNamesAnAddressListedOutsideTheData [
	"A file that says the data holds an address where there is no data would make whoever
	places the data write outside it."

	| program file |
	program := L2PModuleCompiler new
		           relativeData: true;
		           firstDataAddress: 0;
		           compile: (L2PBitcodeReader readFile: (L2PFixtures bitcodeNamed: 'basics')).
	file := L2PMethodFileWriter bytesOf: program.
	self assert: (L2PMethodFileLoader loadBytes: file) canBePlaced.
	program
		dataAddress: program dataAddress
		size: program dataSize
		alignment: program dataAlignment
		relocations: program dataRelocations , { (program dataSize - 2) }.
	self assertLoading: (L2PMethodFileWriter bytesOf: program) failsMentioning: 'outside the data'
]

{ #category : 'tests' }
L2PMethodFileTest >> testNamesTheSelectorsTheClassAboveLacks [

	| content |
	content := (WriteStream on: ByteArray new)
		           nextPut: 1;
		           nextPut: 9;
		           nextPutAll: 'host_fly:' asByteArray;
		           nextPut: 8;
		           nextPutAll: 'llvm.fly' asByteArray;
		           contents.
	self assertLoading: (self bytesWithSection: 'NEED' content: content) failsMentioning: 'host_fly: (llvm.fly)'
]

{ #category : 'tests' }
L2PMethodFileTest >> testNoticesAChangedByte [

	| file |
	file := self bytes.
	file at: file size // 2 put: ((file at: file size // 2) bitXor: 1).
	self assertLoading: file failsMentioning: 'checksum'
]

{ #category : 'tests' }
L2PMethodFileTest >> testNoticesAFileCutShort [

	self assertLoading: (self bytes first: self bytes size // 2) failsMentioning: 'incomplete'
]

{ #category : 'tests' }
L2PMethodFileTest >> testRefusesAFileThatIsNotAMethodFile [

	self assertLoading: 'BC' asByteArray , #[ 192 222 1 2 3 4 5 6 7 8 ] failsMentioning: 'not a method file'
]

{ #category : 'tests' }
L2PMethodFileTest >> testRefusesANewerVersionOfTheFormat [

	| file |
	file := self bytes.
	file at: 5 put: L2PMethodFileFormat version + 1.
	self assertLoading: (self withEnd: (file allButLast: 9)) failsMentioning: 'version ' , (L2PMethodFileFormat version + 1) printString
]

{ #category : 'tests' }
L2PMethodFileTest >> testRefusesAnotherKindOfFile [

	| file |
	file := self bytes.
	file at: 9 put: 2.
	self assertLoading: (self withEnd: (file allButLast: 9)) failsMentioning: 'kind 2'
]

{ #category : 'tests' }
L2PMethodFileTest >> testRefusesTheListOfAddressesInAWholeProgram [
	"Only a program whose data is placed says where its data holds addresses."

	self assertLoading: (self bytesWithSection: 'RELO' content: #[ 0 ]) failsMentioning: 'RELO'
]

{ #category : 'tests' }
L2PMethodFileTest >> testTheHeaderIsAtFixedPlaces [
	"What a reader that stops after the header relies on."

	| file |
	file := self class fileBytes.
	self assert: (file first: 4) asString equals: 'LPMF'.
	self assert: (file uint32AtOffset: 4) equals: L2PMethodFileFormat version.
	self assert: (file uint32AtOffset: 8) equals: 0.
	self assert: (file uint32AtOffset: 12) equals: self class originalClass memorySize.
	self assert: (file copyFrom: 25 to: 28) asString equals: 'info'
]

{ #category : 'tests' }
L2PMethodFileTest >> testTheMemoryIsWrittenWithoutItsZeros [

	self assert: self class fileBytes size < (self class originalClass memorySize // 10)
]

{ #category : 'fixtures' }
L2PMethodFileTest >> withEnd: aByteArray [
	"The bytes followed by an END. section with their checksum."

	| checksum |
	checksum := L2PMethodFileFormat checksumOf: aByteArray upTo: aByteArray size.
	^ aByteArray , L2PMethodFileFormat endTag asByteArray , #[ 4 ]
	  , ((3 to: 0 by: -1) collect: [ :index | (checksum bitShift: index * -8) bitAnd: 255 ]) asByteArray
]
