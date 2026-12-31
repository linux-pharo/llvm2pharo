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
