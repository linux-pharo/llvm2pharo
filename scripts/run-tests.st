"Run every SUnit test of llvm2pharo, print what failed, and exit with 0 only when all passed."
| classes suite result problems |
classes := (PackageOrganizer default packages
	select: [ :package | package name beginsWith: 'LLVM2Pharo' ])
	flatCollect: [ :package | package definedClasses select: [ :each | (each inheritsFrom: TestCase) and: [ each isAbstract not ] ] ].
suite := TestSuite named: 'LLVM2Pharo'.
(classes sorted: [ :a :b | a name <= b name ]) do: [ :each | suite addTests: each buildSuite tests ].
result := suite run.
problems := result failures asOrderedCollection , result errors asOrderedCollection.
problems do: [ :test |
	Stdio stdout nextPutAll: 'FAILED '; nextPutAll: test printString; lf.
	[ test runCase ]
		on: Exception
		do: [ :error |
			Stdio stdout nextPutAll: '  '; nextPutAll: error description; lf.
			(error signalerContext stack first: (8 min: error signalerContext stack size)) do: [ :context |
				Stdio stdout nextPutAll: '    '; nextPutAll: context printString; lf ] ] ].
Stdio stdout nextPutAll: result printString; lf; flush.
Smalltalk exit: (problems isEmpty ifTrue: [ 0 ] ifFalse: [ 1 ])
!
