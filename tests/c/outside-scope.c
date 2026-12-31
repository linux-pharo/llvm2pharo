/*
 * Code the translator does not handle and must refuse by name: floating point
 * is outside its scope. The tests check that every case is reported, with the
 * function it was found in.
 */

double scale(double x, double y)
{
	return x * y + x;
}

float halve_twice(float x, float y)
{
	return (x - y) / y / y;
}
