///|
test "normalized scores use test scales and reject zero" {
  let s = scaled_scores([2.0, 6.0, 12.0, 20.0], [0.0, 0.0, 0.0, 0.0], [
    1.0, 2.0, 3.0, 4.0,
  ])
  let interval = predict_scaled(s, [10.0], [2.0], 0.2)[0]
  // fl((y-10)/2) == -5 for a small negative y as well as for zero.
  // The score-defined closed set therefore extends just below real-arithmetic 0.
  assert_eq(interval.lower, -8.881784197001252e-16)
  assert_true(interval.contains(0.0))
  assert_true(
    try {
      scaled_scores([1.0], [0.0], [0.0]) |> ignore
      false
    } catch {
      _ => true
    },
  )
}
