/*
 * More small functions for the comparison with the reference run: the control
 * flow and arithmetic that the first lib/ files of the kernel turned out to
 * need (see scripts/census.sh). Scalar arguments only, like basics.c.
 */

/* switch, signed comparisons, signed division and remainder */
int classify(int a, int b)
{
	int r;

	switch (a & 7) {
	case 0:
		r = a < b ? a - b : b - a;
		break;
	case 1:
		r = (b | 1) ? a / (b | 1) : 0;
		break;
	case 2:
		r = a >= 0 ? a % 10 : -(a % 10);
		break;
	case 5:
		r = (a > b) + (a <= b) * 3 + (a >= b) * 5;
		break;
	default:
		r = b;
		break;
	}
	return r ^ (a < 0 && b > 0 ? 0x5a5a : 0);
}

/* shifts by a variable amount, unsigned comparisons, unsigned remainder */
unsigned shifts(unsigned a, unsigned b, unsigned n)
{
	unsigned s = n & 31;
	unsigned r = (a << s) ^ (b >> s);
	int signed_a = (int)a;

	r += (unsigned)(signed_a >> s);
	if (a > b)
		r ^= a % (b | 1);
	if (a < b || s >= 17)
		r += 0x1001;
	return r;
}

/* A shift that is asked for only when its amount is below the width. The compiler shifts
 * before it asks, by 2^32 - 1 when the condition is 0, and drops what came of it. */
unsigned shift_or_zero(unsigned a, unsigned n)
{
	unsigned aligned = n & 31;

	return (aligned ? 1u << (aligned - 1) : 0) + (aligned ? a >> (aligned - 1) : 0) +
	       (aligned ? (unsigned)((int)a >> (aligned - 1)) : 0);
}

unsigned long long wide_shift_or_zero(unsigned long long a, unsigned n)
{
	unsigned aligned = n & 63;

	return (aligned ? a << (aligned - 1) : 0) ^ (aligned ? a >> (aligned - 1) : 0);
}

/* the same on 64 bits, with values around the sign bit */
unsigned long long wide(unsigned long long a, unsigned long long b, unsigned n)
{
	unsigned s = n & 63;
	long long sa = (long long)a;
	long long sb = (long long)b;
	unsigned long long r = (a << s) ^ (b >> s);

	r += (unsigned long long)(sa >> s);
	if (sa < sb)
		r ^= 0xfeedfacecafebeefULL;
	if (a >= b)
		r += (unsigned long long)(sa / (sb | 1)) + (unsigned long long)(sa > 0 ? sa : -sa);
	return r - (a > b ? b : a);
}

/* bytes in memory: a table, a struct copy, pointer differences */
struct record {
	unsigned char tag[12];
	int value;
};

static const unsigned char weights[16] = {
	3, 1, 4, 1, 5, 9, 2, 6, 5, 3, 5, 8, 9, 7, 9, 3
};

__attribute__((noinline))
static int scan(const unsigned char *from, const unsigned char *to, unsigned char stop)
{
	const unsigned char *p = from;

	while (p < to && *p != stop)
		p++;
	return (int)(p - from);
}

int bytes(unsigned seed, unsigned stop)
{
	struct record a, b;
	unsigned i;
	int overflowed, difference;

	for (i = 0; i < sizeof(a.tag); i++) {
		seed = seed * 1103515245u + 12345u;
		a.tag[i] = weights[(seed >> 16) & 15];
	}
	a.value = (int)seed;
	b = a;
	b.tag[seed & 7] ^= 0x10;
	overflowed = __builtin_sub_overflow(a.value, (int)stop, &difference);
	return scan(b.tag, b.tag + sizeof(b.tag), (unsigned char)(stop & 15)) * 100
	     + scan(a.tag, a.tag + sizeof(a.tag), (unsigned char)(stop & 15))
	     + (overflowed ? 7777 : difference & 0xff);
}

/* variable arguments: int and 64-bit values mixed, zero to three of them */
__attribute__((noinline))
static long long total(int count, ...)
{
	__builtin_va_list arguments;
	long long sum = 0;
	int i;

	__builtin_va_start(arguments, count);
	for (i = 0; i < count; i++) {
		if (i & 1)
			sum += __builtin_va_arg(arguments, long long);
		else
			sum += __builtin_va_arg(arguments, int);
	}
	__builtin_va_end(arguments);
	return sum;
}

