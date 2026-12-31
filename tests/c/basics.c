/*
 * Small C functions used to check the translator against a reference run.
 * Each exported function takes scalar arguments only, so the same inputs
 * can be fed to the WebAssembly build (run by node) and to the Pharo methods.
 */

/* 1. accumulating loop: mixes add, shift, xor and a multiply by a constant */
unsigned mix_loop(unsigned seed, unsigned n)
{
	unsigned s = seed;
	unsigned i;

	n &= 0xff;
	for (i = 0; i < n; i++) {
		s = s * 31u + i;
		s ^= s >> 7;
		s += (s << 3) | (i & 5u);
	}
	return s;
}

/* 2. pointer to a struct: fields of different widths, read and written */
struct account {
	unsigned char flags;
	short delta;
	int balance;
	long long total;
};

__attribute__((noinline))
static int account_apply(struct account *a, int amount)
{
	if (a->flags & 1)
		amount = -amount;
	a->balance += amount + a->delta;
	a->total += (long long)a->balance * 3;
	a->flags ^= (unsigned char)amount;
	return a->balance;
}

long long struct_ptr(int balance, int amount, int flags)
{
	struct account acc;
	int r;

	acc.flags = (unsigned char)flags;
	acc.delta = (short)(flags >> 8);
	acc.balance = balance;
	acc.total = (long long)balance << 20;
	r = account_apply(&acc, amount);
	r += account_apply(&acc, amount >> 3);
	return acc.total + r + acc.flags;
}

/* 3. function pointers: a table in data, and a pointer passed as argument */
typedef int (*binop)(int, int);

static int op_add(int a, int b) { return a + b; }
static int op_sub(int a, int b) { return a - b; }
static int op_and_shift(int a, int b) { return (a & b) >> 1; }
static int op_min(int a, int b) { return a < b ? a : b; }

static binop op_table[4] = { op_add, op_sub, op_and_shift, op_min };

__attribute__((noinline))
static int apply(binop f, int a, int b)
{
	return f(a, b) ^ f(b, a);
}

int func_ptr(int a, int b, unsigned which)
{
	int r = apply(op_table[which & 3], a, b);

	return r + op_table[(which >> 2) & 3](r, b);
}

/* 4. 64-bit multiply, signed and unsigned, with the high bits in play */
unsigned long long mul64(unsigned long long a, unsigned long long b)
{
	unsigned long long p = a * b;
	long long q = (long long)a * (long long)(b >> 5);

	return p ^ ((unsigned long long)q >> 3) ^ (p / (b | 1));
}
