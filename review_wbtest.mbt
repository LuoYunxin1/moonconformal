///|
test "review path preserves admissible truths and matches single predictions" {
  for center in [1.0e16, -1.0e16] {
    let truth = if center > 0.0 { -1.0 } else { 1.0 }
    let scores = absolute_scores([truth], [center])
    let levels = [0.5, 0.1, 0.9, 0.5]
    let path = interval_path(scores, center, levels)
    for i in 0..<levels.length() {
      assert_true(path[i].contains(truth))
      let expected = predict_absolute(scores, [center], levels[i])[0]
      assert_eq(path[i].lower, expected.lower)
      assert_eq(path[i].upper, expected.upper)
    }
  }
}

///|
test "review mean width preserves subnormal means" {
  let tiny : Interval = { lower: 0.0, upper: 5.0e-324, }
  assert_eq(evaluate_intervals([0.0, 0.0], [tiny, tiny]).mean_width, 5.0e-324)
}

///|
test "review aggregate width can be finite even when a single width overflows" {
  let wide : Interval = { lower: -1.0e308, upper: 1.0e308, }
  let point : Interval = { lower: 0.0, upper: 0.0, }
  let report = evaluate_intervals([0.0, 0.0], [wide, point])
  assert_eq(report.mean_width, 1.0e308)
  assert_eq(report.unbounded, 0)
}

///|
test "review exact schema version cannot round down to one" {
  assert_true(
    try {
      Scores::from_snapshot(
        "{\"schema\":1.00000000000000001,\"kind\":\"scores\",\"scores\":[1]}",
      )
      |> ignore
      false
    } catch {
      Invalid(_) => true
      _ => false
    },
  )
}

///|
test "review label cannot underflow to integer zero" {
  assert_true(
    try {
      sets_from_json(
        "{\"schema\":1,\"kind\":\"sets\",\"classes\":2,\"rows\":[[1e-400]]}",
      )
      |> ignore
      false
    } catch {
      Invalid(_) => true
      _ => false
    },
  )
}

///|
test "review parser actually enforces depth twelve" {
  snapshot_parse("[[[[[[[[[[[[0]]]]]]]]]]]]") |> ignore
  assert_true(
    try {
      snapshot_parse("[[[[[[[[[[[[[0]]]]]]]]]]]]]") |> ignore
      false
    } catch {
      Invalid(_) => true
      _ => false
    },
  )
}

///|
test "review distinguish underflowed tail allocation from a positive subnormal" {
  let scores = tail_scores([1.0, 2.0], [0.0, 0.0])
  let both = predict_tails(scores, [1.0], 1.0e-323, 0.5)[0]
  assert_eq(both.lower, @double.neg_infinity)
  assert_eq(both.upper, @double.infinity)
  assert_true(
    try {
      predict_tails(scores, [1.0], 0.5, 5.0e-324) |> ignore
      false
    } catch {
      Invalid(_) => true
      _ => false
    },
  )
}

///|
test "review integer fields allow equivalent exponent forms, not rounded fractions" {
  let (classes, rows) = sets_from_json(
    "{\"schema\":10e-1,\"kind\":\"sets\",\"classes\":0.2E+1,\"rows\":[[-0.000e-9,1.000]]}",
  )
  assert_eq(classes, 2)
  assert_eq(rows, [[0, 1]])
  for
    text in [
      "{\"schema\":1,\"kind\":\"sets\",\"classes\":2.00000000000000001,\"rows\":[[]]}",
      "{\"schema\":1,\"kind\":\"sets\",\"classes\":2,\"rows\":[[0.99999999999999999999]]}",
      "{\"schema\":1,\"kind\":\"sets\",\"classes\":2,\"rows\":[[-1e-999999999999999999999]]}",
      "{\"schema\":1,\"kind\":\"sets\",\"classes\":2,\"rows\":[[100000000000000001e-17]]}",
    ] {
    assert_true(
      try {
        sets_from_json(text) |> ignore
        false
      } catch {
        Invalid(_) => true
        _ => false
      },
    )
  }
  assert_true(
    try {
      ClassCalibrator::from_snapshot(
        "{\"schema\":1,\"kind\":\"classifier\",\"classes\":2,\"rule\":\"raps\",\"penalty\":0.1,\"after\":1e-400,\"scores\":[0.25]}",
      )
      |> ignore
      false
    } catch {
      Invalid(_) => true
      _ => false
    },
  )
  assert_eq(
    Scores::from_snapshot(
      "{\"schema\":1.0,\"kind\":\"scores\",\"scores\":[0.25,-1.5]}",
    ).values(),
    [-1.5, 0.25],
  )
}

///|
test "review grouped and vector width statistics preserve scale and empty sets" {
  let wide : Interval = { lower: -1.0e308, upper: 1.0e308, }
  let tiny : Interval = { lower: 0.0, upper: 5.0e-324, }
  let empty : Interval = { lower: 2.0, upper: 1.0, }
  let group = evaluate_grouped_intervals([0.0, 0.0], [empty, wide], ["g", "g"])[0]
  assert_eq(group.metrics.mean_width, 1.0e308)
  assert_eq(group.metrics.empty, 1)
  let report = evaluate_vectors([[0.0, 0.0], [0.0, 0.0]], [
    [wide, tiny],
    [empty, tiny],
  ])
  assert_eq(report.per_dimension[0].mean_width, 1.0e308)
  assert_eq(report.per_dimension[1].mean_width, 5.0e-324)
  assert_eq(evaluate_intervals([0.0], [empty]).mean_width, 0.0)
  let overflow = evaluate_intervals([0.0], [wide])
  assert_true(overflow.mean_width.is_pos_inf())
  assert_eq(overflow.unbounded, 0)
}