long long variadic(int a, long long b, int c)
{
	return total(3, a, b, c) + total(1, c) * 3 + total(0) + total(2, c, b);
}

/* a switch with enough cases to be searched: ranges, gaps, negative values, two
 * ways to one place, a way back to a loop, values of 64 bits */
__attribute__((noinline))
static int kind(int token)
{
	switch (token) {
	case -2147483647 - 1: return 1;
	case -7: case -6: case -5: return 2;
	case 0: return 3;
	case 1: return 4;
	case 3: case 4: case 9: return 5;
	case 10: case 11: case 12: case 13: case 14: return token * 3;
	case 20: return 6;
	case 40: case 41: return 7;
	case 42: return 8;
	case 100: return 9;
	case 2147483647: return 10;
	default: return token & 1;
	}
}

__attribute__((noinline))
static int wide_kind(long long token)
{
	switch (token) {
	case -9223372036854775807LL - 1: return 1;
	case -4294967296LL: return 2;
	case -1: return 3;
	case 7: return 4;
	case 4294967296LL: return 5;
	case 1152921504606846976LL: return 6;
	case 9223372036854775807LL: return 7;
	default: return 0;
	}
}

int searched(int a, long long b, int n)
{
	static const long long edges[] = { -9223372036854775807LL - 1, -4294967296LL, -1, 7, 4294967296LL,
					   1152921504606846976LL, 9223372036854775807LL, 8 };
	int i;
	unsigned sum = kind(a) + wide_kind(b) + kind(-2147483647 - 1) + kind(2147483647);

	for (i = -10; i < 110; i++)
		sum = sum * 3 + kind(i + (n & 3));
	for (i = 0; i < 8; i++)
		sum = sum * 5 + wide_kind(edges[i] + (n & 4 ? 0 : 1));
	for (i = 0; i < (n & 63); i++) {
		switch ((a >> (i & 15)) & 15) {
		case 0: continue;
		case 2: sum += 3; continue;
		case 5: sum ^= i; break;
		case 6: sum -= a; continue;
		case 9: sum += i; break;
		case 11: return sum;
		case 13: sum = -sum; continue;
		}
		sum = sum * 7 + 1;
	}
	return sum;
}

/* variable arguments through a pointer, which is how a library calls back a printf */
__attribute__((noinline))
static long long first_of(int count, ...)
{
	__builtin_va_list arguments;
	long long value;

	__builtin_va_start(arguments, count);
	value = __builtin_va_arg(arguments, int);
	__builtin_va_end(arguments);
	return value - count;
}

static long long (*const sums[])(int, ...) = { total, first_of };

long long variadic_pointer(int a, long long b, int c)
{
	return sums[c & 1](3, a, b, c) + sums[a & 1](1, c) * 3;
}

/* byte swaps, rotations, overflow checks, a flag kept in memory, a value
 * hidden from the optimizer the way the kernel's OPTIMIZER_HIDE_VAR does */
static _Bool seen_large;
static unsigned char scratch[48];

__attribute__((noinline))
static void remember(unsigned long long value)
{
	seen_large = value > 0xffffffffULL;
}

unsigned long long bits(unsigned long long a, unsigned long long b, unsigned n)
{
	unsigned low = (unsigned)a;
	unsigned short half = (unsigned short)b;
	unsigned long long sum, r;
	unsigned product, i;

	__asm__("" : "=r"(low) : "0"(low));
	__asm__("# a comment is not an instruction" : "=r"(half) : "0"(half));
	r = __builtin_bswap32(low) ^ ((unsigned long long)__builtin_bswap16(half) << 40);
	r += (low << (n & 31)) | (low >> (-n & 31));
	r ^= (a << (n & 63)) | (a >> (-n & 63));
	if (__builtin_mul_overflow(low, (unsigned)b, &product))
		r += 0x100000001ULL;
	if (__builtin_add_overflow(a, b, &sum))
		r ^= sum;
	remember(sum ^ product);
	__builtin_memset(scratch, (int)(n & 0xff), sizeof(scratch));
	for (i = 0; i < sizeof(scratch); i += 7)
		r += scratch[i] * (i + 1);
	return r + (seen_large ? 3 : 5) + (unsigned long long)((long long)a % ((long long)b | 1));
}

