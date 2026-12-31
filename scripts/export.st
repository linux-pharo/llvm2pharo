"Write the loaded llvm2pharo packages back to the directory named by LLVM2PHARO_EXPORT in
canonical Tonel, to compare with src/ (hand edits should match what Pharo itself writes)."
| directory |
directory := (OSEnvironment current at: 'LLVM2PHARO_EXPORT') asFileReference.
directory ensureDeleteAll; ensureCreateDirectory.
(PackageOrganizer default packages select: [ :package |
	(package name beginsWith: 'LLVM2Pharo') or: [ package name = 'BaselineOfLLVM2Pharo' ] ])
	do: [ :package |
		(TonelWriter on: directory) writeSnapshot: (MCPackage named: package name) snapshot ].
Smalltalk exit: 0
!
