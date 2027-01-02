/*
 * Thread-local variables, and the atomic operations that choose. Nothing here
 * starts a thread: the test gives the machine one thread pointer and then
 * another, as a C library would. L2PModuleCompilerTest says what it expects.
 */
extern const char __tls_start[], __tls_end[], __tls_align[];

static _Thread_local int calls = 5;
static _Thread_local long long sums[4];
static _Thread_local struct {
	char first;
	_Alignas(64) int mixed;
	const char *name;
} aligned = { 1, 7, "seven" };
static int all_calls;

unsigned template_start(void) { return (unsigned)__tls_start; }
unsigned template_size(void) { return (unsigned)(__tls_end - __tls_start); }
unsigned template_alignment(void) { return (unsigned)__tls_align; }

__attribute__((noinline)) int *address_of_calls(void) { return &calls; }
unsigned address_of_mixed(void) { return (unsigned)&aligned.mixed; }

/* How often the running thread has called this, from 6 on, and how often all have. */
unsigned count(unsigned number)
{
	++*address_of_calls();
	all_calls++;
	sums[number & 3] += number;
	aligned.mixed += aligned.first + aligned.name[0];
	return (unsigned)calls * 1000 + (unsigned)all_calls;
}

unsigned sum(unsigned index) { return (unsigned)sums[index & 3]; }
unsigned mixed(void) { return (unsigned)aligned.mixed; }

/* The larger and the smaller, signed and unsigned: what was there, mixed with what is. */
#define CHOOSE(name, operation, type) \
unsigned name(unsigned old, unsigned new) \
{ \
	static type cell; \
	cell = (type)old; \
	unsigned before = (unsigned)operation(&cell, (type)new, __ATOMIC_SEQ_CST); \
	return before == old ? (unsigned)cell : 0xdead; \
}
CHOOSE(signed_max, __atomic_fetch_max, int)
CHOOSE(signed_min, __atomic_fetch_min, int)
CHOOSE(unsigned_max, __atomic_fetch_max, unsigned)
CHOOSE(unsigned_min, __atomic_fetch_min, unsigned)

/* Constructors, out of the order of their priorities. The test calls what is in the table. */
typedef void (*function)(void);
extern __attribute__((weak)) const function __init_array_start, __init_array_end;
static unsigned order;
__attribute__((constructor)) static void last(void) { order = order * 10 + 3; }
__attribute__((constructor(200))) static void second(void) { order = order * 10 + 2; }
__attribute__((constructor(101))) static void first(void) { order = order * 10 + 1; }
unsigned construct(void)
{
	const function *each;

	for (each = &__init_array_start; each != &__init_array_end; each++)
		(*each)();
	return order;
}