/* an array on the C stack that loops go over again and again */
unsigned crowd(unsigned seed, unsigned rounds)
{
	unsigned v[48];
	unsigned i, j, r = 0;

	for (i = 0; i < 48; i++) {
		seed = seed * 1664525u + 1013904223u;
		v[i] = seed;
	}
	for (j = 0; j < (rounds & 7) + 1; j++) {
		for (i = 0; i < 48; i++)
			v[i] = (v[i] ^ v[(i + 1) % 48]) + (v[(i + 7) % 48] >> 3) + j;
	}
	for (i = 0; i < 48; i++)
		r ^= v[i] + i;
	return r;
}

/* atomic operations, which the kernel uses wherever several CPUs could meet */
static int counter;
static long long wide_counter;

unsigned atomics(unsigned a, unsigned b)
{
	int expected = (int)(a + b + (b & 1));
	unsigned r;

	__atomic_store_n(&counter, (int)a, __ATOMIC_SEQ_CST);
	r = (unsigned)__atomic_fetch_add(&counter, (int)b, __ATOMIC_SEQ_CST);
	r ^= (unsigned)__atomic_fetch_sub(&counter, 3, __ATOMIC_SEQ_CST) << 1;
	r += (unsigned)__atomic_fetch_and(&counter, (int)(b | 0xff00), __ATOMIC_SEQ_CST);
	r ^= (unsigned)__atomic_fetch_or(&counter, 0x10, __ATOMIC_SEQ_CST);
	r += (unsigned)__atomic_fetch_xor(&counter, (int)a, __ATOMIC_SEQ_CST);
	r ^= (unsigned)__atomic_fetch_nand(&counter, (int)(a >> 3), __ATOMIC_SEQ_CST);
	r += (unsigned)__atomic_exchange_n(&counter, (int)(a + b), __ATOMIC_SEQ_CST);
	if (__atomic_compare_exchange_n(&counter, &expected, 77, 0, __ATOMIC_SEQ_CST, __ATOMIC_SEQ_CST))
		r += 1000;
	else
		r ^= (unsigned)expected;
	__atomic_store_n(&wide_counter, (long long)(((unsigned long long)a << 32) | b), __ATOMIC_SEQ_CST);
	r ^= (unsigned)(__atomic_fetch_add(&wide_counter, -(long long)b - 5, __ATOMIC_SEQ_CST) >> 7);
	r += (unsigned)__atomic_fetch_sub(&wide_counter, (long long)a << 31, __ATOMIC_SEQ_CST);
	return r + (unsigned)counter + (unsigned)(wide_counter >> 29);
}

/* memmove over itself in both directions, counting bits, saturating and checked arithmetic */
unsigned long long moves(unsigned seed, unsigned length, unsigned long long wide)
{
	unsigned char buffer[96];
	unsigned n = 1 + length % 60, i, sum, low = (unsigned)wide;
	unsigned long long r = 0;
	long long checked;
	int narrow;

	for (i = 0; i < sizeof(buffer); i++) {
		seed = seed * 1103515245u + 12345u;
		buffer[i] = (unsigned char)(seed >> 16);
	}
	__builtin_memmove(buffer + length % 32, buffer + (length >> 8) % 32, n);
	__builtin_memmove(buffer + 30 + (length >> 16) % 4, buffer + 32, n);
	for (i = 0; i < sizeof(buffer); i++)
		r = r * 131 + buffer[i];
	r += (unsigned)__builtin_clz(seed | 1) + (unsigned)__builtin_ctz(seed | 0x80000000u) * 3u;
	r += (unsigned)__builtin_clzll(wide | 1) * 5u + (unsigned)__builtin_ctzll(wide | (1ull << 63)) * 7u;
	r += (unsigned)__builtin_popcount(seed) * 11u + (unsigned)__builtin_popcountll(wide) * 13u;
	sum = seed + low;
	if (sum < seed)
		sum = ~0u;
	r ^= sum;
	if (__builtin_add_overflow((long long)wide, (long long)(wide << 1), &checked))
		r += 17;
	if (__builtin_mul_overflow((int)seed, (int)low, &narrow))
		r += 19;
	r ^= (unsigned long long)checked + (unsigned)narrow;
	return r + (unsigned)(((long long)wide > (long long)r) - ((long long)wide < (long long)r));
}

