"
I am the floating point of the machine that translated functions run on. L2PMachine is my subclass; translated code sends my messages to self, one for each floating-point instruction or intrinsic.

A float or a double is kept between instructions as the integer its bits make, in the form translated code keeps an integer of that width in: 32 bits unsigned, 64 bits signed. Loading, storing, passing and selecting a value therefore never touches its bits, whatever they are. Only here, where something is computed, is a Pharo Float made of them, and the result is turned back into bits. Every message says the width of its values, 32 or 64.

The arithmetic is IEEE 754 with rounding to the nearest, ties to even. A 32-bit result is computed in 64 bits and rounded to 32, which is the correctly rounded result for the four operations and the square root. What the processor cannot be asked for is computed exactly with integers and rounded once (round:magnitude:exponent:width:): the fused multiply-add, the remainder and the conversion of a large integer. There are no other rounding modes and no exception flags.

Where an operand is a NaN, the result is chosen here and not by the virtual machine, whose compiled primitives may swap the operands of an addition: it is the NaN the processor underneath would answer, which is told by the NaN it makes itself (see hostPrefersSignalingNaN).
"
Class {
	#name : 'L2PFloatingPoint',
	#superclass : 'Object',
	#category : 'LLVM2Pharo-Runtime',
	#package : 'LLVM2Pharo-Runtime'
}

