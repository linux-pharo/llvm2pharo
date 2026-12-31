"Translate the bitcode file named by LLVM2PHARO_BITCODE and write the program to the method
file named by LLVM2PHARO_METHOD_FILE. Prints how many functions there are, how long the
translation and the writing took, and how large the file is.

  LLVM2PHARO_LAYOUT      layout rules (L2PModuleCompiler>>layoutFile:)
  LLVM2PHARO_MEMORY      size of the linear memory in bytes
  LLVM2PHARO_PRELOAD     a .st file to evaluate first, for example to define the host class
  LLVM2PHARO_SUPERCLASS  the name of the class to put above the program (default L2PMachine)
  LLVM2PHARO_STRICT      when set, stop at the first thing that cannot be translated
  LLVM2PHARO_PLACEABLE   when set, translate a program whose data is placed when it is loaded
                         (L2PModuleCompiler>>relativeData:), laid out from 0; the file is of kind 1

Without LLVM2PHARO_STRICT, an instruction that cannot be translated becomes a stop in its
place, and a function that cannot be translated as a whole gets a method that fails when
called; both kinds of function are listed, with what could not be translated."
| out environment setting compiler machineClass translating writing size bitcode |
out := Stdio stdout.
environment := OSEnvironment current.
setting := [ :name | (environment at: name ifAbsent: [ '' ]) ifEmpty: [ nil ] ].
(setting value: 'LLVM2PHARO_PRELOAD') ifNotNil: [ :file | file asFileReference fileIn ].
compiler := L2PModuleCompiler new.
compiler stubUnsupported: (setting value: 'LLVM2PHARO_STRICT') isNil.
(setting value: 'LLVM2PHARO_LAYOUT') ifNotNil: [ :file | compiler layoutFile: file ].
(setting value: 'LLVM2PHARO_MEMORY') ifNotNil: [ :bytes | compiler memorySize: bytes asInteger ].
(setting value: 'LLVM2PHARO_PLACEABLE') ifNotNil: [
	compiler
		relativeData: true;
		firstDataAddress: 0 ].
(setting value: 'LLVM2PHARO_SUPERCLASS') ifNotNil: [ :name | compiler machineSuperclass: (Smalltalk at: name asSymbol) ].
bitcode := environment at: 'LLVM2PHARO_BITCODE'.
translating := [
               machineClass := [ compiler compile: (L2PBitcodeReader readFile: bitcode) ]
	                               on: L2PUnsupported , L2PReadError
	                               do: [ :error |
		                               out nextPutAll: error messageText; lf; flush.
		                               Smalltalk exit: 2 ] ] timeToRun.
writing := [
           size := L2PMethodFileWriter new
	                   information: (Dictionary new
			                    at: 'producer' put: 'llvm2pharo';
			                    at: 'source' put: bitcode asFileReference basename;
			                    at: 'pharo' put: SystemVersion current build printString;
			                    yourself);
	                   write: machineClass toFile: (environment at: 'LLVM2PHARO_METHOD_FILE') ] timeToRun.
out
	nextPutAll: 'functions   '; nextPutAll: machineClass methods size printString; lf;
	nextPutAll: 'memory      '; nextPutAll: machineClass memorySize printString; nextPutAll: ' bytes'; lf.
machineClass canBePlaced ifTrue: [
	out
		nextPutAll: 'data        '; nextPutAll: machineClass dataSize printString; nextPutAll: ' bytes, placed when loaded; ';
		nextPutAll: machineClass dataRelocations size printString; nextPutAll: ' words of it hold addresses'; lf ].
out
	nextPutAll: 'translating '; nextPutAll: translating asMilliSeconds printString; nextPutAll: ' ms'; lf;
	nextPutAll: 'writing     '; nextPutAll: writing asMilliSeconds printString; nextPutAll: ' ms'; lf;
	nextPutAll: 'file        '; nextPutAll: size printString; nextPutAll: ' bytes'; lf.
compiler partlyTranslatedFunctions do: [ :each |
	out nextPutAll: 'stops at an instruction: '; nextPutAll: each name; nextPutAll: '  ('; nextPutAll: (', ' join: (compiler reasonsFor: each)); nextPutAll: ')'; lf ].
compiler stubbedFunctions do: [ :each |
	out nextPutAll: 'not translated: '; nextPutAll: each name; nextPutAll: '  ('; nextPutAll: (', ' join: (compiler reasonsFor: each)); nextPutAll: ')'; lf ].
compiler hostHooks keysAndValuesDo: [ :selector :what | out nextPutAll: 'left to the host: '; nextPutAll: selector; nextPutAll: '  '; nextPutAll: (what copyReplaceAll: String lf with: ' '); lf ].
out flush.
Smalltalk exit: 0
!
