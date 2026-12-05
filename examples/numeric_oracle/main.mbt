///|
fn workflow() -> Unit raise @conformal.ConformalError {
  let intervals = []
  for (center, scale, _truth, q) in numeric_cases() {
    let scores = @conformal.Scores::new([q])
    intervals.push(@conformal.predict_scaled(scores, [center], [scale], 0.5)[0])
  }
  println(@conformal.intervals_to_json(intervals))
}

///|
fn main {
  workflow() catch {
    _ => abort("numeric oracle failed")
  }
}
