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
			package: 'LLVM2Pharo-Tests' with: [ spec requires: #( 'LLVM2Pharo-IR' ) ].
		spec
			group: 'default' with: #( 'LLVM2Pharo-IR' 'LLVM2Pharo-Tests' );
			group: 'core' with: #( 'LLVM2Pharo-IR' ) ]
]
