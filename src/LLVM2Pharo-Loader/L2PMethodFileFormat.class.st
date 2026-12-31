"
I name the parts of a method file, the form in which a translated program travels from the image that translated it to an image that only runs it. L2PMethodFileWriter writes it and L2PMethodFileLoader reads it; both ask me, so that the two cannot drift apart.

A file is a header of 24 bytes, then sections, then the END. section.

The header is six numbers of four bytes each, low byte first, at fixed places, so that a reader that knows nothing else (such as the kernel deciding whether a file is an executable) can stop after it:

	 0   the letters LPMF
	 4   the version of the format
	 8   the kind of file. 0: a whole program with a linear memory of its own, in which every
	     address is fixed. 1: a program that can be placed, such as an executable: its
	     methods hold no address of its data, which is put wherever whoever loads it says,
	     for every running copy anew (L2PMachine class>>placeDataIn:at:)
	12   the size in bytes of the linear memory (kind 0), or of the program's data (kind 1)
	16   the alignment that data needs (kind 1); 0 for kind 0
	20   the address the data was laid out at (kind 1): what the addresses in MEMO and RELO
	     count from, and what a method adds the base of a running copy to; 0 for kind 0

After the header, all numbers are unsigned and written seven bits to a byte, low bits first, with the top bit set on every byte but the last (LEB128). A string is its length in bytes followed by UTF-8. A section is a tag of four ASCII letters, the length of its content in bytes, and the content. A reader that meets a tag it does not know stops and names it, unless the tag begins with a lower-case letter: such a section may be skipped.

	info   pairs of strings about where the file comes from (who wrote it, from what)
	MACH   the name of the class the program expects above it
	NEED   the selectors that class must understand, each with what it stands for
	MEMO   the bytes of the linear memory that are not zero: runs of (address, length, bytes)
	RELO   only in kind 1: where the data holds addresses of the program's own data, which
	       whoever places the data adds to how far it moved. The number of such 32-bit
	       words, then their addresses in rising order, the first as it is and every
	       other as the distance from the one before
	FUNC   the function table: the selector of function number 1, 2, 3, ...; an empty one
	       for a number that has no function
	NAME   for every function with a name in the source: the name, its selector, and the widths
	       in bits of its parameters and then of its result (0 where it is not an integer)
	CODE   the name of an instruction set, then the methods encoded for it
	END.   a checksum (Adler-32, four bytes) of every byte before this section

A method is its selector, the number of arguments, the number of temporaries (arguments included), whether it needs the large frame, the number of its primitive (0 for none), its literals, and its bytecode. The assembler gives a primitive to the shortest methods, those that only answer a constant, the receiver or one of its variables; the bytecode of such a method begins with the call of that primitive. A literal is one byte saying what it is, then: a non-negative integer, the magnitude of a negative integer, the text of a symbol, the text of a string, or the literals of an array. The two literals every Pharo method ends with (its selector and its class) are not in the file; the loader supplies them.

Every file has a CODE section for the portable instruction set, with all the methods: plain Sista V1, which every Pharo VM runs. A file may have further CODE sections for other instruction sets, holding the methods that are better encoded with them. A loader installs the portable methods and then replaces those for which the VM it runs on has something better. It skips the sections for instruction sets it does not have.
"
Class {
	#name : 'L2PMethodFileFormat',
	#superclass : 'Object',
	#category : 'LLVM2Pharo-Loader',
	#package : 'LLVM2Pharo-Loader'
}

{ #category : 'accessing' }
L2PMethodFileFormat class >> checksumOf: aByteArray upTo: anIndex [
	"Adler-32 of the first anIndex bytes. The sums are reduced only every few thousand bytes,
	which keeps them SmallIntegers and the loop short."

	| low high index stop |
	low := 1.
	high := 0.
	index := 1.
	[ index <= anIndex ] whileTrue: [
		stop := index + 5551 min: anIndex.
		index to: stop do: [ :each |
			low := low + (aByteArray at: each).
			high := high + low ].
		low := low \\ 65521.
		high := high \\ 65521.
		index := stop + 1 ].
	^ (high bitShift: 16) + low
]

{ #category : 'sections' }
L2PMethodFileFormat class >> codeTag [

	^ 'CODE'
]

{ #category : 'sections' }
L2PMethodFileFormat class >> endTag [

	^ 'END.'
]

{ #category : 'sections' }
L2PMethodFileFormat class >> functionTableTag [

	^ 'FUNC'
]

{ #category : 'accessing' }
L2PMethodFileFormat class >> headerSize [

	^ 24
]

{ #category : 'sections' }
L2PMethodFileFormat class >> infoTag [

	^ 'info'
]

{ #category : 'accessing' }
L2PMethodFileFormat class >> kindPlaceable [
	"A program whose data is placed when it is loaded; its methods hold no address of it."

	^ 1
]

{ #category : 'accessing' }
L2PMethodFileFormat class >> kindProgram [
	"A whole program with its own linear memory; every address in it is fixed."

	^ 0
]

{ #category : 'literals' }
L2PMethodFileFormat class >> literalArray [

	^ 4
]

{ #category : 'literals' }
L2PMethodFileFormat class >> literalNegativeInteger [

	^ 1
]

{ #category : 'literals' }
L2PMethodFileFormat class >> literalNonNegativeInteger [

	^ 0
]

{ #category : 'literals' }
L2PMethodFileFormat class >> literalString [

	^ 3
]

{ #category : 'literals' }
L2PMethodFileFormat class >> literalSymbol [

	^ 2
]

{ #category : 'sections' }
L2PMethodFileFormat class >> machineTag [

	^ 'MACH'
]

{ #category : 'accessing' }
L2PMethodFileFormat class >> magic [

	^ 'LPMF'
]

{ #category : 'sections' }
L2PMethodFileFormat class >> memoryTag [

	^ 'MEMO'
]

{ #category : 'sections' }
L2PMethodFileFormat class >> namesTag [

	^ 'NAME'
]

{ #category : 'accessing' }
L2PMethodFileFormat class >> portableInstructionSet [
	"Plain Sista V1 bytecode, as every Pharo VM runs it."

	^ 'sista-v1'
]

{ #category : 'sections' }
L2PMethodFileFormat class >> relocationsTag [

	^ 'RELO'
]

{ #category : 'sections' }
L2PMethodFileFormat class >> requiredSelectorsTag [

	^ 'NEED'
]

{ #category : 'accessing' }
L2PMethodFileFormat class >> trailerSize [
	"The bytes a Pharo method keeps after its bytecode. They are zero in a method that has no
	source text, as translated methods do."

	^ 5
]

{ #category : 'accessing' }
L2PMethodFileFormat class >> version [
	"Raised whenever a file written before the change could be read wrongly after it."

	^ 1
]
