///|
test "mail regression accepted absolute score must contain truth across cancellation" {
  let scores = absolute_scores([-1.0], [1.0e16])
  assert_true(scores.values()[0] <= scores.threshold(0.5))
  assert_true(predict_absolute(scores, [1.0e16], 0.5)[0].contains(-1.0))
}

///|
test "mail regression accepted normalized score must contain truth" {
  let scores = scaled_scores([-1.0], [1.0e16], [3.0])
  assert_true(predict_scaled(scores, [1.0e16], [3.0], 0.5)[0].contains(-1.0))
}

///|
test "mail classifier restores every exported finite RAPS state" {
  let model = calibrate_classifier([[1.0, 0.0, 0.0]], [0], Raps(1.0e308, 2))
  let restored = ClassCalibrator::from_snapshot(model.to_snapshot())
  assert_eq(restored.to_snapshot(), model.to_snapshot())
}

///|
test "mail APS snapshot accepts its own tolerance boundary scores" {
  let row = Array::make(10, 2.938638401187186e-11)
  row[9] = 0.9999999998355223
  let model = calibrate_classifier([row], [8], Aps)
  let restored = ClassCalibrator::from_snapshot(model.to_snapshot())
  assert_eq(restored.to_snapshot(), model.to_snapshot())
  assert_eq(restored.predict([row], 0.5), model.predict([row], 0.5))
}

///|
test "mail all regression families retain admissible cancellation truths" {
  let ys = [-1.0, 1.0, -5.0e-324, 5.0e-324, 0.1, -0.1]
  for center in [1.0e16, -1.0e16, 1.0, -1.0] {
    for y in ys {
      let absolute = absolute_scores([y], [center])
      assert_true(predict_absolute(absolute, [center], 0.5)[0].contains(y))
      let grouped = grouped_scores(absolute.values(), ["g"])
      assert_true(
        predict_grouped_absolute(grouped, [center], ["g"], 0.5)[0].contains(y),
      )
      let cqr = cqr_scores([y], [center], [center])
      assert_true(predict_cqr(cqr, [center], [center], 0.5)[0].contains(y))
      let tails = tail_scores([y], [center])
      assert_true(predict_tails(tails, [center], 0.8, 0.5)[0].contains(y))
      for scale in [1.0, 3.0, 1.0e-200, 1.0e200] {
        let scaled = scaled_scores([y], [center], [scale])
        assert_true(
          predict_scaled(scaled, [center], [scale], 0.5)[0].contains(y),
        )
        let vectors = calibrate_vectors([[y]], [[center]], [[scale]])
        assert_true(
          vectors.predict([[center]], [[scale]], 0.5)[0][0].contains(y),
        )
      }
      let cv = cvplus_calibrate([y, y], [center, center], [0, 1], 2)
      assert_true(cv.predict([[center, center]], 0.4)[0].contains(y))
    }
  }
}

///|
test "mail endpoint boundaries exactly invert computed scores" {
  for center in [-1.0e16, -10.0, -1.0, 0.0, 1.0, 10.0, 1.0e16] {
    for q in [0.0, 5.0e-324, 0.1, 1.0, 5.0, 1.0e16] {
      for scale in [1.0, 3.0, 1.0e-200, 1.0e200] {
        let result = scaled_interval(center, q, scale)
        assert_true((result.upper - center).abs() / scale <= q)
        assert_true((result.lower - center).abs() / scale <= q)
        assert_true(
          (key_float(float_key(result.upper) + 1UL) - center).abs() / scale > q,
        )
        assert_true(
          (key_float(float_key(result.lower) - 1UL) - center).abs() / scale > q,
        )
      }
    }
  }
}

///|
test "mail classification rule snapshots retain scores pvalues and sets" {
  let edge = Array::make(10, 2.938638401187186e-11)
  edge[9] = 0.9999999998355223
  for row in [edge, [0.5, 0.5], [1.0, 0.0], [5.0e-324, 1.0]] {
    for rule in [Lac, Aps, Raps(0.0, 0), Raps(0.1, 1), Raps(1.0e-300, 0)] {
      let model = calibrate_classifier([row], [row.length() - 2], rule)
      let restored = ClassCalibrator::from_snapshot(model.to_snapshot())
      assert_eq(restored.to_snapshot(), model.to_snapshot())
      assert_eq(restored.p_values([row]), model.p_values([row]))
      for alpha in [0.1, 0.5, 0.9] {
        assert_eq(restored.predict([row], alpha), model.predict([row], alpha))
      }
    }
  }
  let scores = Scores::new([
    -1.7976931348623157e308, -5.0e-324, 0.0, 5.0e-324, 1.7976931348623157e308,
  ])
  assert_eq(
    Scores::from_snapshot(scores.to_snapshot()).values(),
    scores.values(),
  )
}
