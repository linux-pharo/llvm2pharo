"Load llvm2pharo from this checkout into the running image (the image is not saved)."

"What the reader makes of a module lives until the whole module is compiled. The VM's collector
of young objects moves most of it from one survivor space to the other every time it runs: when
more than nine tenths of the space are full it gives only the oldest tenth to old space. Parameter
6 is how much stays; with 0 all of it goes at once. The VM does not keep this in a saved image."
Smalltalk vm parameterAt: 6 put: 0.
!

"Say so when the image is not the build this project is tested with (scripts/pharo-version)."
(OSEnvironment current at: 'LLVM2PHARO_PHARO_BUILD' ifAbsent: [ nil ]) ifNotNil: [ :expected |
	SystemVersion current build printString = expected ifFalse: [
		Stdio stderr
			nextPutAll: 'warning: this image is Pharo build ';
			nextPutAll: SystemVersion current build printString;
			nextPutAll: ', llvm2pharo is tested with build ';
			nextPutAll: expected;
			lf;
			flush ] ].
!

"Pharo asks the VM for UUIDs, which needs VM 10.3.9 or newer, and Monticello wants
one UUID for every package it loads. The newest prebuilt VM for Linux aarch64 is 10.2.1.
On such a VM, give this unsaved image a fallback made of random bytes."
[ UUID new ]
	on: Error
	do: [ :error |
		ByteArray
			compile: 'generateUUIDInPlace
	"Fallback installed by llvm2pharo (scripts/load.st) for VMs without primitiveMakeUUID."

	| random |
	random := Random new.
	1 to: self size do: [ :index | self at: index put: (random nextInteger: 256) - 1 ]'
			classified: '*OldVMFallback' ].
!
[
Metacello new
	baseline: 'LLVM2Pharo';
	repository: 'tonel://' , (OSEnvironment current at: 'LLVM2PHARO_ROOT') , '/src';
	load ]
	on: MetacelloNotification
	do: [ :notification | notification resume ].
!
