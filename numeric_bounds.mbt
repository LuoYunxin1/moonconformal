///|
/// Order-preserving IEEE-754 keys; the finite range excludes NaNs/infinities.
fn float_key(value : Double) -> UInt64 {
  let bits = value.reinterpret_as_uint64()
  if (bits & 0x8000000000000000UL) != 0UL {
    bits ^ 0xffffffffffffffffUL
  } else {
    bits ^ 0x8000000000000000UL
  }
}

///|
fn key_float(key : UInt64) -> Double {
  let bits = if (key & 0x8000000000000000UL) != 0UL {
    key ^ 0x8000000000000000UL
  } else {
    key ^ 0xffffffffffffffffUL
  }
  bits.reinterpret_as_double()
}

///|
/// Invert the *computed* monotone score, not rounded algebraic rearrangements.
/// (y-center)/scale <= q can hold even when y > fl(center+fl(q*scale)).
/// The normal path checks adjacent floats; cancellation falls back to at most
/// 64 bisections over finite binary64 values. Signed q supports CQR/tails.
fn score_upper(center : Double, q : Double, scale : Double) -> Double {
  let guess = center + q * scale
  let minimum = 0x0010000000000000UL
  let maximum = 0xffefffffffffffffUL
  if finite(guess) {
    let key = float_key(guess)
    if (guess - center) / scale <= q {
      if key == maximum || (key_float(key + 1UL) - center) / scale > q {
        return guess
      }
    } else if key > minimum && (key_float(key - 1UL) - center) / scale <= q {
      return key_float(key - 1UL)
    }
  }
  let mut low = minimum
  let mut high = maximum
  if (key_float(low) - center) / scale > q {
    return @double.neg_infinity
  }
  while low < high {
    let mid = low + (high - low) / 2UL + 1UL
    if (key_float(mid) - center) / scale <= q {
      low = mid
    } else {
      high = mid - 1UL
    }
  }
  key_float(low)
}

///|
fn score_lower(center : Double, q : Double, scale : Double) -> Double {
  -score_upper(-center, q, scale)
}

///|
/// Inverting a signed score can leave no finite solution on one side.
/// Those sentinels are not endpoint values (unlike a genuinely unbounded side).
fn signed_interval(lower : Double, upper : Double) -> Interval {
  if lower.is_pos_inf() || upper == @double.neg_infinity {
    { lower: 1.0, upper: 0.0, }
  } else {
    { lower, upper, }
  }
}

///|
fn scaled_interval(
  center : Double,
  q : Double,
  scale : Double,
) -> Interval raise ConformalError {
  // Preserve the existing explicit overflow policy, including finite q*scale.
  checked_interval(center, q * scale) |> ignore
  if q.is_pos_inf() {
    return { lower: @double.neg_infinity, upper: @double.infinity, }
  }
  {
    lower: score_lower(center, q, scale),
    upper: score_upper(center, q, scale),
  }
}