{ #category : 'floating point - bits' }
L2PFloatingPoint >> bitsOf: aFloat width: aWidth [
	"The bits of a Float in the kept form. A width of 32 rounds it to a float first: the
	processor does that when it stores one."

	| high bytes |
	aWidth = 32 ifTrue: [
		bytes := ByteArray new: 4.
		bytes float32AtOffset: 0 put: aFloat.
		^ bytes uint32AtOffset: 0 ].
	high := aFloat basicAt: 1.
	high >= 16r80000000 ifTrue: [ high := high - 16r100000000 ].
	^ (high bitShift: 32) + (aFloat basicAt: 2)
]

{ #category : 'floating point - NaN' }
L2PFloatingPoint >> defaultNaN: aWidth [
	"The NaN the processor answers for an operation without a result, such as infinity minus
	infinity: its sign is set on x86 and clear on aarch64."

	^ self bitsOf: Float infinity - Float infinity width: aWidth
]

{ #category : 'floating point - bits' }
L2PFloatingPoint >> exponentOfSmallest: aWidth [
	"The power of two of the lowest bit of a subnormal number."

	^ aWidth = 32 ifTrue: [ -149 ] ifFalse: [ -1074 ]
]

{ #category : 'floating point - sign' }
L2PFloatingPoint >> floatAbs: a width: aWidth [
	"The bits without the sign."

	^ a bitAnd: (aWidth = 32 ifTrue: [ 16r7FFFFFFF ] ifFalse: [ 16r7FFFFFFFFFFFFFFF ])
]

{ #category : 'floating point - arithmetic' }
L2PFloatingPoint >> floatAdd: a with: b width: aWidth [

	| x y |
	x := self floatOf: a width: aWidth.
	y := self floatOf: b width: aWidth.
	(x isNaN or: [ y isNaN ]) ifTrue: [ ^ self nanAmong: { a. b } width: aWidth ].
	^ self bitsOf: x + y width: aWidth
]

{ #category : 'floating point - rounding' }
L2PFloatingPoint >> floatCeiling: a width: aWidth [

	^ self floatToIntegral: a width: aWidth by: [ :whole :fraction |
		  fraction > 0.0 ifTrue: [ whole + 1 ] ifFalse: [ whole ] ]
]

{ #category : 'floating point - comparing' }
L2PFloatingPoint >> floatClass: a matches: aMask width: aWidth [
	"llvm.is.fpclass: whether the value is of one of the classes whose bits are set in the
	mask: signaling NaN, quiet NaN, then negative infinity, normal, subnormal and zero, then
	positive zero, subnormal, normal and infinity."

	| magnitude rank class |
	(self isNaNBits: a width: aWidth) ifTrue: [
		^ (aMask bitAnd: ((self isSignalingNaNBits: a width: aWidth) ifTrue: [ 1 ] ifFalse: [ 2 ])) ~= 0 ].
	magnitude := self floatAbs: a width: aWidth.
	"Zero 0, subnormal 1, normal 2, infinity 3."
	rank := magnitude = 0
		        ifTrue: [ 0 ]
		        ifFalse: [
			        magnitude < (1 bitShift: (self precisionOf: aWidth) - 1)
				        ifTrue: [ 1 ]
				        ifFalse: [
					        magnitude = (self infinityBits: aWidth)
						        ifTrue: [ 3 ]
						        ifFalse: [ 2 ] ] ].
	class := (self isNegativeBits: a width: aWidth)
		         ifTrue: [ 5 - rank ]
		         ifFalse: [ 6 + rank ].
	^ (aMask bitAnd: (1 bitShift: class)) ~= 0
]

{ #category : 'floating point - comparing' }
L2PFloatingPoint >> floatCompare: a with: b mask: aMask width: aWidth [
	"fcmp. The number of an LLVM predicate is the set of relations for which it holds: 1
	equal, 2 greater, 4 less, 8 unordered."

	| x y relation |
	x := self floatOf: a width: aWidth.
	y := self floatOf: b width: aWidth.
	relation := (x isNaN or: [ y isNaN ])
		            ifTrue: [ 8 ]
		            ifFalse: [
			            x < y
				            ifTrue: [ 4 ]
				            ifFalse: [
					            x > y
						            ifTrue: [ 2 ]
						            ifFalse: [ 1 ] ] ].
	^ (aMask bitAnd: relation) ~= 0
]

{ #category : 'floating point - converting' }
L2PFloatingPoint >> floatConvert: a from: aWidth to: anotherWidth [
	"fpext and fptrunc: the processor converts, rounding when it narrows, and makes a NaN
	quiet, keeping the high bits of its fraction."

	^ self bitsOf: (self floatOf: a width: aWidth) width: anotherWidth
]

{ #category : 'floating point - sign' }
L2PFloatingPoint >> floatCopySign: a with: b width: aWidth [
	"The magnitude of a with the sign of b."

	| magnitude |
	magnitude := self floatAbs: a width: aWidth.
	^ (self isNegativeBits: b width: aWidth)
		  ifTrue: [ self floatNegate: magnitude width: aWidth ]
		  ifFalse: [ magnitude ]
]

{ #category : 'floating point - arithmetic' }
L2PFloatingPoint >> floatDivide: a with: b width: aWidth [
	"The primitive of Float refuses to divide by zero, which IEEE 754 does not."

	| x y quotient |
	x := self floatOf: a width: aWidth.
	y := self floatOf: b width: aWidth.
	(x isNaN or: [ y isNaN ]) ifTrue: [ ^ self nanAmong: { a. b } width: aWidth ].
	y = 0.0 ifFalse: [ ^ self bitsOf: x / y width: aWidth ].
	x = 0.0 ifTrue: [ ^ self defaultNaN: aWidth ].
	quotient := self infinityBits: aWidth.
	^ (self isNegativeBits: a width: aWidth) == (self isNegativeBits: b width: aWidth)
		  ifTrue: [ quotient ]
		  ifFalse: [ self floatNegate: quotient width: aWidth ]
]

{ #category : 'floating point - rounding' }
L2PFloatingPoint >> floatFloor: a width: aWidth [

	^ self floatToIntegral: a width: aWidth by: [ :whole :fraction |
		  fraction < 0.0 ifTrue: [ whole - 1 ] ifFalse: [ whole ] ]
]

{ #category : 'floating point - converting' }
L2PFloatingPoint >> floatFromInteger: anInteger width: aWidth [
	"sitofp and uitofp; the caller reads the integer as signed or unsigned. A large one is
	rounded here, once."

	anInteger = 0 ifTrue: [ ^ 0 ].
	anInteger abs highBit <= (self precisionOf: aWidth) ifTrue: [ ^ self bitsOf: anInteger asFloat width: aWidth ].
	^ self round: anInteger < 0 magnitude: anInteger abs exponent: 0 width: aWidth
]

{ #category : 'floating point - arithmetic' }
L2PFloatingPoint >> floatFusedMultiply: a with: b add: c width: aWidth [
	"a * b + c with one rounding."

	| productNegative cNegative left right product addend exponent sum |
	((self isNaNBits: a width: aWidth) or: [ (self isNaNBits: b width: aWidth) or: [ self isNaNBits: c width: aWidth ] ]) ifTrue: [
		"x86 takes the operands in order, aarch64 the addend first."
		^ self nanAmong: (self hostPrefersSignalingNaN ifTrue: [ { c. a. b } ] ifFalse: [ { a. b. c } ]) width: aWidth ].
	productNegative := (self isNegativeBits: a width: aWidth) ~~ (self isNegativeBits: b width: aWidth).
	cNegative := self isNegativeBits: c width: aWidth.
	((self isInfinityBits: a width: aWidth) or: [ self isInfinityBits: b width: aWidth ]) ifTrue: [
		| infinity |
		((self floatAbs: a width: aWidth) = 0 or: [ (self floatAbs: b width: aWidth) = 0 ]) ifTrue: [
			^ self defaultNaN: aWidth ].
		((self isInfinityBits: c width: aWidth) and: [ cNegative ~~ productNegative ]) ifTrue: [ ^ self defaultNaN: aWidth ].
		infinity := self infinityBits: aWidth.
		^ productNegative
			  ifTrue: [ self floatNegate: infinity width: aWidth ]
			  ifFalse: [ infinity ] ].
	(self isInfinityBits: c width: aWidth) ifTrue: [ ^ c ].
	left := self significandAndExponentOf: a width: aWidth.
	right := self significandAndExponentOf: b width: aWidth.
	addend := self significandAndExponentOf: c width: aWidth.
	product := left first * right first.
	exponent := left second + right second min: addend second.
	productNegative ifTrue: [ product := product negated ].
	sum := (product bitShift: left second + right second - exponent)
	       + ((cNegative ifTrue: [ addend first negated ] ifFalse: [ addend first ]) bitShift: addend second - exponent).
	"An exact zero is negative only when both of its parts are."
	sum = 0 ifTrue: [
		^ (productNegative and: [ cNegative ])
			  ifTrue: [ self floatNegate: 0 width: aWidth ]
			  ifFalse: [ 0 ] ].
	^ self round: sum < 0 magnitude: sum abs exponent: exponent width: aWidth
]

{ #category : 'floating point - comparing' }
L2PFloatingPoint >> floatMaximum: a with: b width: aWidth [
	"llvm.maxnum: a NaN loses to a number, and +0 is above -0."

	| x y |
	x := self floatOf: a width: aWidth.
	y := self floatOf: b width: aWidth.
	x isNaN ifTrue: [
		^ y isNaN
			  ifTrue: [ self nanAmong: { a. b } width: aWidth ]
			  ifFalse: [ b ] ].
	y isNaN ifTrue: [ ^ a ].
	x = y ifTrue: [ ^ (self isNegativeBits: a width: aWidth) ifTrue: [ b ] ifFalse: [ a ] ].
	^ x > y ifTrue: [ a ] ifFalse: [ b ]
]

{ #category : 'floating point - comparing' }
L2PFloatingPoint >> floatMinimum: a with: b width: aWidth [
	"llvm.minnum: a NaN loses to a number, and -0 is below +0."

	| x y |
	x := self floatOf: a width: aWidth.
	y := self floatOf: b width: aWidth.
	x isNaN ifTrue: [
		^ y isNaN
			  ifTrue: [ self nanAmong: { a. b } width: aWidth ]
			  ifFalse: [ b ] ].
	y isNaN ifTrue: [ ^ a ].
	x = y ifTrue: [ ^ (self isNegativeBits: a width: aWidth) ifTrue: [ a ] ifFalse: [ b ] ].
	^ x < y ifTrue: [ a ] ifFalse: [ b ]
]

{ #category : 'floating point - arithmetic' }
L2PFloatingPoint >> floatMultiply: a with: b width: aWidth [

	| x y |
	x := self floatOf: a width: aWidth.
	y := self floatOf: b width: aWidth.
	(x isNaN or: [ y isNaN ]) ifTrue: [ ^ self nanAmong: { a. b } width: aWidth ].
	^ self bitsOf: x * y width: aWidth
]

{ #category : 'floating point - sign' }
L2PFloatingPoint >> floatNegate: a width: aWidth [
	"Flip the sign bit. A 64-bit value is kept signed, where that bit is also every bit
	above it."

	^ a bitXor: (aWidth = 32 ifTrue: [ 16r80000000 ] ifFalse: [ -9223372036854775808 ])
]

{ #category : 'floating point - bits' }
L2PFloatingPoint >> floatOf: bits width: aWidth [
	"The Float with these bits. A 32-bit one is widened by the processor, which also makes a
	signaling NaN quiet."

	| bytes |
	aWidth = 32 ifTrue: [
		bytes := ByteArray new: 4.
		bytes uint32AtOffset: 0 put: bits.
		^ bytes float32AtOffset: 0 ].
	^ (BoxedFloat64 basicNew: 2)
		  basicAt: 1 put: ((bits bitShift: -32) bitAnd: 16rFFFFFFFF);
		  basicAt: 2 put: (bits bitAnd: 16rFFFFFFFF);
		  yourself
]

{ #category : 'floating point - arithmetic' }
L2PFloatingPoint >> floatRemainder: a with: b width: aWidth [
	"fmod: a - n * b where n is a / b cut towards zero, computed exactly. The result has the
	sign of a."

	| left right exponent remainder |
	((self isNaNBits: a width: aWidth) or: [ self isNaNBits: b width: aWidth ]) ifTrue: [
		^ self nanAmong: { a. b } width: aWidth ].
	((self isInfinityBits: a width: aWidth) or: [ (self floatAbs: b width: aWidth) = 0 ]) ifTrue: [
		^ self defaultNaN: aWidth ].
	(self isInfinityBits: b width: aWidth) ifTrue: [ ^ a ].
	left := self significandAndExponentOf: a width: aWidth.
	right := self significandAndExponentOf: b width: aWidth.
	exponent := left second min: right second.
	remainder := (left first bitShift: left second - exponent) rem: (right first bitShift: right second - exponent).
	remainder = 0 ifTrue: [
		^ (self isNegativeBits: a width: aWidth)
			  ifTrue: [ self floatNegate: 0 width: aWidth ]
			  ifFalse: [ 0 ] ].
	^ self round: (self isNegativeBits: a width: aWidth) magnitude: remainder exponent: exponent width: aWidth
]

{ #category : 'floating point - rounding' }
L2PFloatingPoint >> floatRint: a width: aWidth [
	"To the nearest integer, a tie to the even one: llvm.rint, llvm.nearbyint and
	llvm.roundeven, with the one rounding mode there is."

	^ self floatToIntegral: a width: aWidth by: [ :whole :fraction |
		  (fraction abs > 0.5 or: [ fraction abs = 0.5 and: [ whole odd ] ])
			  ifTrue: [ whole + fraction sign asInteger ]
			  ifFalse: [ whole ] ]
]

{ #category : 'floating point - rounding' }
L2PFloatingPoint >> floatRound: a width: aWidth [
	"To the nearest integer, a tie away from zero: llvm.round."

	^ self floatToIntegral: a width: aWidth by: [ :whole :fraction |
		  fraction abs >= 0.5
			  ifTrue: [ whole + fraction sign asInteger ]
			  ifFalse: [ whole ] ]
]

{ #category : 'floating point - arithmetic' }
L2PFloatingPoint >> floatSqrt: a width: aWidth [

	| x |
	x := self floatOf: a width: aWidth.
	x isNaN ifTrue: [ ^ self quietNaN: a width: aWidth ].
	x < 0.0 ifTrue: [ ^ self defaultNaN: aWidth ].
	"Either zero is its own root."
	x = 0.0 ifTrue: [ ^ a ].
	^ self bitsOf: x sqrt width: aWidth
]

{ #category : 'floating point - arithmetic' }
L2PFloatingPoint >> floatSubtract: a with: b width: aWidth [

	| x y |
	x := self floatOf: a width: aWidth.
	y := self floatOf: b width: aWidth.
	(x isNaN or: [ y isNaN ]) ifTrue: [ ^ self nanAmong: { a. b } width: aWidth ].
	^ self bitsOf: x - y width: aWidth
]

{ #category : 'floating point - rounding' }
L2PFloatingPoint >> floatToIntegral: a width: aWidth by: aBlock [
	"The value rounded to an integer that is still a float. aBlock gets the integer part and
	the fraction, both exact, and answers the integer. A result of zero keeps the sign of the
	value. From 2^52 on every number is an integer already, and so is infinity."

	| x whole result |
	x := self floatOf: a width: aWidth.
	x isNaN ifTrue: [ ^ self quietNaN: a width: aWidth ].
	x abs >= 4503599627370496.0 ifTrue: [ ^ a ].
	whole := x truncated.
	result := aBlock value: whole value: x - whole asFloat.
	result = 0 ifTrue: [
		^ (self isNegativeBits: a width: aWidth)
			  ifTrue: [ self floatNegate: 0 width: aWidth ]
			  ifFalse: [ 0 ] ].
	^ self bitsOf: result asFloat width: aWidth
]

{ #category : 'floating point - rounding' }
L2PFloatingPoint >> floatTruncate: a width: aWidth [

	^ self floatToIntegral: a width: aWidth by: [ :whole :fraction | whole ]
]

{ #category : 'floating point - NaN' }
L2PFloatingPoint >> hostPrefersSignalingNaN [
	"aarch64 answers a signaling NaN operand before a quiet one, x86 the first NaN operand of
	either kind. The two are told apart by the sign of the NaN they make."

	^ (self isNegativeBits: (self defaultNaN: 64) width: 64) not
]

{ #category : 'floating point - bits' }
L2PFloatingPoint >> infinityBits: aWidth [
	"Positive infinity: every bit of the exponent, none of the fraction."

	^ aWidth = 32 ifTrue: [ 16r7F800000 ] ifFalse: [ 16r7FF0000000000000 ]
]

{ #category : 'floating point - converting' }
L2PFloatingPoint >> integerFromFloat: a width: aWidth bits: aBitCount signed: isSigned [
	"fptosi and fptoui: cut towards zero. LLVM does not define the result for a NaN or a value
	that does not fit, and the code a compiler makes may compute it and throw it away, so
	there is one: 0 for a NaN, and the nearest end of the range otherwise, as aarch64 does.
	The answer is in the form an integer of that width is kept in."

	| x low high value |
	x := self floatOf: a width: aWidth.
	x isNaN ifTrue: [ ^ 0 ].
	low := isSigned ifTrue: [ (1 bitShift: aBitCount - 1) negated ] ifFalse: [ 0 ].
	high := (1 bitShift: (isSigned ifTrue: [ aBitCount - 1 ] ifFalse: [ aBitCount ])) - 1.
	value := x isInfinite
		         ifTrue: [ (x > 0.0 ifTrue: [ high ] ifFalse: [ low ]) ]
		         ifFalse: [ (x truncated max: low) min: high ].
	aBitCount <= 60 ifTrue: [ ^ value bitAnd: (1 bitShift: aBitCount) - 1 ].
	^ value >= (1 bitShift: aBitCount - 1)
		  ifTrue: [ value - (1 bitShift: aBitCount) ]
		  ifFalse: [ value ]
]

{ #category : 'floating point - bits' }
L2PFloatingPoint >> isInfinityBits: bits width: aWidth [

	^ (self floatAbs: bits width: aWidth) = (self infinityBits: aWidth)
]

{ #category : 'floating point - NaN' }
L2PFloatingPoint >> isNaNBits: bits width: aWidth [

	^ (self floatAbs: bits width: aWidth) > (self infinityBits: aWidth)
]

{ #category : 'floating point - bits' }
L2PFloatingPoint >> isNegativeBits: bits width: aWidth [
	"Whether the sign bit is set, also of a zero or a NaN."

	^ aWidth = 32
		  ifTrue: [ bits >= 16r80000000 ]
		  ifFalse: [ bits < 0 ]
]

{ #category : 'floating point - NaN' }
L2PFloatingPoint >> isSignalingNaNBits: bits width: aWidth [

	^ (self isNaNBits: bits width: aWidth) and: [ (bits bitAnd: (self quietBit: aWidth)) = 0 ]
]

{ #category : 'floating point - NaN' }
L2PFloatingPoint >> nanAmong: operands width: aWidth [
	"The result of an operation some of whose operands are NaNs: one of them, made quiet."

	| chosen |
	chosen := nil.
	self hostPrefersSignalingNaN ifTrue: [
		chosen := operands detect: [ :each | self isSignalingNaNBits: each width: aWidth ] ifNone: [ nil ] ].
	chosen ifNil: [ chosen := operands detect: [ :each | self isNaNBits: each width: aWidth ] ].
	^ self quietNaN: chosen width: aWidth
]

{ #category : 'floating point - bits' }
L2PFloatingPoint >> precisionOf: aWidth [
	"The bits of a significand, the one that is not stored included."

	^ aWidth = 32 ifTrue: [ 24 ] ifFalse: [ 53 ]
]

{ #category : 'floating point - NaN' }
L2PFloatingPoint >> quietBit: aWidth [
	"The highest bit of the fraction, which a quiet NaN has set."

	^ 1 bitShift: (self precisionOf: aWidth) - 2
]

{ #category : 'floating point - NaN' }
L2PFloatingPoint >> quietNaN: bits width: aWidth [

	^ bits bitOr: (self quietBit: aWidth)
]

{ #category : 'floating point - bits' }
L2PFloatingPoint >> round: negative magnitude: magnitude exponent: exponent width: aWidth [
	"The bits of the number nearest to magnitude * 2^exponent, negated when negative is true.
	magnitude is a positive integer of any size. A tie goes to the even neighbour."

	| precision smallest shift kept rest half power biased bits |
	precision := self precisionOf: aWidth.
	smallest := self exponentOfSmallest: aWidth.
	shift := magnitude highBit - precision max: smallest - exponent.
	kept := magnitude bitShift: shift negated.
	shift > 0 ifTrue: [
		rest := magnitude - (kept bitShift: shift).
		half := 1 bitShift: shift - 1.
		(rest > half or: [ rest = half and: [ kept odd ] ]) ifTrue: [ kept := kept + 1 ] ].
	power := exponent + shift.
	kept highBit > precision ifTrue: [
		kept := kept bitShift: -1.
		power := power + 1 ].
	kept highBit < precision
		ifTrue: [ bits := kept ]
		ifFalse: [
			biased := power - smallest + 1.
			bits := biased >= (aWidth = 32 ifTrue: [ 255 ] ifFalse: [ 2047 ])
				        ifTrue: [ self infinityBits: aWidth ]
				        ifFalse: [ (biased bitShift: precision - 1) + kept - (1 bitShift: precision - 1) ] ].
	^ negative
		  ifTrue: [ self floatNegate: bits width: aWidth ]
		  ifFalse: [ bits ]
]

{ #category : 'floating point - bits' }
L2PFloatingPoint >> significandAndExponentOf: bits width: aWidth [
	"For a finite number: its magnitude is significand * 2^exponent."

	| precision magnitude biased fraction |
	precision := self precisionOf: aWidth.
	magnitude := self floatAbs: bits width: aWidth.
	biased := magnitude bitShift: 1 - precision.
	fraction := magnitude bitAnd: (1 bitShift: precision - 1) - 1.
	^ biased = 0
		  ifTrue: [ { fraction. self exponentOfSmallest: aWidth } ]
		  ifFalse: [ { fraction + (1 bitShift: precision - 1). (self exponentOfSmallest: aWidth) + biased - 1 } ]
]
