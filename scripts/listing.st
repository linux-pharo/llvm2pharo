"Print the functions, blocks and instructions of the bitcode file named by LLVM2PHARO_INPUT."
[ Stdio stdout
	nextPutAll: ((L2PBitcodeReader readFile: (OSEnvironment current at: 'LLVM2PHARO_INPUT')) listing copyReplaceAll: String cr with: String lf);
	flush.
  Smalltalk exit: 0 ]
	on: Error
	do: [ :error |
		Stdio stderr nextPutAll: error description; lf; flush.
		Smalltalk exit: 1 ]
!
