/*
 * Everything that computes with float and double, one function per instruction
 * or small group. Values come in and go out as the integers their bits make, so
 * that a reference run built by clang for the machine that runs the tests can be
 * compared bit for bit.
 *
 * Where C and LLVM leave the result open, the function says so and gives the
 * open cases one answer.
 */

typedef unsigned long long u64;
typedef long long s64;
typedef unsigned int u32;
typedef int s32;

static double d(u64 bits) { union { u64 bits; double value; } u = { .bits = bits }; return u.value; }
static float f(u32 bits) { union { u32 bits; float value; } u = { .bits = bits }; return u.value; }
static u64 qb(double value) { union { double value; u64 bits; } u = { .value = value }; return u.bits; }
static u32 fb(float value) { union { float value; u32 bits; } u = { .value = value }; return u.bits; }

/* Arithmetic. */
u64 add64(u64 a, u64 b) { return qb(d(a) + d(b)); }
u64 sub64(u64 a, u64 b) { return qb(d(a) - d(b)); }
u64 mul64f(u64 a, u64 b) { return qb(d(a) * d(b)); }
u64 div64(u64 a, u64 b) { return qb(d(a) / d(b)); }
u64 neg64(u64 a) { return qb(-d(a)); }
u32 add32(u32 a, u32 b) { return fb(f(a) + f(b)); }
u32 sub32(u32 a, u32 b) { return fb(f(a) - f(b)); }
u32 mul32(u32 a, u32 b) { return fb(f(a) * f(b)); }
u32 div32(u32 a, u32 b) { return fb(f(a) / f(b)); }
u32 neg32(u32 a) { return fb(-f(a)); }
/* Each operation of a float is rounded to a float before the next one. */
u32 chain32(u32 a, u32 b, u32 c) { return fb((f(a) + f(b)) * f(c) - f(a) / f(c)); }
u64 chain64(u64 a, u64 b, u64 c) { return qb((d(a) + d(b)) * d(c) - d(a) / d(c)); }

/* fmod is LLVM's frem. Which NaN a NaN operand gives is the C library's choice. */
u64 rem64(u64 a, u64 b) { double r = __builtin_fmod(d(a), d(b)); return r != r ? 1 : qb(r); }
u32 rem32(u32 a, u32 b) { float r = __builtin_fmodf(f(a), f(b)); return r != r ? 1 : fb(r); }

/* Sign and magnitude. */
u64 abs64(u64 a) { return qb(__builtin_fabs(d(a))); }
u32 abs32(u32 a) { return fb(__builtin_fabsf(f(a))); }
u64 copy64(u64 a, u64 b) { return qb(__builtin_copysign(d(a), d(b))); }
u32 copy32(u32 a, u32 b) { return fb(__builtin_copysignf(f(a), f(b))); }

/* Square root and rounding to an integer. */
u64 sqrt64(u64 a) { return qb(__builtin_sqrt(d(a))); }
u32 sqrt32(u32 a) { return fb(__builtin_sqrtf(f(a))); }
u64 floor64(u64 a) { return qb(__builtin_floor(d(a))); }
u64 ceil64(u64 a) { return qb(__builtin_ceil(d(a))); }
u64 trunc64(u64 a) { return qb(__builtin_trunc(d(a))); }
u64 rint64(u64 a) { return qb(__builtin_rint(d(a))); }
u64 nearby64(u64 a) { return qb(__builtin_nearbyint(d(a))); }
u64 round64(u64 a) { return qb(__builtin_round(d(a))); }
u64 even64(u64 a) { return qb(__builtin_roundeven(d(a))); }
u32 floor32(u32 a) { return fb(__builtin_floorf(f(a))); }
u32 ceil32(u32 a) { return fb(__builtin_ceilf(f(a))); }
u32 trunc32(u32 a) { return fb(__builtin_truncf(f(a))); }
u32 rint32(u32 a) { return fb(__builtin_rintf(f(a))); }
u32 round32(u32 a) { return fb(__builtin_roundf(f(a))); }

