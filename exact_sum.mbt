///|
/// All finite binary64 numbers are signed multiples of 2^-1074. Normal
/// significands include an implicit one; subnormals use the same unit directly.
fn binary_units(value : Double) -> @bigint.BigInt {
  let bits = value.abs().reinterpret_as_uint64()
  let exponent = (bits >> 52).to_int()
  let fraction = bits & 0xfffffffffffffUL
  let units = if exponent == 0 {
    @bigint.BigInt::from_uint64(fraction)
  } else {
    @bigint.BigInt::from_uint64(fraction | 0x10000000000000UL) << (exponent - 1)
  }
  if value < 0.0 {
    -units
  } else {
    units
  }
}

///|
/// Nonnegative sum in binary_units. Do not round individual widths or lose
/// the remainder of division by count: either could change the last bit.
fn mean_from_units(total : @bigint.BigInt, count : Int32) -> Double {
  let n = @bigint.BigInt::from_int(count)
  let whole = total / n
  let shift = (whole.bit_length() - 53).max(0)
  if shift > 2045 {
    return @double.infinity
  }
  let significand = whole >> shift
  let divisor = n << shift
  let twice_remainder = (total - significand * divisor) << 1
  let mut mantissa = significand.to_uint64()
  if twice_remainder > divisor ||
    (twice_remainder == divisor && (mantissa & 1UL) != 0UL) {
    mantissa += 1UL
  }
  // The hidden bit increments the biased exponent. A rounding carry also
  // propagates naturally across the subnormal and infinity boundaries.
  ((shift.to_uint64() << 52) + mantissa).reinterpret_as_double()
}