/* a call through a pointer with more arguments than perform:with:... takes */
typedef int (*six)(int, int, int, int, int, int);

static int six_a(int a, int b, int c, int d, int e, int f)
{
	return a - b * 3 + (c ^ d) - (e << 2) + f;
}

static int six_b(int a, int b, int c, int d, int e, int f)
{
	return f - a + (b & c) + (d | e);
}

static six six_table[2] = { six_a, six_b };

int many_arguments(int a, int b, unsigned which)
{
	return six_table[which & 1](a, b, a ^ b, a + b, a - b, 7)
	     + six_table[(which >> 1) & 1](b, a, 1, 2, 3, (int)which);
}

/* a table gathered in a section and walked between its boundary symbols: how the
 * kernel finds its initcalls. tests/c/control.sections says where the section goes. */
struct entry {
	int key;
	int weight;
};

#define ENTRY(k, w) \
	static const struct entry entry_##k __attribute__((used, section("entries"))) = { k, w }
ENTRY(1, 10);
ENTRY(2, 300);
ENTRY(3, 7);

extern const struct entry __start_entries[], __stop_entries[];

int sections(int key, int scale)
{
	const struct entry *e;
	int r = (int)(__stop_entries - __start_entries);

	for (e = __start_entries; e < __stop_entries; e++)
		r += (e->key == (key & 3) ? scale : 1) * e->weight;
	return r;
}

/* 128-bit values, as the kernel's helpers for 64-bit multiplication and division hold
 * them, and bits in reverse order. Only additions and shifts by constants: wider
 * operations would call a compiler runtime library that the reference does not have. */
unsigned long long rare(unsigned long long a, unsigned long long b)
{
	unsigned __int128 x = ((unsigned __int128)a << 64) | b;
	unsigned long long r;

	x += ((unsigned __int128)b << 40) + a;
	x = (x >> 17) ^ (x << 3);
	r = (unsigned long long)x ^ (unsigned long long)(x >> 64);
	if (x > ((unsigned __int128)1 << 90))
		r += 0x1234;
	return r + __builtin_bitreverse32((unsigned)a) + __builtin_bitreverse8((unsigned char)b);
}

/* arrays whose length is known only when the function runs. The inner one lives in a
 * scope of its own inside a loop, so the compiler takes its space and gives it back
 * (llvm.stacksave, llvm.stackrestore) on every round. */
static __attribute__((noinline)) unsigned fold(const unsigned *values, unsigned count)
{
	unsigned r = 0;

	while (count--)
		r = r * 31 + values[count];
	return r;
}

static __attribute__((noinline)) unsigned fold_bytes(const unsigned char *bytes, unsigned count)
{
	unsigned r = 0;

	while (count--)
		r = r * 7 + bytes[count];
	return r;
}

unsigned variable_arrays(unsigned seed, unsigned rounds)
{
	unsigned outer_length = (seed & 15) + 1;
	unsigned outer[outer_length];
	unsigned r = 0;

	for (unsigned i = 0; i < outer_length; i++)
		outer[i] = seed + i * 0x9e3779b9u;
	for (unsigned round = 0; round < (rounds & 7) + 1; round++) {
		unsigned length = ((seed >> round) & 31) + 1;
		unsigned char bytes[length * 3];
		unsigned words[length];

		for (unsigned i = 0; i < length; i++) {
			bytes[i * 3] = (unsigned char)(seed >> (i & 7));
			bytes[i * 3 + 1] = (unsigned char)i;
			bytes[i * 3 + 2] = (unsigned char)round;
			words[i] = outer[i % outer_length] ^ bytes[i * 3] ^ round;
		}
		r += fold(words, length) + fold_bytes(bytes, length * 3);
	}
	return r ^ fold(outer, outer_length);
}

/* rotations to the right and a shift across two words (llvm.fshr) */
unsigned long long funnels(unsigned long long a, unsigned long long b, unsigned n)
{
	unsigned low = (unsigned)a, high = (unsigned)b;
	unsigned s = n & 31;
	unsigned r32 = __builtin_rotateright32(low, n);
	unsigned long long r64 = (a >> (n & 63)) | (a << (-n & 63));

	if (s)
		r32 += (low >> s) | (high << (32 - s));
	return r64 ^ ((b >> (n & 63)) | (b << (-n & 63))) ^ r32;
}