/* Fused multiply and add: one rounding. Which NaN is open. */
u64 fma64(u64 a, u64 b, u64 c) { double r = __builtin_fma(d(a), d(b), d(c)); return r != r ? 1 : qb(r); }
u32 fma32(u32 a, u32 b, u32 c) { float r = __builtin_fmaf(f(a), f(b), f(c)); return r != r ? 1 : fb(r); }
/* llvm.fmuladd, which the reference computes with two roundings (-ffp-contract=off). */
u64 muladd64(u64 a, u64 b, u64 c) { return qb(d(a) * d(b) + d(c)); }
u32 muladd32(u32 a, u32 b, u32 c) { return fb(f(a) * f(b) + f(c)); }

/*
 * minnum and maxnum. Left open: which zero of two, which NaN of two, and what a
 * signaling NaN does.
 */
static int signaling64(u64 a) { return d(a) != d(a) && !(a & 0x0008000000000000ull); }
static int signaling32(u32 a) { return f(a) != f(a) && !(a & 0x00400000u); }
u64 min64(u64 a, u64 b) { double r = __builtin_fmin(d(a), d(b)); return signaling64(a) || signaling64(b) || r != r ? 1 : r == 0 ? 2 : qb(r); }
u64 max64(u64 a, u64 b) { double r = __builtin_fmax(d(a), d(b)); return signaling64(a) || signaling64(b) || r != r ? 1 : r == 0 ? 2 : qb(r); }
u32 min32(u32 a, u32 b) { float r = __builtin_fminf(f(a), f(b)); return signaling32(a) || signaling32(b) || r != r ? 1 : r == 0 ? 2 : fb(r); }
u32 max32(u32 a, u32 b) { float r = __builtin_fmaxf(f(a), f(b)); return signaling32(a) || signaling32(b) || r != r ? 1 : r == 0 ? 2 : fb(r); }

/* Every predicate of fcmp, ordered and unordered, one bit each. */
#define COMPARISONS(x, y) \
	((u32)((x) == (y)) << 0 | (u32)((x) > (y)) << 1 | (u32)((x) >= (y)) << 2 | \
	 (u32)((x) < (y)) << 3 | (u32)((x) <= (y)) << 4 | (u32)__builtin_islessgreater((x), (y)) << 5 | \
	 (u32)(!__builtin_isunordered((x), (y))) << 6 | (u32)__builtin_isunordered((x), (y)) << 7 | \
	 (u32)(!__builtin_islessgreater((x), (y))) << 8 | (u32)(!((x) <= (y))) << 9 | \
	 (u32)(!((x) < (y))) << 10 | (u32)(!((x) >= (y))) << 11 | (u32)(!((x) > (y))) << 12 | \
	 (u32)((x) != (y)) << 13)
u32 compare64(u64 a, u64 b) { return COMPARISONS(d(a), d(b)); }
u32 compare32(u32 a, u32 b) { return COMPARISONS(f(a), f(b)); }
/* A comparison that a branch and a select use. */
u64 pick64(u64 a, u64 b) { return d(a) < d(b) ? a : b; }

/* Classes. clang writes some of these as fcmp and some as llvm.is.fpclass. */
u32 classify64(u64 a)
{
	double x = d(a);

	return (u32)__builtin_isnan(x) | (u32)__builtin_isinf(x) << 1 | (u32)__builtin_isfinite(x) << 2 |
	       (u32)__builtin_isnormal(x) << 3 | (u32)__builtin_signbit(x) << 4 |
	       (u32)__builtin_fpclassify(1, 2, 3, 4, 5, x) << 5;
}
u32 classify32(u32 a)
{
	float x = f(a);

	return (u32)__builtin_isnan(x) | (u32)__builtin_isinf(x) << 1 | (u32)__builtin_isfinite(x) << 2 |
	       (u32)__builtin_isnormal(x) << 3 | (u32)__builtin_signbit(x) << 4 |
	       (u32)__builtin_fpclassify(1, 2, 3, 4, 5, x) << 5;
}
u32 is_subnormal64(u64 a) { return __builtin_isfpclass(d(a), 0x0090); }
u32 is_class64(u64 a) { double x = d(a); return __builtin_isfpclass(x, 0x0041) | __builtin_isfpclass(x, 0x0128) << 1 | __builtin_isfpclass(x, 0x0204) << 2 | __builtin_isfpclass(x, 0x0003) << 3; }
u32 is_class32(u32 a) { float x = f(a); return __builtin_isfpclass(x, 0x0041) | __builtin_isfpclass(x, 0x0128) << 1 | __builtin_isfpclass(x, 0x0294) << 2 | __builtin_isfpclass(x, 0x0003) << 3; }

