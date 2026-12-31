"
I load llvm2pharo: a tool that reads LLVM bitcode and turns its functions into Pharo methods.
"
Class {
	#name : 'BaselineOfLLVM2Pharo',
	#superclass : 'BaselineOf',
	#category : 'BaselineOfLLVM2Pharo',
	#package : 'BaselineOfLLVM2Pharo'
}

{ #category : 'baselines' }
BaselineOfLLVM2Pharo >> baseline: spec [

	<baseline>
	spec for: #common do: [
		spec
			package: 'LLVM2Pharo-LLVM';
			package: 'LLVM2Pharo-IR' with: [ spec requires: #( 'LLVM2Pharo-LLVM' ) ];
			package: 'LLVM2Pharo-Runtime';
			package: 'LLVM2Pharo-Compiler' with: [ spec requires: #( 'LLVM2Pharo-IR' 'LLVM2Pharo-Runtime' ) ];
			package: 'LLVM2Pharo-Loader' with: [ spec requires: #( 'LLVM2Pharo-Runtime' ) ];
			package: 'LLVM2Pharo-MethodFile' with: [ spec requires: #( 'LLVM2Pharo-Loader' ) ];
			package: 'LLVM2Pharo-Tests' with: [ spec requires: #( 'LLVM2Pharo-Compiler' 'LLVM2Pharo-MethodFile' ) ].
		spec
			group: 'default' with: #( 'core' 'LLVM2Pharo-Tests' );
			group: 'core' with: #( 'LLVM2Pharo-Compiler' 'LLVM2Pharo-MethodFile' );
			group: 'runtime' with: #( 'LLVM2Pharo-Runtime' );
			group: 'run' with: #( 'LLVM2Pharo-Loader' ) ]
]
