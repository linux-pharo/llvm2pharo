/*
 * Functions that hold something the translator does not handle, on one of
 * their paths only. The tests check that the other paths work, that the
 * path stops where it gets to the instruction, and that the functions are
 * counted apart from those that work as a whole.
 */

volatile long double divisor = 2.0;

/* half == 0: integers only. Otherwise: floating point of 128 bits. */
int twice_or_half(int x, int half)
{
	if (!half)
		return x * 2;
	return (int)(x / divisor);
}

__attribute__((noinline)) int is_negative(long double value)
{
	return value < 0;
}

/* The load of a long double is the argument of a call that can be translated. */
int seven_or_sign(long double *value, int skip)
{
	if (skip)
		return 7;
	return is_negative(*value) + 1;
}

/* The jump at the end of a block cannot be translated; the loop before it can. */
int sum_then_jump(unsigned int n, int which)
{
	static const void *const targets[] = { &&one, &&two };
	unsigned int sum = 0, i;

	for (i = 1; i <= n; i++)
		sum += i * i;
	if (sum > 100)
		return sum;
	goto *targets[which & 1];
one:
	return 10;
two:
	return 20;
}

/* The same, and the jump can lead back. */
int count_down(int n, int direct)
{
	static const void *const targets[] = { &&done, &&again };
	int sum = 0;

	if (direct)
		return n * 3;
again:
	sum += n;
	n--;
	goto *targets[n > 0];
done:
	return sum;
}

/*
 * More values alive at once than one method holds: this one cannot be
 * translated as a whole, and stops when it is called.
 */
volatile int crowd_in[0xe00], crowd_out[0xe00];

#define H(M, p) M(p##0) M(p##1) M(p##2) M(p##3) M(p##4) M(p##5) M(p##6) M(p##7) \
	M(p##8) M(p##9) M(p##a) M(p##b) M(p##c) M(p##d) M(p##e) M(p##f)
#define HH(M, p) H(M, p##0) H(M, p##1) H(M, p##2) H(M, p##3) H(M, p##4) H(M, p##5) H(M, p##6) H(M, p##7) \
	H(M, p##8) H(M, p##9) H(M, p##a) H(M, p##b) H(M, p##c) H(M, p##d) H(M, p##e) H(M, p##f)
#define LOAD(n) int v##n = crowd_in[0x##n];
#define STORE(n) crowd_out[0x##n] = v##n;

void crowd(void)
{
	HH(LOAD, 1) HH(LOAD, 2) HH(LOAD, 3) HH(LOAD, 4) HH(LOAD, 5)
	HH(LOAD, 6) HH(LOAD, 7) HH(LOAD, 8) HH(LOAD, 9) HH(LOAD, a)
	HH(LOAD, b) HH(LOAD, c) HH(LOAD, d)
	HH(STORE, 1) HH(STORE, 2) HH(STORE, 3) HH(STORE, 4) HH(STORE, 5)
	HH(STORE, 6) HH(STORE, 7) HH(STORE, 8) HH(STORE, 9) HH(STORE, a)
	HH(STORE, b) HH(STORE, c) HH(STORE, d)
}

/* More arguments than can be passed: the same. */
#define TEN(p) int p##0, int p##1, int p##2, int p##3, int p##4, int p##5, int p##6, int p##7, int p##8, int p##9
int forty(TEN(a), TEN(b), TEN(c), TEN(d))
{
	return a0 + b1 * c2 - d9;
}
