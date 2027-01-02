/*
 * Code the translator does not handle and must refuse by name: long double,
 * which is 128 bits wide for this target, is outside its scope. The tests check
 * that every case is reported, with the function it was found in.
 */

long double scale(long double x, long double y)
{
	return x * y + x;
}

long double halve_twice(long double x, long double y)
{
	return (x - y) / y / y;
}
