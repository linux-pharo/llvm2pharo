"Translate the bitcode file named by LLVM2PHARO_BITCODE and keep the result in this image,
which scripts/save.sh then saves. Starting the saved image later costs no translation:
the class of the program is the global named by LLVM2PHARO_GLOBAL (default L2PProgram),
and `(Smalltalk at: #L2PProgram) new` is a machine ready to run.

  LLVM2PHARO_LAYOUT      layout rules (L2PModuleCompiler>>layoutFile:)
  LLVM2PHARO_MEMORY      size of the linear memory in bytes
  LLVM2PHARO_PRELOAD     a .st file to evaluate first, for example to define the host class
  LLVM2PHARO_SUPERCLASS  the name of the class to put under the program (default L2PMachine)

Functions that cannot be translated get a method that fails when called; they are listed."
| out environment setting compiler machineClass |
out := Stdio stdout.
environment := OSEnvironment current.
setting := [ :name | (environment at: name ifAbsent: [ '' ]) ifEmpty: [ nil ] ].
(setting value: 'LLVM2PHARO_PRELOAD') ifNotNil: [ :file | file asFileReference fileIn ].
compiler := L2PModuleCompiler new.
compiler stubUnsupported: true.
(setting value: 'LLVM2PHARO_LAYOUT') ifNotNil: [ :file | compiler layoutFile: file ].
(setting value: 'LLVM2PHARO_MEMORY') ifNotNil: [ :bytes | compiler memorySize: bytes asInteger ].
(setting value: 'LLVM2PHARO_SUPERCLASS') ifNotNil: [ :name | compiler machineSuperclass: (Smalltalk at: name asSymbol) ].
machineClass := compiler compile: (L2PBitcodeReader readFile: (environment at: 'LLVM2PHARO_BITCODE')).
Smalltalk at: ((setting value: 'LLVM2PHARO_GLOBAL') ifNil: [ 'L2PProgram' ]) asSymbol put: machineClass.
out nextPutAll: 'translated '; nextPutAll: machineClass methods size printString; nextPutAll: ' functions'; lf.
compiler partlyTranslatedFunctions do: [ :each |
	out nextPutAll: 'stops at an instruction: '; nextPutAll: each name; nextPutAll: '  ('; nextPutAll: (', ' join: (compiler reasonsFor: each)); nextPutAll: ')'; lf ].
compiler stubbedFunctions do: [ :each |
	out nextPutAll: 'not translated: '; nextPutAll: each name; nextPutAll: '  ('; nextPutAll: (', ' join: (compiler reasonsFor: each)); nextPutAll: ')'; lf ].
compiler hostHooks keysAndValuesDo: [ :selector :what | out nextPutAll: 'left to the host: '; nextPutAll: selector; nextPutAll: '  '; nextPutAll: (what copyReplaceAll: String lf with: ' '); lf ].
out flush.
!