/* variables whose initial contents are addresses of other variables: a pointer into the
 * middle of an array, a table of strings, two structs that point at each other, and the
 * address one past an array minus a constant. None is static or const, so the compiler
 * has to read them from memory. A program whose variables are placed when it is loaded
 * has to adjust every one of these words. */
int cells[8] = { 3, 1, 4, 1, 5, 9, 2, 6 };
int *middle = &cells[4];
const char *words[4] = { "zero", "one", "two", "three" };
struct ring {
	struct ring *next;
	int value;
};
struct ring ring_b;
struct ring ring_a = { &ring_b, 7 };
struct ring ring_b = { &ring_a, 11 };
unsigned long past = (unsigned long)&cells[8] - 12;
int untouched;
int *nothing_yet = &untouched;

unsigned pointers(unsigned a, unsigned b)
{
	const char *word = words[a & 3];
	struct ring *ring = (b & 1) ? &ring_a : ring_b.next;
	unsigned r = 0, i;

	for (i = 0; word[i]; i++)
		r = r * 31 + (unsigned char)word[i];
	for (i = 0; i < (b & 7); i++)
		ring = ring->next;
	r += (unsigned)ring->value * 1000u;
	r += (unsigned)*middle << 4;
	r += (unsigned)*(int *)past;
	*nothing_yet += (int)(a & 0xff);
	ring->value += (int)(b & 3);
	middle = &cells[(a + b) % 8];
	return r + (unsigned)untouched + (unsigned)(middle - cells);
}

/* More values alive at once than a method has room for: it keeps the rest in an Array.
 * Volatile, so that all are read before the first is written. */
volatile unsigned beads[96];

#define TEN(M, p) M(p##0) M(p##1) M(p##2) M(p##3) M(p##4) M(p##5) M(p##6) M(p##7) M(p##8) M(p##9)
#define BEADS(M) TEN(M, 0) TEN(M, 1) TEN(M, 2) TEN(M, 3) M(40) M(41) M(42) M(43)
#define TAKE_TWO(n) unsigned v##n = beads[1##n - 100], w##n = beads[1##n - 52];
#define PUT_TWO(n) beads[1##n - 100] = w##n * 3 + a; beads[1##n - 52] = v##n ^ b;

unsigned two_strings_of_beads(unsigned a, unsigned b)
{
	unsigned i, r = 0;

	for (i = 0; i < 96; i++)
		beads[i] = a * i ^ b;
	{
		BEADS(TAKE_TWO)
		BEADS(PUT_TWO)
	}
	for (i = 0; i < 96; i++)
		r = r * 31 + beads[i];
	return r;
}

/* memory cleared by the compiler's own memset: short lengths, which become stores, longer
 * ones, one longer than any the machine copies at once, one known only when the function
 * runs, and a byte that is not zero. What is around each range must keep its bytes. */
static unsigned char ground[6000];

#define CLEAR(offset, size) __builtin_memset(ground + (at & 63) + (offset), 0, size)

unsigned clearings(unsigned seed, unsigned at)
{
	unsigned i, r = 0;

	for (i = 0; i < sizeof(ground); i++)
		ground[i] = (unsigned char)(seed + i * 7) | 1;
	CLEAR(1, 1);
	CLEAR(3, 3);
	CLEAR(10, 7);
	CLEAR(20, 8);
	CLEAR(30, 12);
	CLEAR(50, 15);
	CLEAR(70, 32);
	CLEAR(110, 33);
	CLEAR(150, 64);
	CLEAR(220, 200);
	CLEAR(430, (at >> 6) & 255);
	__builtin_memset(ground + 760, 0x5a, 40);
	CLEAR(810, 4096);
	CLEAR(4920, 900 + (seed & 63));
	for (i = 0; i < sizeof(ground); i++)
		r = r * 31 + ground[i];
	return r;
}

/* minimum and maximum, signed and unsigned, on every width, with a constant and with a
 * result that takes the place of an operand */
#define LEAST(x, y) ((x) < (y) ? (x) : (y))
#define MOST(x, y) ((x) > (y) ? (x) : (y))

