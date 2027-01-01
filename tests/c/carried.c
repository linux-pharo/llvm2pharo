/*
 * Floating-point values that are carried and not computed with: loaded,
 * stored, passed, answered, chosen, constants. What a program does that
 * reads a number and writes it down again, such as a compiler.
 */
#include <stdarg.h>

union wide { double value; unsigned long long bits; };
union narrow { float value; unsigned int bits; };

double wide_cell;
float narrow_cell;
double wide_table[4] = { 0.1, -2.5, 4195835.0, 1e300 };
float narrow_table[4] = { 0.1f, -2.5f, 3145727.0f, 1e30f };

__attribute__((noinline)) double choose_wide(double a, double b, int which)
{
	wide_cell = which & 1 ? a : b;
	return which & 2 ? wide_cell : -0.0;
}

__attribute__((noinline)) float choose_narrow(float a, float b, int which)
{
	narrow_cell = which & 1 ? a : b;
	return which & 2 ? narrow_cell : 0.1f;
}

unsigned long long pass_wide(unsigned long long a, unsigned long long b, int which)
{
	union wide x = { .bits = a }, y = { .bits = b }, z;

	z.value = choose_wide(x.value, y.value, which);
	return z.bits;
}

unsigned int pass_narrow(unsigned int a, unsigned int b, int which)
{
	union narrow x = { .bits = a }, y = { .bits = b }, z;

	z.value = choose_narrow(x.value, y.value, which);
	return z.bits;
}

/* Out of the initial memory, and into it: the last one written comes back. */
unsigned long long wide_entry(int index, unsigned long long bits)
{
	union wide x = { .value = wide_table[index & 3] }, y = { .bits = bits };

	wide_table[3] = y.value;
	return x.bits;
}

unsigned int narrow_entry(int index, unsigned int bits)
{
	union narrow x = { .value = narrow_table[index & 3] }, y = { .bits = bits };

	narrow_table[3] = y.value;
	return x.bits;
}

__attribute__((noinline)) static double last_of(int count, ...)
{
	va_list list;
	double value = 1.0;

	va_start(list, count);
	while (count--)
		value = va_arg(list, double);
	va_end(list);
	return value;
}

unsigned long long through_a_list(unsigned long long a, unsigned long long b, int count)
{
	union wide x = { .bits = a }, y = { .bits = b }, z;

	z.value = last_of(count & 3, x.value, y.value, 3.5);
	return z.bits;
}
