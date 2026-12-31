"Load llvm2pharo from this checkout into the running image (the image is not saved)."

"Pharo 14 asks the VM for UUIDs, which needs VM 10.3.9 or newer, and Monticello wants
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
Metacello new
	baseline: 'LLVM2Pharo';
	repository: 'tonel://' , (OSEnvironment current at: 'LLVM2PHARO_ROOT') , '/src';
	load.
!