unsigned long long choices(unsigned long long a, unsigned long long b, unsigned c)
{
	int sa = (int)a, sb = (int)b;
	unsigned ua = (unsigned)a, ub = (unsigned)b;
	short ha = (short)(a >> 16), hb = (short)b;
	unsigned char ca = (unsigned char)a, cb = (unsigned char)c;
	long long wa = (long long)a, wb = (long long)b;
	unsigned long long r;

	r = (unsigned long long)LEAST(sa, sb) + (unsigned long long)MOST(sa, (int)c) * 3;
	r ^= (unsigned long long)LEAST(ua, ub) * 5 + MOST(ub, c) * 7ull;
	r += (unsigned long long)LEAST(ha, hb) + (unsigned long long)MOST(ha, hb) * 11;
	r ^= (unsigned long long)LEAST(ca, cb) + (unsigned long long)MOST(ca, cb) * 13;
	r += (unsigned long long)LEAST(wa, wb) ^ (unsigned long long)MOST(wa, wb) >> 1;
	r ^= LEAST(a, b) + (MOST(a, b) >> 2);
	r += (unsigned long long)MOST(sb, -5) + LEAST(ua, 1000u) + (unsigned long long)LEAST(wa, -7LL);
	ua = MOST(ua, c);
	ua = LEAST(ua, ub);
	return r ^ ua;
}

/* 64-bit words that are read from memory only to see whether they are the same: equal, or
 * different in one half, or in both */
struct page_of_secrets {
	unsigned long long before, secret, after;
};
static struct page_of_secrets left, right;

unsigned same_secret(unsigned long long a, unsigned long long b, unsigned how)
{
	struct page_of_secrets *volatile hidden = &right;
	struct page_of_secrets *other = hidden;
	unsigned r = 0;

	left.before = left.secret = left.after = a;
	other->before = how & 1 ? a : b;
	other->secret = how & 2 ? a ^ (b << 32) : a ^ (unsigned)b;
	other->after = how & 4 ? a : ~a;
	__asm__ volatile("" : : : "memory");
	if (left.before == other->before)
		r |= 1;
	if (left.secret != other->secret)
		r |= 2;
	r |= (unsigned)(left.after == other->after) << 2;
	return r;
}

/* More different constants than the JIT takes literals: 400 of them, of one byte, of two
 * and, from the comparison, negative ones. */
#define MIX(k) a = (a ^ (k)) + ((a >> 3) & ((k) + 9000)); if ((int)a > -(k) - 2) b += a;
#define MIX10(k) MIX(k) MIX(k + 7) MIX(k + 14) MIX(k + 21) MIX(k + 28) MIX(k + 35) MIX(k + 42) \
	MIX(k + 49) MIX(k + 56) MIX(k + 63)
unsigned many_constants(unsigned a, unsigned b)
{
	MIX10(100) MIX10(1000) MIX10(2000) MIX10(3000) MIX10(4000) MIX10(5000) MIX10(6000)
	MIX10(7000) MIX10(8000) MIX10(20000)
	return a ^ b;
}

/*
 * A distance inside a table, kept in 8 bits: the compiler turns it into the
 * low byte of the pointer plus a constant, 1 minus the address of the table.
 * In a program that can be placed that constant holds the place of the
 * variables with a minus sign.
 */
static const char kinds[8] = { 3, 1, 4, 1, 5, 9, 2, 6 };

static __attribute__((noinline)) const char *kind_at(unsigned i)
{
	return kinds + (i & 7);
}

unsigned narrow_places(unsigned a, unsigned b)
{
	const char *p = kind_at(a);
	unsigned char distance = (unsigned char)(p - kinds + 1);

	return distance * 256u + (unsigned char)*p + (b & 1);
}

/* A thousand values that live across a loop: more than the temporaries of a method and one
   Array of them hold, and a body longer than a jump of 16 bits reaches, forwards and back. */