/* From integers, signed and unsigned. */
u64 d_from_i32(u32 a) { return qb((double)(s32)a); }
u64 d_from_u32(u32 a) { return qb((double)a); }
u64 d_from_i64(u64 a) { return qb((double)(s64)a); }
u64 d_from_u64(u64 a) { return qb((double)a); }
u32 f_from_i32(u32 a) { return fb((float)(s32)a); }
u32 f_from_u32(u32 a) { return fb((float)a); }
u32 f_from_i64(u64 a) { return fb((float)(s64)a); }
u32 f_from_u64(u64 a) { return fb((float)a); }
u64 d_from_small(u32 a) { return qb((double)(signed char)a + 1000.0 * (double)(unsigned short)a); }
u64 d_from_bool(u32 a, u32 b) { return qb((double)(a < b) + 2.0 * (double)-(a == b)); }

/*
 * To integers. C does not define a value that does not fit, so the guard is here
 * and the answer for the rest is 12345.
 */
u32 i32_from_d(u64 a) { double x = d(a); return x > -2147483649.0 && x < 2147483648.0 ? (u32)(s32)x : 12345; }
u32 u32_from_d(u64 a) { double x = d(a); return x > -1.0 && x < 4294967296.0 ? (u32)x : 12345; }
u64 i64_from_d(u64 a) { double x = d(a); return x >= -9223372036854775808.0 && x < 9223372036854775808.0 ? (u64)(s64)x : 12345; }
u64 u64_from_d(u64 a) { double x = d(a); return x > -1.0 && x < 18446744073709551616.0 ? (u64)x : 12345; }
u32 i32_from_f(u32 a) { float x = f(a); return x >= -2147483648.0f && x < 2147483648.0f ? (u32)(s32)x : 12345; }
u64 i64_from_f(u32 a) { float x = f(a); return x >= -9223372036854775808.0f && x < 9223372036854775808.0f ? (u64)(s64)x : 12345; }
u64 u64_from_f(u32 a) { float x = f(a); return x > -1.0f && x < 18446744073709551616.0f ? (u64)x : 12345; }
u32 i8_from_d(u64 a) { double x = d(a); return x > -129.0 && x < 128.0 ? (u32)(unsigned char)(signed char)x : 12345; }
u32 u16_from_d(u64 a) { double x = d(a); return x > -1.0 && x < 65536.0 ? (u32)(unsigned short)x : 12345; }

/* Between float and double. */
u64 extend(u32 a) { return qb((double)f(a)); }
u32 narrow(u64 a) { return fb((float)d(a)); }

/* Constants, and memory: a table in data, and an array on the stack. */
double constant_table[6] = { 0.1, -0.0, 1.0 / 3.0, 1e308, -4.9e-324, __builtin_inf() };
u64 constants64(u64 a, u32 which)
{
	double x = d(a);

	switch (which & 7) {
	case 0: return qb(x + 0.1);
	case 1: return qb(x * -0.0);
	case 2: return qb(x + __builtin_inf());
	case 3: return qb(x < 9007199254740993.0 ? x : __builtin_nan("7"));
	case 4: return qb(x - 4.9406564584124654e-324);
	default: return qb(x + constant_table[(which >> 3) % 6]);
	}
}
u64 stored64(u64 a, u64 b, u32 which)
{
	volatile double cells[4];

	cells[0] = d(a);
	cells[1] = d(b);
	cells[2] = cells[0] * cells[1];
	cells[3] = cells[0] + cells[1];
	return qb(cells[which & 3]);
}
/* A sum of many: the loop carries a value from one round to the next. */
u64 series64(u64 a, u32 count)
{
	double x = d(a), sum = 0.0;

	for (u32 i = 1; i <= (count & 31); i++)
		sum += x / (double)i;
	return qb(sum);
}
