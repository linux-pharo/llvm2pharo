"In a minimal image: load the loader (the packages LLVM2Pharo-Runtime and LLVM2Pharo-Loader,
which need neither the FFI nor LLVM), load the program from a method file, and keep its
class as a global. scripts/method-file-image.sh then saves the image.

The settings are in the global L2PSettings (scripts/minimal.sh), which is removed again:
  ROOT         this checkout
  METHOD_FILE  the method file
  PRELOAD      a .st file to evaluate first, for example to define the host class
               (LLVM2PHARO_PRELOAD of the shell script)
  SUPERCLASS   the name of the class to put above the program; default: the one the file
               names (LLVM2PHARO_SUPERCLASS)
  GLOBAL       the name of the global; default L2PProgram (LLVM2PHARO_GLOBAL)
  LENIENT      when not empty, load although the class above the program lacks selectors
               it needs, and list them (LLVM2PHARO_LENIENT)"
| out settings setting loading reading loader machineClass |
out := Stdio stdout.
settings := Smalltalk at: #L2PSettings.
Smalltalk globals removeKey: #L2PSettings.
setting := [ :name | (settings at: name ifAbsent: [ '' ]) ifEmpty: [ nil ] ].
"See scripts/load.st: a VM older than 10.3.9 cannot make the UUIDs that loading packages asks for."
[ UUID new ]
	on: Error
	do: [ :error |
		ByteArray
			compile: 'generateUUIDInPlace
	"Fallback installed by llvm2pharo (scripts/method-file-image.st) for VMs without primitiveMakeUUID."

	| random |
	random := Random new.
	1 to: self size do: [ :index | self at: index put: (random nextInteger: 256) - 1 ]'
			classified: '*OldVMFallback' ].
loading := [
           [
           Metacello new
	           baseline: 'LLVM2Pharo';
	           repository: 'tonel://' , (settings at: 'ROOT') , '/src';
	           load: 'run' ]
	           on: MetacelloNotification
	           do: [ :notification | notification resume ] ] timeToRun.
(setting value: 'PRELOAD') ifNotNil: [ :file | file asFileReference fileIn ].
loader := (Smalltalk at: #L2PMethodFileLoader) new.
(setting value: 'SUPERCLASS') ifNotNil: [ :name | loader superclass: (Smalltalk at: name asSymbol) ].
loader acceptMissingSelectors: (setting value: 'LENIENT') notNil.
reading := [
           machineClass := [ loader loadFile: (settings at: 'METHOD_FILE') ]
	                           on: (Smalltalk at: #L2PMethodFileError)
	                           do: [ :error |
		                           out nextPutAll: 'cannot load the method file: '; nextPutAll: error messageText; lf; flush.
		                           Smalltalk exit: 2 ] ] timeToRun.
Smalltalk at: ((setting value: 'GLOBAL') ifNil: [ 'L2PProgram' ]) asSymbol put: machineClass.
out
	nextPutAll: 'loader      '; nextPutAll: loading asMilliSeconds printString; nextPutAll: ' ms to load its two packages'; lf;
	nextPutAll: 'functions   '; nextPutAll: machineClass methods size printString; lf;
	nextPutAll: 'memory      '; nextPutAll: machineClass initialMemory size printString; nextPutAll: ' bytes'; lf;
	nextPutAll: 'loading     '; nextPutAll: reading asMilliSeconds printString; nextPutAll: ' ms'; lf.
loader missingSelectors do: [ :each |
	out nextPutAll: 'missing     '; nextPutAll: each; nextPutAll: '  '; nextPutAll: ((loader descriptionOfRequired: each) copyReplaceAll: String lf with: ' '); lf ].
loader information keys asSortedCollection do: [ :key |
	out nextPutAll: 'from        '; nextPutAll: key; nextPutAll: ' '; nextPutAll: (loader information at: key); lf ].
out flush.
!