#define TEN(M, p) M(p##0) M(p##1) M(p##2) M(p##3) M(p##4) M(p##5) M(p##6) M(p##7) M(p##8) M(p##9)
#define HUNDRED(M, p) TEN(M, p##0) TEN(M, p##1) TEN(M, p##2) TEN(M, p##3) TEN(M, p##4) \
	TEN(M, p##5) TEN(M, p##6) TEN(M, p##7) TEN(M, p##8) TEN(M, p##9)
#define THOUSAND(M) HUNDRED(M, 0) HUNDRED(M, 1) HUNDRED(M, 2) HUNDRED(M, 3) HUNDRED(M, 4) \
	HUNDRED(M, 5) HUNDRED(M, 6) HUNDRED(M, 7) HUNDRED(M, 8) HUNDRED(M, 9)
#define START(n) unsigned x##n = seed + __COUNTER__ * 2654435761u;
#define STEP(n) x##n = (x##n ^ carry) * 1664525u + (carry >> 7); carry = x##n;
#define GATHER(n) r = r * 31u + x##n;

unsigned thousand_values(unsigned seed, unsigned rounds)
{
	unsigned carry = seed, r = 0, j;

	THOUSAND(START)
	for (j = 0; j < (rounds & 3); j++) {
		THOUSAND(STEP)
	}
	THOUSAND(GATHER)
	return r;
}

/*
 * A variable that has no value yet when the first loop ends at once, as in
 * musl's fnmatch() for a pattern that is a single star. In that loop clang
 * keeps it in a register, and in memory afterwards, because its address is
 * given away: so it stores a phi that is undefined on the way in.
 */
__attribute__((noinline)) static unsigned step_kept_elsewhere(unsigned value, unsigned *step)
{
	if (value & 1)
		*step = (value & 3) + 1;
	return value & 7;
}

unsigned step_without_value(unsigned value, unsigned rounds)
{
	unsigned step, r = 0;

	for (rounds &= 7; rounds; rounds--) {
		step = (value & 15) + 1;
		value = value * 5 + step;
		r += value >> 3;
	}
	r += step_kept_elsewhere(value, &step);
	return value & 1 ? r + step : r;
}

/* more arguments than a method takes, called directly and through a pointer */
__attribute__((noinline))
static long long eighteen(int a, long long b, int c, unsigned char d, short e, int f, int g, int h, int i, int j,
			  int k, int l, int m, int n, int o, long long p, unsigned char q, const int *r)
{
	return a + b * 3 + c * 5 + d * 7 + e * 11 + f * 13 + g * 17 + h * 19 + i * 23 + j * 29 + k * 31LL + l * 37LL
	     + m * 41LL + n * 43LL + o * 47LL + p * 53 + q * 59 + *r * 61LL;
}

__attribute__((noinline))
static long long sixteen(int a, int b, int c, int d, int e, int f, int g, int h, int i, int j, int k, int l, int m,
			 int n, int o, int p)
{
	return a ^ b ^ c ^ d ^ e ^ f ^ g ^ h ^ i ^ j ^ k ^ l ^ m ^ n ^ (o * 3LL) ^ (p * 5LL);
}

/* as many declared arguments as leave room for the address of the others */
__attribute__((noinline))
static long long fourteen_and(int a, int b, int c, int d, int e, int f, int g, int h, int i, int j, int k, int l,
			      int m, int count, ...)
{
	__builtin_va_list arguments;
	long long sum = a - b + c - d + e - f + g - h + i - j + k - l + m;

	__builtin_va_start(arguments, count);
	while (count-- > 0)
		sum = sum * 3 + __builtin_va_arg(arguments, long long);
	__builtin_va_end(arguments);
	return sum;
}

long long eighteen_arguments(int a, long long b, int c)
{
	static long long (*volatile variadic_through)(int, int, int, int, int, int, int, int, int, int, int, int, int,
						      int, ...) = fourteen_and;
	static long long (*volatile through)(int, int, int, int, int, int, int, int, int, int, int, int, int, int, int,
					     int) = sixteen;
	int box = c ^ 77;

	a >>= 4;
	b >>= 8;
	c >>= 4;
	return eighteen(a, b, c, a, c, 1, 2, a, 3, c, 4, 5, a + 1, 6, c + 1, b + 7, a + 2, &box)
	     + through(a, 2, 3, c, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, a + 1, c + 2)
	     + fourteen_and(a, 1, 2, 3, c, 5, 6, 7, 8, 9, 10, 11, 12, 2, b, 4LL)
	     + variadic_through(1, 2, 3, a, 5, 6, c, 8, 9, 10, 11, 12, 13, 3, b, 5LL, b + 1);
}
