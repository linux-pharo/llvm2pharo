"
I am the binding to libLLVM's C API (llvm-c). I only wrap what the bitcode reader needs.

Every LLVM reference (context, module, value, type, basic block, target data) is passed as a plain unsigned integer holding the address. LLVM references are opaque, so nothing is lost, and integers are cheap to compare and to use as dictionary keys.

Which libLLVM is opened is decided in one place, `L2PLibLLVM class >> libraryName`:
- the environment variable LLVM2PHARO_LIBLLVM, when set, names the library (a file name or a full path);
- otherwise the newest `libLLVM.so.<major>.1` that can be opened is used.

The library that reads a bitcode file must be as new as the compiler that wrote it, or newer. LLVM reads bitcode from older releases, but not from newer ones.
"
Class {
	#name : 'L2PLibLLVM',
	#superclass : 'FFILibrary',
	#classInstVars : [
		'libraryName'
	],
	#category : 'LLVM2Pharo-LLVM',
	#package : 'LLVM2Pharo-LLVM'
}

{ #category : 'library selection' }
L2PLibLLVM class >> canOpen: aLibraryName [

	^ [
	  (ExternalAddress loadSymbol: 'LLVMContextCreate' module: aLibraryName) notNil ]
		  on: Error
		  do: [ :error | false ]
]

{ #category : 'library selection' }
L2PLibLLVM class >> candidateLibraryNames [
	"Newest first. Distributions install the versioned name on the default library path."

	^ (30 to: 14 by: -1) collect: [ :major | 'libLLVM.so.' , major printString , '.1' ]
]

{ #category : 'library selection' }
L2PLibLLVM class >> environmentVariableName [

	^ 'LLVM2PHARO_LIBLLVM'
]

{ #category : 'library selection' }
L2PLibLLVM class >> libraryName [
	"The one place that decides which libLLVM is opened."

	^ libraryName ifNil: [ libraryName := self selectLibraryName ]
]

{ #category : 'library selection' }
L2PLibLLVM class >> libraryName: aString [
	"Force a library. Bindings that were already used keep their old library until `reset`."

	self reset.
	libraryName := aString
]

{ #category : 'library selection' }
L2PLibLLVM class >> reset [
	"Forget the selected library and the compiled calls, so the next call selects again."

	libraryName := nil.
	self methods do: [ :each | each recompile ].
	self class methods do: [ :each | each recompile ]
]

{ #category : 'library selection' }
L2PLibLLVM class >> selectLibraryName [

	(OSEnvironment current at: self environmentVariableName ifAbsent: [ nil ])
		ifNotNil: [ :forced | forced ifNotEmpty: [ ^ forced ] ].
	^ self candidateLibraryNames
		  detect: [ :each | self canOpen: each ]
		  ifNone: [
			  self error:
				  'No libLLVM found. Set ' , self environmentVariableName
				  , ' to the library file to use.' ]
]

{ #category : 'types' }
L2PLibLLVM >> abiAlignmentOf: aType in: aTargetData [

	^ self ffiCall: #( uint LLVMABIAlignmentOfType ( ulong aTargetData, ulong aType ) )
]

{ #category : 'types' }
L2PLibLLVM >> abiSizeOf: aType in: aTargetData [

	^ self ffiCall: #( ulonglong LLVMABISizeOfType ( ulong aTargetData, ulong aType ) )
]

{ #category : 'values' }
L2PLibLLVM >> aggregateElement: aConstant at: anIndex [

	^ self ffiCall: #( ulong LLVMGetAggregateElement ( ulong aConstant, uint anIndex ) )
]

{ #category : 'values' }
L2PLibLLVM >> aliasee: anAlias [

	^ self ffiCall: #( ulong LLVMAliasGetAliasee ( ulong anAlias ) )
]

{ #category : 'values' }
L2PLibLLVM >> alignmentOf: aGlobalOrInstruction [

	^ self ffiCall: #( uint LLVMGetAlignment ( ulong aGlobalOrInstruction ) )
]

{ #category : 'instructions' }
L2PLibLLVM >> allocatedType: anAlloca [

	^ self ffiCall: #( ulong LLVMGetAllocatedType ( ulong anAlloca ) )
]

{ #category : 'types' }
L2PLibLLVM >> arrayLength: aType [

	^ self ffiCall: #( ulonglong LLVMGetArrayLength2 ( ulong aType ) )
]

{ #category : 'instructions' }
L2PLibLLVM >> atomicBinaryOperation: anAtomicRMW [

	^ self ffiCall: #( int LLVMGetAtomicRMWBinOp ( ulong anAtomicRMW ) )
]

{ #category : 'values' }
L2PLibLLVM >> basicBlockAsValue: aBlock [

	^ self ffiCall: #( ulong LLVMBasicBlockAsValue ( ulong aBlock ) )
]

{ #category : 'instructions' }
L2PLibLLVM >> calledFunctionType: aCall [

	^ self ffiCall: #( ulong LLVMGetCalledFunctionType ( ulong aCall ) )
]

{ #category : 'instructions' }
L2PLibLLVM >> calledValue: aCall [

	^ self ffiCall: #( ulong LLVMGetCalledValue ( ulong aCall ) )
]

{ #category : 'values' }
L2PLibLLVM >> constBitCast: aConstant to: aType [

	^ self ffiCall: #( ulong LLVMConstBitCast ( ulong aConstant , ulong aType ) )
]

{ #category : 'values' }
L2PLibLLVM >> constIntSExtValue: aValue [

	^ self ffiCall: #( longlong LLVMConstIntGetSExtValue ( ulong aValue ) )
]

{ #category : 'values' }
L2PLibLLVM >> constIntZExtValue: aValue [

	^ self ffiCall: #( ulonglong LLVMConstIntGetZExtValue ( ulong aValue ) )
]

{ #category : 'values' }
L2PLibLLVM >> constOpcode: aValue [

	^ self ffiCall: #( int LLVMGetConstOpcode ( ulong aValue ) )
]

{ #category : 'modules' }
L2PLibLLVM >> contextCreate [

	^ self ffiCall: #( ulong LLVMContextCreate ( ) )
]

{ #category : 'modules' }
L2PLibLLVM >> contextDispose: aContext [

	^ self ffiCall: #( void LLVMContextDispose ( ulong aContext ) )
]

{ #category : 'modules' }
L2PLibLLVM >> contextSetDiagnosticHandler: aCallback in: aContext [

	^ self ffiCall: #( void LLVMContextSetDiagnosticHandler ( ulong aContext, FFICallback aCallback, ulong 0 ) )
]

{ #category : 'functions' }
L2PLibLLVM >> countBasicBlocks: aFunction [

	^ self ffiCall: #( uint LLVMCountBasicBlocks ( ulong aFunction ) )
]

{ #category : 'instructions' }
L2PLibLLVM >> countIncoming: aPhi [

	^ self ffiCall: #( uint LLVMCountIncoming ( ulong aPhi ) )
]

{ #category : 'types' }
L2PLibLLVM >> countParamTypes: aFunctionType [

	^ self ffiCall: #( uint LLVMCountParamTypes ( ulong aFunctionType ) )
]

{ #category : 'functions' }
L2PLibLLVM >> countParams: aFunction [

	^ self ffiCall: #( uint LLVMCountParams ( ulong aFunction ) )
]

{ #category : 'types' }
L2PLibLLVM >> countStructElementTypes: aType [

	^ self ffiCall: #( uint LLVMCountStructElementTypes ( ulong aType ) )
]

{ #category : 'modules' }
L2PLibLLVM >> createMemoryBufferWithContentsOfFile: aPath buffer: bufferHolder message: messageHolder [
	"Answer 0 on success. The holders are 8-byte ByteArrays that receive a reference."

	^ self ffiCall: #( int LLVMCreateMemoryBufferWithContentsOfFile ( String aPath, void * bufferHolder, void * messageHolder ) )
]

{ #category : 'modules' }
L2PLibLLVM >> createMemoryBufferWithCopyOf: aByteArray size: aSize name: aName [
	"Answer a memory buffer that holds its own copy of the bytes."

	^ self ffiCall: #( ulong LLVMCreateMemoryBufferWithMemoryRangeCopy ( void * aByteArray, size_t aSize, String aName ) )
]

{ #category : 'modules' }
L2PLibLLVM >> diagnosticDescription: aDiagnosticInfo [
	"The answer is a C string owned by the caller; see disposeMessage:."

	^ self ffiCall: #( ulong LLVMGetDiagInfoDescription ( ulong aDiagnosticInfo ) )
]

{ #category : 'modules' }
L2PLibLLVM >> disposeMemoryBuffer: aBuffer [

	^ self ffiCall: #( void LLVMDisposeMemoryBuffer ( ulong aBuffer ) )
]

{ #category : 'modules' }
L2PLibLLVM >> disposeMessage: aCString [

	^ self ffiCall: #( void LLVMDisposeMessage ( ulong aCString ) )
]

{ #category : 'modules' }
L2PLibLLVM >> disposeModule: aModule [

	^ self ffiCall: #( void LLVMDisposeModule ( ulong aModule ) )
]

{ #category : 'types' }
L2PLibLLVM >> elementType: aType [

	^ self ffiCall: #( ulong LLVMGetElementType ( ulong aType ) )
]

{ #category : 'instructions' }
L2PLibLLVM >> fcmpPredicate: anInstruction [

	^ self ffiCall: #( int LLVMGetFCmpPredicate ( ulong anInstruction ) )
]

{ #category : 'functions' }
L2PLibLLVM >> firstBasicBlock: aFunction [

	^ self ffiCall: #( ulong LLVMGetFirstBasicBlock ( ulong aFunction ) )
]

{ #category : 'modules' }
L2PLibLLVM >> firstFunction: aModule [

	^ self ffiCall: #( ulong LLVMGetFirstFunction ( ulong aModule ) )
]

{ #category : 'modules' }
L2PLibLLVM >> firstGlobal: aModule [

	^ self ffiCall: #( ulong LLVMGetFirstGlobal ( ulong aModule ) )
]

{ #category : 'modules' }
L2PLibLLVM >> firstGlobalAlias: aModule [

	^ self ffiCall: #( ulong LLVMGetFirstGlobalAlias ( ulong aModule ) )
]

{ #category : 'functions' }
L2PLibLLVM >> firstInstruction: aBlock [

	^ self ffiCall: #( ulong LLVMGetFirstInstruction ( ulong aBlock ) )
]

{ #category : 'instructions' }
L2PLibLLVM >> gepSourceElementType: aGep [

	^ self ffiCall: #( ulong LLVMGetGEPSourceElementType ( ulong aGep ) )
]

{ #category : 'types' }
L2PLibLLVM >> globalValueType: aGlobal [

	^ self ffiCall: #( ulong LLVMGlobalGetValueType ( ulong aGlobal ) )
]

{ #category : 'instructions' }
L2PLibLLVM >> icmpPredicate: anInstruction [

	^ self ffiCall: #( int LLVMGetICmpPredicate ( ulong anInstruction ) )
]

{ #category : 'instructions' }
L2PLibLLVM >> incomingBlock: aPhi at: anIndex [

	^ self ffiCall: #( ulong LLVMGetIncomingBlock ( ulong aPhi, uint anIndex ) )
]

{ #category : 'instructions' }
L2PLibLLVM >> incomingValue: aPhi at: anIndex [

	^ self ffiCall: #( ulong LLVMGetIncomingValue ( ulong aPhi, uint anIndex ) )
]

{ #category : 'instructions' }
L2PLibLLVM >> indices: anInstruction [
	"For extractvalue and insertvalue: the address of an array of unsigned, numIndices: long."

	^ self ffiCall: #( ulong LLVMGetIndices ( ulong anInstruction ) )
]

{ #category : 'values' }
L2PLibLLVM >> initializer: aGlobal [

	^ self ffiCall: #( ulong LLVMGetInitializer ( ulong aGlobal ) )
]

{ #category : 'values' }
L2PLibLLVM >> inlineAssemblyString: aValue length: lengthHolder [

	^ self ffiCall: #( String LLVMGetInlineAsmAsmString ( ulong aValue, void * lengthHolder ) )
]

{ #category : 'instructions' }
L2PLibLLVM >> instructionOpcode: anInstruction [

	^ self ffiCall: #( int LLVMGetInstructionOpcode ( ulong anInstruction ) )
]

{ #category : 'types' }
L2PLibLLVM >> intTypeInContext: aContext bits: anInteger [

	^ self ffiCall: #( ulong LLVMIntTypeInContext ( ulong aContext , uint anInteger ) )
]

{ #category : 'types' }
L2PLibLLVM >> intTypeWidth: aType [

	^ self ffiCall: #( uint LLVMGetIntTypeWidth ( ulong aType ) )
]

{ #category : 'values' }
L2PLibLLVM >> isDeclaration: aGlobal [

	^ self ffiCall: #( int LLVMIsDeclaration ( ulong aGlobal ) )
]

{ #category : 'types' }
L2PLibLLVM >> isFunctionVarArg: aFunctionType [

	^ self ffiCall: #( int LLVMIsFunctionVarArg ( ulong aFunctionType ) )
]

{ #category : 'values' }
L2PLibLLVM >> isThreadLocal: aGlobal [

	^ self ffiCall: #( int LLVMIsThreadLocal ( ulong aGlobal ) )
]

{ #category : 'values' }
L2PLibLLVM >> isGlobalConstant: aGlobal [

	^ self ffiCall: #( int LLVMIsGlobalConstant ( ulong aGlobal ) )
]

{ #category : 'modules' }
L2PLibLLVM >> majorVersion [

	| major |
	major := ByteArray new: 4.
	self versionMajor: major minor: (ByteArray new: 4) patch: (ByteArray new: 4).
	^ major uint32AtOffset: 0
]

{ #category : 'modules' }
L2PLibLLVM >> moduleDataLayout: aModule [

	^ self ffiCall: #( ulong LLVMGetModuleDataLayout ( ulong aModule ) )
]

{ #category : 'functions' }
L2PLibLLVM >> nextBasicBlock: aBlock [

	^ self ffiCall: #( ulong LLVMGetNextBasicBlock ( ulong aBlock ) )
]

{ #category : 'modules' }
L2PLibLLVM >> nextFunction: aFunction [

	^ self ffiCall: #( ulong LLVMGetNextFunction ( ulong aFunction ) )
]

{ #category : 'modules' }
L2PLibLLVM >> nextGlobal: aGlobal [

	^ self ffiCall: #( ulong LLVMGetNextGlobal ( ulong aGlobal ) )
]

{ #category : 'modules' }
L2PLibLLVM >> nextGlobalAlias: anAlias [

	^ self ffiCall: #( ulong LLVMGetNextGlobalAlias ( ulong anAlias ) )
]

{ #category : 'functions' }
L2PLibLLVM >> nextInstruction: anInstruction [

	^ self ffiCall: #( ulong LLVMGetNextInstruction ( ulong anInstruction ) )
]

{ #category : 'instructions' }
L2PLibLLVM >> numArgOperands: aCall [

	^ self ffiCall: #( uint LLVMGetNumArgOperands ( ulong aCall ) )
]

{ #category : 'instructions' }
L2PLibLLVM >> numIndices: anInstruction [

	^ self ffiCall: #( uint LLVMGetNumIndices ( ulong anInstruction ) )
]

{ #category : 'values' }
L2PLibLLVM >> numOperands: aValue [

	^ self ffiCall: #( int LLVMGetNumOperands ( ulong aValue ) )
]

{ #category : 'instructions' }
L2PLibLLVM >> numSuccessors: aTerminator [

	^ self ffiCall: #( uint LLVMGetNumSuccessors ( ulong aTerminator ) )
]

{ #category : 'types' }
L2PLibLLVM >> offsetOfElement: anIndex in: aStructType targetData: aTargetData [

	^ self ffiCall: #( ulonglong LLVMOffsetOfElement ( ulong aTargetData, ulong aStructType, uint anIndex ) )
]

{ #category : 'values' }
L2PLibLLVM >> operand: anIndex of: aValue [

	^ self ffiCall: #( ulong LLVMGetOperand ( ulong aValue, uint anIndex ) )
]

{ #category : 'functions' }
L2PLibLLVM >> param: anIndex of: aFunction [

	^ self ffiCall: #( ulong LLVMGetParam ( ulong aFunction, uint anIndex ) )
]

{ #category : 'modules' }
L2PLibLLVM >> parseBitcodeInContext: aContext buffer: aBuffer module: moduleHolder [
	"Answer 0 on success. The holder is an 8-byte ByteArray that receives the module."

	^ self ffiCall: #( int LLVMParseBitcodeInContext2 ( ulong aContext, ulong aBuffer, void * moduleHolder ) )
]

{ #category : 'types' }
L2PLibLLVM >> pointerSize: aTargetData [

	^ self ffiCall: #( uint LLVMPointerSize ( ulong aTargetData ) )
]

{ #category : 'values' }
L2PLibLLVM >> printValueToString: aValue [
	"The answer is a C string owned by the caller; see disposeMessage:. Only for constants:
	printing a value that belongs to no module (inline assembly) crashes the library."

	^ self ffiCall: #( ulong LLVMPrintValueToString ( ulong aValue ) )
]

{ #category : 'types' }
L2PLibLLVM >> returnType: aFunctionType [

	^ self ffiCall: #( ulong LLVMGetReturnType ( ulong aFunctionType ) )
]

{ #category : 'values' }
L2PLibLLVM >> sectionOf: aGlobal [
	"The name of the section the global was put in by its source, or nil."

	^ self ffiCall: #( String LLVMGetSection ( ulong aGlobal ) )
]

{ #category : 'types' }
L2PLibLLVM >> structElementType: anIndex of: aStructType [

	^ self ffiCall: #( ulong LLVMStructGetTypeAtIndex ( ulong aStructType, uint anIndex ) )
]

{ #category : 'instructions' }
L2PLibLLVM >> successor: anIndex of: aTerminator [

	^ self ffiCall: #( ulong LLVMGetSuccessor ( ulong aTerminator, uint anIndex ) )
]

{ #category : 'instructions' }
L2PLibLLVM >> switchCaseValue: anIndex of: aSwitch [
	"Only in libLLVM 22 and newer, where the case values are no longer operands. anIndex is
	the successor index: 1 for the first case."

	^ self ffiCall: #( ulong LLVMGetSwitchCaseValue ( ulong aSwitch, uint anIndex ) )
]

{ #category : 'modules' }
L2PLibLLVM >> targetTriple: aModule [

	^ self ffiCall: #( String LLVMGetTarget ( ulong aModule ) )
]

{ #category : 'types' }
L2PLibLLVM >> typeIsSized: aType [

	^ self ffiCall: #( int LLVMTypeIsSized ( ulong aType ) )
]

{ #category : 'types' }
L2PLibLLVM >> typeKind: aType [

	^ self ffiCall: #( int LLVMGetTypeKind ( ulong aType ) )
]

{ #category : 'values' }
L2PLibLLVM >> typeOf: aValue [

	^ self ffiCall: #( ulong LLVMTypeOf ( ulong aValue ) )
]

{ #category : 'accessing - platform' }
L2PLibLLVM >> unixLibraryName [

	^ self class libraryName
]

{ #category : 'values' }
L2PLibLLVM >> valueAsBasicBlock: aValue [

	^ self ffiCall: #( ulong LLVMValueAsBasicBlock ( ulong aValue ) )
]

{ #category : 'values' }
L2PLibLLVM >> valueKind: aValue [

	^ self ffiCall: #( int LLVMGetValueKind ( ulong aValue ) )
]

{ #category : 'values' }
L2PLibLLVM >> valueName: aValue [

	^ self ffiCall: #( String LLVMGetValueName ( ulong aValue ) )
]

{ #category : 'modules' }
L2PLibLLVM >> version [
	"Answer the version of the opened library, such as '21.1.8'."

	| major minor patch |
	major := ByteArray new: 4.
	minor := ByteArray new: 4.
	patch := ByteArray new: 4.
	self versionMajor: major minor: minor patch: patch.
	^ '.' join: ({ major. minor. patch } collect: [ :each | (each uint32AtOffset: 0) printString ])
]

{ #category : 'modules' }
L2PLibLLVM >> versionMajor: majorHolder minor: minorHolder patch: patchHolder [

	^ self ffiCall: #( void LLVMGetVersion ( void * majorHolder, void * minorHolder, void * patchHolder ) )
]
