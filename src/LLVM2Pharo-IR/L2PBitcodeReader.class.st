"
I read an LLVM bitcode file through libLLVM and answer an L2PModule.

I do not know which language or compiler produced the file. Anything that writes LLVM bitcode can feed me, as long as the libLLVM I use is as new as the writer.

I walk the module twice. The first pass creates an object for every global, function, block and instruction, so that the second pass can resolve operands that refer forward (a phi naming a later instruction, a call to a function defined further down).

Unnamed values get the numbers LLVM's own printer gives them, so my listing can be read next to the output of llvm-dis.

	(L2PBitcodeReader readFile: 'build/c/basics.bc') listing
"
Class {
	#name : 'L2PBitcodeReader',
	#superclass : 'Object',
	#instVars : [
		'llvm',
		'context',
		'moduleRef',
		'dataLayout',
		'module',
		'values',
		'types',
		'diagnostics',
		'diagnosticCallback',
		'currentFunction'
	],
	#classVars : [
		'OpcodeNames',
		'PredicateNames'
	],
	#category : 'LLVM2Pharo-IR',
	#package : 'LLVM2Pharo-IR'
}

{ #category : 'class initialization' }
L2PBitcodeReader class >> initialize [
	"The numbers are LLVMOpcode and LLVMIntPredicate in llvm-c/Core.h."

	OpcodeNames := Dictionary new.
	#( 1 #ret 2 #br 3 #switch 4 #indirectbr 5 #invoke 7 #unreachable 8 #add 9 #fadd 10 #sub 11 #fsub 12 #mul 13 #fmul 14 #udiv 15 #sdiv 16 #fdiv 17 #urem 18 #srem 19 #frem 20 #shl 21 #lshr 22 #ashr 23 #and 24 #or 25 #xor 26 #alloca 27 #load 28 #store 29 #getelementptr 30 #trunc 31 #zext 32 #sext 33 #fptoui 34 #fptosi 35 #uitofp 36 #sitofp 37 #fptrunc 38 #fpext 39 #ptrtoint 40 #inttoptr 41 #bitcast 42 #icmp 43 #fcmp 44 #phi 45 #call 46 #select 47 #userop1 48 #userop2 49 #va_arg 50 #extractelement 51 #insertelement 52 #shufflevector 53 #extractvalue 54 #insertvalue 55 #fence 56 #cmpxchg 57 #atomicrmw 58 #resume 59 #landingpad 60 #addrspacecast 61 #cleanupret 62 #catchret 63 #catchpad 64 #cleanuppad 65 #catchswitch 66 #fneg 67 #callbr 68 #freeze )
		pairsDo: [ :number :opcodeName | OpcodeNames at: number put: opcodeName ].
	PredicateNames := Dictionary new.
	#( 32 #eq 33 #ne 34 #ugt 35 #uge 36 #ult 37 #ule 38 #sgt 39 #sge 40 #slt 41 #sle )
		pairsDo: [ :number :predicateName | PredicateNames at: number put: predicateName ]
]

{ #category : 'reading' }
L2PBitcodeReader class >> readBytes: aByteArray [
	"Read bitcode that is already in the image, such as a file the translated kernel holds
	in its memory."

	^ self new readBytes: aByteArray named: 'bytes in memory'
]

{ #category : 'reading' }
L2PBitcodeReader class >> readFile: aPath [

	^ self new readFile: aPath
]

{ #category : 'constants' }
L2PBitcodeReader >> aggregateAt: aRef type: aType typeRef: aTypeRef [

	| count offsetOf |
	aType kind == #struct
		ifTrue: [
			count := llvm countStructElementTypes: aTypeRef.
			offsetOf := [ :index | llvm offsetOfElement: index in: aTypeRef targetData: dataLayout ] ]
		ifFalse: [
			| elementSize |
			count := llvm arrayLength: aTypeRef.
			elementSize := llvm abiSizeOf: (llvm elementType: aTypeRef) in: dataLayout.
			offsetOf := [ :index | index * elementSize ] ].
	^ L2PConstantAggregate new
		  type: aType;
		  elements: ((0 to: count - 1) collect: [ :index |
					   (offsetOf value: index) -> (self valueAt: (llvm aggregateElement: aRef at: index)) ]);
		  yourself
]

{ #category : 'constants' }
L2PBitcodeReader >> bitsOfRealConstantAt: aRef type: aType [
	"The bits of a float or double constant as an unsigned integer. libLLVM folds the cast to
	an integer of the same width, so no value passes through a Float here, which would lose
	the payload of a NaN."

	^ llvm constIntZExtValue: (llvm
			   constBitCast: aRef
			   to: (llvm intTypeInContext: context bits: aType bits))
]

{ #category : 'building' }
L2PBitcodeReader >> buildModule [

	module := L2PModule new.
	dataLayout := llvm moduleDataLayout: moduleRef.
	module
		targetTriple: (llvm targetTriple: moduleRef);
		pointerBytes: (llvm pointerSize: dataLayout).
	self globalRefsDo: [ :each | self declareGlobal: each ].
	self functionRefsDo: [ :each | self declareFunction: each ].
	self declareAliases.
	self globalRefsDo: [ :each | self fillGlobal: each ].
	self functionRefsDo: [ :each | self fillFunction: each ]
]

{ #category : 'constants' }
L2PBitcodeReader >> constantAt: aRef [

	| kind typeRef type |
	kind := llvm valueKind: aRef.
	typeRef := llvm typeOf: aRef.
	type := self typeAt: typeRef.
	kind = 18 ifTrue: [
		^ L2PConstantInt new
			  type: type;
			  value: (type bits > 64
					   ifTrue: [ self wideConstantAt: aRef type: type ]
					   ifFalse: [ llvm constIntZExtValue: aRef ]);
			  yourself ].
	(kind = 19 and: [ type isCarriedFloat ]) ifTrue: [
		^ L2PConstantInt new
			  type: type;
			  value: (self bitsOfRealConstantAt: aRef type: type);
			  yourself ].
	kind = 20 ifTrue: [ ^ L2PConstantInt new type: type; value: 0; yourself ].
	"The address of a label (&&label, the kernel's _THIS_IP_). Code has no addresses here; it
	is only ever printed or compared, and reads as zero."
	kind = 9 ifTrue: [ ^ L2PConstantInt new type: type; value: 0; yourself ].
	(kind = 14 or: [ kind = 25 ]) ifTrue: [ ^ L2PUndef new type: type; yourself ].
	kind = 15 ifTrue: [ ^ L2PConstantAggregate new type: type; yourself ].
	(#( 11 12 16 ) includes: kind) ifTrue: [ ^ self aggregateAt: aRef type: type typeRef: typeRef ].
	kind = 10 ifTrue: [ ^ self constantExpressionAt: aRef ].
	kind = 22 ifTrue: [ ^ L2PUndef new type: type; name: 'metadata'; yourself ].
	kind = 23 ifTrue: [
		^ L2PInlineAssembly new
			  type: type;
			  template: (llvm inlineAssemblyString: aRef length: (ByteArray new: 8));
			  yourself ].
	^ self unsupported: 'a constant that is ' , (self valueKindName: kind) type: type
]

{ #category : 'constants' }
L2PBitcodeReader >> constantExpressionAt: aRef [

	| opcode base |
	opcode := OpcodeNames at: (llvm constOpcode: aRef) ifAbsent: [ #unknown ].
	(#( #ptrtoint #inttoptr #bitcast ) includes: opcode) ifTrue: [
		^ self valueAt: (llvm operand: 0 of: aRef) ].
	(#( #add #sub ) includes: opcode) ifTrue: [
		^ L2PConstantExpression new
			  type: (self typeAt: (llvm typeOf: aRef));
			  opcode: opcode;
			  operands: { (self valueAt: (llvm operand: 0 of: aRef)). (self valueAt: (llvm operand: 1 of: aRef)) };
			  yourself ].
	opcode == #getelementptr ifFalse: [
		^ self unsupported: 'the constant expression ' , opcode type: (self typeAt: (llvm typeOf: aRef)) ].
	base := self valueAt: (llvm operand: 0 of: aRef).
	self gepOffsetsOf: aRef do: [ :constant :scaled |
		scaled ifNotEmpty: [
			^ self unsupported: 'a constant getelementptr with a variable index' type: base type ].
		^ (base isKindOf: L2PConstantOffset)
			  ifTrue: [ L2PConstantOffset new type: base type; base: base base; offset: base offset + constant; yourself ]
			  ifFalse: [ L2PConstantOffset new type: base type; base: base; offset: constant; yourself ] ]
]

{ #category : 'building' }
L2PBitcodeReader >> declareAliases [
	"An alias is another name for a function or a global. Wherever it is used, use what it
	stands for."

	| ref |
	ref := llvm firstGlobalAlias: moduleRef.
	[ ref = 0 ] whileFalse: [
		| target |
		target := self valueAt: (llvm aliasee: ref).
		values at: ref put: target.
		module aliases at: (llvm valueName: ref) put: target.
		ref := llvm nextGlobalAlias: ref ]
]

{ #category : 'building' }
L2PBitcodeReader >> declareFunction: aRef [

	| function |
	function := L2PFunction new.
	function
		name: (llvm valueName: aRef);
		type: (self typeAt: (llvm typeOf: aRef));
		isVariadic: (llvm isFunctionVarArg: (llvm globalValueType: aRef)) ~= 0;
		returnType: (self typeAt: (llvm returnType: (llvm globalValueType: aRef))).
	0 to: (llvm countParams: aRef) - 1 do: [ :index |
		| parameterRef parameter |
		parameterRef := llvm param: index of: aRef.
		parameter := L2PArgument new
			             index: index + 1;
			             name: (llvm valueName: parameterRef);
			             type: (self typeAt: (llvm typeOf: parameterRef));
			             yourself.
		values at: parameterRef put: parameter.
		function parameters add: parameter ].
	values at: aRef put: function.
	module functions add: function
]

{ #category : 'building' }
L2PBitcodeReader >> declareGlobal: aRef [

	| global alignment |
	global := L2PGlobal new.
	global
		name: (llvm valueName: aRef);
		type: (self typeAt: (llvm typeOf: aRef));
		valueType: (self typeAt: (llvm globalValueType: aRef));
		section: (llvm sectionOf: aRef);
		isConstant: (llvm isGlobalConstant: aRef) ~= 0;
		isThreadLocal: (llvm isThreadLocal: aRef) ~= 0.
	alignment := llvm alignmentOf: aRef.
	global alignment: (alignment = 0
			 ifTrue: [ global valueType alignment ]
			 ifFalse: [ alignment ]).
	values at: aRef put: global.
	module globals add: global
]

{ #category : 'diagnostics' }
L2PBitcodeReader >> failureMessageFor: aPath [
	"LLVM's own message names the producer and the reader when the versions do not fit."

	^ String streamContents: [ :stream |
		  stream nextPutAll: 'Cannot read bitcode from '; nextPutAll: aPath asString; nextPutAll: ': '.
		  diagnostics
			  ifEmpty: [ stream nextPutAll: 'libLLVM gave no reason' ]
			  ifNotEmpty: [ diagnostics do: [ :each | stream nextPutAll: each ] separatedBy: [ stream nextPutAll: '; ' ] ].
		  stream
			  nextPutAll: '. Reading with libLLVM ';
			  nextPutAll: llvm version;
			  nextPutAll: ' (';
			  nextPutAll: llvm class libraryName;
			  nextPutAll: '). The library must be as new as the compiler that wrote the file. Set ';
			  nextPutAll: llvm class environmentVariableName;
			  nextPutAll: ' to choose another library.' ]
]

{ #category : 'building' }
L2PBitcodeReader >> fill: anInstruction from: aRef [

	| opcode |
	opcode := anInstruction opcode.
	opcode == #br ifTrue: [
		anInstruction blocks: (self successorsOf: aRef).
		anInstruction blocks size = 2 ifTrue: [
			anInstruction operands: { (self valueAt: (llvm operand: 0 of: aRef)) } ].
		^ self ].
	opcode == #switch ifTrue: [
		anInstruction blocks: (self successorsOf: aRef).
		anInstruction operands: { (self valueAt: (llvm operand: 0 of: aRef)) }
			, ((1 to: anInstruction blocks size - 1) collect: [ :case | self valueAt: (self switchCaseValue: case of: aRef) ]).
		^ self ].
	"Not translated, but its targets are blocks of the function like any others."
	opcode == #indirectbr ifTrue: [
		anInstruction blocks: (self successorsOf: aRef).
		anInstruction operands: { (self valueAt: (llvm operand: 0 of: aRef)) }.
		^ self ].
	opcode == #phi ifTrue: [
		| count |
		count := llvm countIncoming: aRef.
		anInstruction operands: ((0 to: count - 1) collect: [ :index | self valueAt: (llvm incomingValue: aRef at: index) ]) asArray.
		anInstruction blocks: ((0 to: count - 1) collect: [ :index |
				 values at: (llvm basicBlockAsValue: (llvm incomingBlock: aRef at: index)) ]) asArray.
		^ self ].
	opcode == #call ifTrue: [
		| functionType |
		functionType := llvm calledFunctionType: aRef.
		(llvm isFunctionVarArg: functionType) ~= 0 ifTrue: [
			anInstruction fixedArgumentCount: (llvm countParamTypes: functionType) ].
		anInstruction callee: (self valueAt: (llvm calledValue: aRef)).
		anInstruction operands: ((0 to: (llvm numArgOperands: aRef) - 1) collect: [ :index | self valueAt: (llvm operand: index of: aRef) ]) asArray.
		^ self ].
	opcode == #getelementptr ifTrue: [
		anInstruction operands: { (self valueAt: (llvm operand: 0 of: aRef)) }.
		self gepOffsetsOf: aRef do: [ :constant :scaled |
			anInstruction constantOffset: constant; scaledIndices: scaled asArray ].
		^ self ].
	anInstruction operands: ((0 to: (llvm numOperands: aRef) - 1) collect: [ :index | self valueAt: (llvm operand: index of: aRef) ]) asArray.
	opcode == #icmp ifTrue: [ anInstruction predicate: (PredicateNames at: (llvm icmpPredicate: aRef)) ].
	opcode == #fcmp ifTrue: [
		anInstruction predicate: (#( #false #oeq #ogt #oge #olt #ole #one #ord #uno #ueq #ugt #uge #ult #ule #une #true )
				 at: (llvm fcmpPredicate: aRef) + 1) ].
	opcode == #load ifTrue: [ anInstruction accessType: anInstruction type ].
	opcode == #atomicrmw ifTrue: [
		anInstruction
			accessType: anInstruction type;
			predicate: (#( #xchg #add #sub #and #nand #or #xor #max #min #umax #umin )
					 at: (llvm atomicBinaryOperation: aRef) + 1
					 ifAbsent: [ #other ]) ].
	opcode == #cmpxchg ifTrue: [ anInstruction accessType: anInstruction operands second type ].
	opcode == #store ifTrue: [ anInstruction accessType: anInstruction operands first type ].
	opcode == #alloca ifTrue: [ anInstruction accessType: (self typeAt: (llvm allocatedType: aRef)) ].
	(#( #extractvalue #insertvalue ) includes: opcode) ifTrue: [
		| address |
		address := ExternalAddress fromAddress: (llvm indices: aRef).
		anInstruction indices: ((0 to: (llvm numIndices: aRef) - 1) collect: [ :index | address uint32AtOffset: index * 4 ]) asArray ]
]

{ #category : 'building' }
L2PBitcodeReader >> fillFunction: aRef [

	| function slot pending blockRef |
	function := values at: aRef.
	currentFunction := function.
	slot := 0.
	function parameters do: [ :each |
		each name ifEmpty: [
			each name: slot printString.
			slot := slot + 1 ] ].
	pending := OrderedCollection new.
	blockRef := llvm firstBasicBlock: aRef.
	[ blockRef = 0 ] whileFalse: [
		| block blockValue instructionRef |
		blockValue := llvm basicBlockAsValue: blockRef.
		block := L2PBlock new.
		block
			function: function;
			index: function blocks size + 1;
			name: (llvm valueName: blockValue).
		block name ifEmpty: [
			block name: slot printString.
			slot := slot + 1 ].
		values at: blockValue put: block.
		function blocks add: block.
		instructionRef := llvm firstInstruction: blockRef.
		[ instructionRef = 0 ] whileFalse: [
			| instruction |
			instruction := L2PInstruction new.
			instruction
				block: block;
				type: (self typeAt: (llvm typeOf: instructionRef));
				opcode: (OpcodeNames at: (llvm instructionOpcode: instructionRef) ifAbsent: [ #unknown ]);
				name: (llvm valueName: instructionRef).
			(instruction hasResult and: [ instruction name isEmpty ]) ifTrue: [
				instruction name: slot printString.
				slot := slot + 1 ].
			values at: instructionRef put: instruction.
			block instructions add: instruction.
			pending add: instructionRef -> instruction.
			instructionRef := llvm nextInstruction: instructionRef ].
		blockRef := llvm nextBasicBlock: blockRef ].
	pending do: [ :each | self fill: each value from: each key ].
	currentFunction := nil
]

{ #category : 'building' }
L2PBitcodeReader >> fillGlobal: aRef [

	(llvm isDeclaration: aRef) = 0 ifTrue: [
		(values at: aRef) initializer: (self valueAt: (llvm initializer: aRef)) ]
]

{ #category : 'enumerating' }
L2PBitcodeReader >> functionRefsDo: aBlock [

	| ref |
	ref := llvm firstFunction: moduleRef.
	[ ref = 0 ] whileFalse: [
		aBlock value: ref.
		ref := llvm nextFunction: ref ]
]

{ #category : 'building' }
L2PBitcodeReader >> gepOffsetsOf: aRef do: aBlock [
	"Turn the indices of a getelementptr into bytes: one constant, plus values to multiply by a size.
	The first index steps over whole elements of the source type; the following ones walk into it."

	| currentType constant scaled |
	currentType := llvm gepSourceElementType: aRef.
	constant := 0.
	scaled := OrderedCollection new.
	1 to: (llvm numOperands: aRef) - 1 do: [ :position |
		| indexRef |
		indexRef := llvm operand: position of: aRef.
		(position > 1 and: [ (llvm typeKind: currentType) = 10 ])
			ifTrue: [
				| field |
				field := llvm constIntZExtValue: indexRef.
				constant := constant + (llvm offsetOfElement: field in: currentType targetData: dataLayout).
				currentType := llvm structElementType: field of: currentType ]
			ifFalse: [
				| size |
				position > 1 ifTrue: [ currentType := llvm elementType: currentType ].
				size := llvm abiSizeOf: currentType in: dataLayout.
				(llvm valueKind: indexRef) = 18
					ifTrue: [ constant := constant + ((llvm constIntSExtValue: indexRef) * size) ]
					ifFalse: [ scaled add: (self valueAt: indexRef) -> size ] ] ].
	^ aBlock value: constant value: scaled
]

{ #category : 'enumerating' }
L2PBitcodeReader >> globalRefsDo: aBlock [

	| ref |
	ref := llvm firstGlobal: moduleRef.
	[ ref = 0 ] whileFalse: [
		aBlock value: ref.
		ref := llvm nextGlobal: ref ]
]

{ #category : 'initialization' }
L2PBitcodeReader >> initialize [

	super initialize.
	llvm := L2PLibLLVM uniqueInstance.
	values := Dictionary new.
	types := Dictionary new.
	diagnostics := OrderedCollection new
]

{ #category : 'diagnostics' }
L2PBitcodeReader >> installDiagnosticHandler [
	"Collect what LLVM has to say instead of letting it print to stderr."

	diagnosticCallback := FFICallback
		                      signature: #( void ( ulong info, ulong data ) )
		                      block: [ :info :data |
		                      diagnostics add: (self takeMessage: (llvm diagnosticDescription: info)) ].
	llvm contextSetDiagnosticHandler: diagnosticCallback in: context
]

{ #category : 'reading' }
L2PBitcodeReader >> readBuffer: aBuffer named: aName [
	"The module in an LLVM memory buffer, which is disposed of here. aName is what the
	module and the messages call where it came from."

	| moduleHolder failed |
	moduleHolder := ByteArray new: 8.
	context := llvm contextCreate.
	[
	self installDiagnosticHandler.
	failed := (llvm parseBitcodeInContext: context buffer: aBuffer module: moduleHolder) ~= 0.
	llvm disposeMemoryBuffer: aBuffer.
	failed ifTrue: [ ^ L2PReadError signal: (self failureMessageFor: aName) ].
	moduleRef := moduleHolder uint64AtOffset: 0.
	[ self buildModule ] ensure: [ llvm disposeModule: moduleRef ] ]
		ensure: [ llvm contextDispose: context ].
	module name: aName.
	^ module
]

{ #category : 'reading' }
L2PBitcodeReader >> readBytes: aByteArray named: aName [
	"libLLVM copies the bytes, so the buffer does not depend on where the image keeps them."

	^ self
		  readBuffer: (llvm createMemoryBufferWithCopyOf: aByteArray size: aByteArray size name: aName)
		  named: aName
]

{ #category : 'reading' }
L2PBitcodeReader >> readFile: aPath [

	| bufferHolder messageHolder |
	bufferHolder := ByteArray new: 8.
	messageHolder := ByteArray new: 8.
	(llvm createMemoryBufferWithContentsOfFile: aPath asString buffer: bufferHolder message: messageHolder) = 0
		ifFalse: [
			^ L2PReadError signal: 'Cannot open ' , aPath asString , ': '
				  , (self takeMessage: (messageHolder uint64AtOffset: 0)) ].
	^ self readBuffer: (bufferHolder uint64AtOffset: 0) named: aPath asString
]

{ #category : 'building' }
L2PBitcodeReader >> successorsOf: aRef [

	^ ((0 to: (llvm numSuccessors: aRef) - 1) collect: [ :index |
		   values at: (llvm basicBlockAsValue: (llvm successor: index of: aRef)) ]) asArray
]

{ #category : 'building' }
L2PBitcodeReader >> switchCaseValue: aCaseNumber of: aRef [
	"Up to LLVM 21 a switch holds its case values as operands, after the condition and the
	default target, each followed by its target. LLVM 22 took them out of the operands and
	added a function to ask for them."

	^ llvm majorVersion >= 22
		  ifTrue: [ llvm switchCaseValue: aCaseNumber of: aRef ]
		  ifFalse: [ llvm operand: aCaseNumber * 2 of: aRef ]
]

{ #category : 'diagnostics' }
L2PBitcodeReader >> takeMessage: anAddress [
	"Copy a C string that LLVM allocated for us, then give the memory back."

	| string |
	anAddress = 0 ifTrue: [ ^ '' ].
	string := (ExternalAddress fromAddress: anAddress) utf8StringFromCString.
	llvm disposeMessage: anAddress.
	^ string
]

{ #category : 'types' }
L2PBitcodeReader >> typeAt: aRef [

	^ types at: aRef ifAbsentPut: [
		  | kind type |
		  kind := llvm typeKind: aRef.
		  type := L2PType
			          kind: (#( #void #half #float #double #x86_fp80 #fp128 #ppc_fp128 #label #integer #function #struct #array #pointer nil #metadata )
					           at: kind + 1
					           ifAbsent: [ nil ])
			          bits: nil.
		  type kind ifNil: [ type setKind: #other bits: nil ].
		  type kind == #integer ifTrue: [ type setKind: #integer bits: (llvm intTypeWidth: aRef) ].
		  type kind == #pointer ifTrue: [ type setKind: #pointer bits: module pointerBytes * 8 ].
		  type kind == #float ifTrue: [ type setKind: #float bits: 32 ].
		  type kind == #double ifTrue: [ type setKind: #double bits: 64 ].
		  "Also a type nothing is computed with has a size: a variable of it still has its place."
		  ((#( #void #label #function #metadata ) includes: type kind) not and: [ (llvm typeIsSized: aRef) ~= 0 ])
			  ifTrue: [
				  type
					  byteSize: (llvm abiSizeOf: aRef in: dataLayout);
					  alignment: (llvm abiAlignmentOf: aRef in: dataLayout) ].
		  type ]
]

{ #category : 'diagnostics' }
L2PBitcodeReader >> unsupported: aString type: aType [
	"Note what was met and go on with a placeholder, so that one run can report every case.
	The module compiler refuses a module that has such notes."

	module noteUnsupported: aString in: (currentFunction ifNil: [ 'a global' ] ifNotNil: [ currentFunction name ]).
	^ L2PUndef new
		  type: aType;
		  yourself
]

{ #category : 'building' }
L2PBitcodeReader >> valueAt: aRef [

	aRef = 0 ifTrue: [
		^ self unsupported: 'an operand that libLLVM answers as null' type: (L2PType kind: #other bits: nil) ].
	^ values at: aRef ifAbsent: [ values at: aRef put: (self constantAt: aRef) ]
]

{ #category : 'diagnostics' }
L2PBitcodeReader >> valueKindName: aNumber [
	"The names of LLVMValueKind in llvm-c/Core.h."

	^ #( 'an argument' 'a basic block' 'a memory use' 'a memory def' 'a memory phi' 'a function' 'a global alias' 'a global ifunc' 'a global variable' 'a block address' 'a constant expression' 'a constant array' 'a constant struct' 'a constant vector' 'undef' 'a zero aggregate' 'a constant data array' 'a constant data vector' 'a constant integer' 'a floating point constant' 'a null pointer' 'a token' 'metadata' 'inline assembly' 'an instruction' 'poison' 'a target type constant' 'a signed pointer' )
		  at: aNumber + 1
		  ifAbsent: [ 'of kind ' , aNumber printString ]
]

{ #category : 'constants' }
L2PBitcodeReader >> wideConstantAt: aRef type: aType [
	"The C API answers integer constants of at most 64 bits. A wider one is read from the
	way LLVM prints it: the type, a space, the signed decimal number."

	| text |
	text := self takeMessage: (llvm printValueToString: aRef).
	^ (text copyAfterLast: Character space) asInteger bitAnd: aType mask
]
