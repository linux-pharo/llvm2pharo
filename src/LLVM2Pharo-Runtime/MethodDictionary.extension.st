Extension { #name : 'MethodDictionary' }

{ #category : '*LLVM2Pharo-Runtime' }
MethodDictionary >> at: aSelector putWithoutFlushingCache: aMethod [
	"Like at:put:, but the VM is not told (Symbol>>flushCache). Only for a dictionary that is
	not the method dictionary of a class yet: no lookup can have found anything in it.

	Telling the VM makes it visit every method it holds machine code for, to find the sends
	of the selector it has linked. For the methods of a kernel, one at a time, that was a
	quarter of the time it takes to translate one.

	The dictionary must have room for the method (MethodDictionary class>>new:): growing
	tells the VM about all methods again."

	| index |
	index := self findElementOrNil: aSelector.
	(self basicAt: index) ifNil: [
		tally := tally + 1.
		self basicAt: index put: aSelector ].
	array at: index put: aMethod.
	^ aMethod
]
