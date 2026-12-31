"
I am signalled when the input uses something this tool does not handle. The tool covers what the Linux kernel needs and stops on the rest, naming what it met, where, and how often, instead of guessing.

My entries are associations: what was met -> where (a function name).
"
Class {
	#name : 'L2PUnsupported',
	#superclass : 'Error',
	#instVars : [
		'entries'
	],
	#category : 'LLVM2Pharo-IR',
	#package : 'LLVM2Pharo-IR'
}

{ #category : 'signalling' }
L2PUnsupported class >> signal: what in: where [

	^ self new
		  entries: { (what -> where) };
		  signal
]

{ #category : 'accessing' }
L2PUnsupported >> counts [
	"How often each unsupported thing was met, most frequent first, as associations what -> count."

	| bag |
	bag := Bag new.
	self entries do: [ :each | bag add: each key ].
	^ bag sortedCounts collect: [ :each | each value -> each key ]
]

{ #category : 'accessing' }
L2PUnsupported >> entries [

	^ entries ifNil: [ #(  ) ]
]

{ #category : 'accessing' }
L2PUnsupported >> entries: aCollection [

	entries := aCollection
]

{ #category : 'accessing' }
L2PUnsupported >> messageText [

	^ messageText ifNil: [
		  String streamContents: [ :stream |
			  stream nextPutAll: 'Not supported:'.
			  self counts do: [ :each |
				  | places |
				  places := ((self entries select: [ :entry | entry key = each key ]) collect: [ :entry | entry value ]) asSet asSortedCollection.
				  stream
					  nextPutAll: ' ';
					  nextPutAll: each key;
					  nextPutAll: ' ('.
				  stream print: each value; nextPutAll: ' times, in '.
				  places do: [ :place | stream nextPutAll: place ] separatedBy: [ stream nextPutAll: ', ' ].
				  stream nextPutAll: ');' ] ] ]
]
