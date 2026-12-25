///|
/// Separate tail calibration, using a union bound for the requested total error.
pub struct TailScores {
  priv low : Scores
  priv high : Scores
}

///|
pub fn tail_scores(
  truth : Array[Double],
  prediction : Array[Double],
) -> TailScores raise ConformalError {
  validate_values(truth, "truth")
  validate_values(prediction, "prediction")
  same_length(truth.length(), prediction.length())
  let low = []
  let high = []
  for i in 0..<truth.length() {
    let residual = truth[i] - prediction[i]
    if !finite(residual) {
      raise Invalid("tail residual overflow")
    }
    low.push(-residual)
    high.push(residual)
  }
  { low: Scores::new(low), high: Scores::new(high), }
}

///|
pub fn TailScores::count(self : TailScores) -> Int32 {
  self.low.count()
}

///|
/// low_fraction allocates total alpha to the lower-tail failure event.
pub fn predict_tails(
  scores : TailScores,
  prediction : Array[Double],
  alpha : Double,
  low_fraction : Double,
) -> Array[Interval] raise ConformalError {
  validate_alpha(alpha)
  validate_alpha(low_fraction)
  validate_values(prediction, "prediction")
  let low_alpha = alpha * low_fraction
  let high_alpha = alpha * (1.0 - low_fraction)
  let n = scores.count()
  let low_rank = conformal_rank(n, low_alpha)
  let high_rank = conformal_rank(n, high_alpha)
  let d = n + 1
  let low_count = d - low_rank
  let high_count = d - high_rank
  let budget = d - conformal_rank(n, alpha)
  let (lo_rank, hi_rank) = if low_count + high_count <= budget {
    (low_rank, high_rank)
  } else {
    // Rounding can promote both products just below a total grid point.
    // The grid spacing is at least 1/100001, so only one excess rank is
    // possible. Walk back the few ULPs to the last unambiguous allocation.
    // Keep the earlier crossing (lower on a tie) to preserve nested sets.
    let low_grid = low_count.to_double() / d.to_double()
    let high_grid = high_count.to_double() / d.to_double()
    let mut prev = alpha
    while prev * low_fraction >= low_grid &&
          prev * (1.0 - low_fraction) >= high_grid {
      prev = (prev.reinterpret_as_uint64() - 1UL).reinterpret_as_double()
    }
    if prev * (1.0 - low_fraction) >= high_grid {
      (low_rank + 1, high_rank)
    } else {
      (low_rank, high_rank + 1)
    }
  }
  let lo = scores.low.threshold_at_rank(lo_rank)
  let hi = scores.high.threshold_at_rank(hi_rank)
  let out = []
  for center in prediction {
    let lower = if lo.is_pos_inf() { @double.neg_infinity } else { center - lo }
    let upper = if hi.is_pos_inf() { @double.infinity } else { center + hi }
    if (!lo.is_pos_inf() && !finite(lower)) ||
      (!hi.is_pos_inf() && !finite(upper)) {
      raise Invalid("tail endpoint overflow")
    }
    out.push(
      signed_interval(
        if lo.is_pos_inf() {
          lower
        } else {
          score_lower(center, lo, 1.0)
        },
        if hi.is_pos_inf() {
          upper
        } else {
          score_upper(center, hi, 1.0)
        },
      ),
    )
  }
  out
}
