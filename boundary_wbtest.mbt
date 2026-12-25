///|
test "signed score inversion returns usable empty sets at both finite limits" {
  let max = 1.7976931348623157e308
  let cqr = cqr_scores([1.0], [0.0], [2.0])
  for sign in [1.0, -1.0] {
    let x = sign * max
    let tails = tail_scores(Array::make(14, sign), Array::make(14, 0.0))
    let fraction = if sign > 0.0 { 0.75 } else { 0.25 }
    let rows = [
      predict_cqr(cqr, [x], [x], 0.5)[0],
      predict_tails(tails, [x], 0.1, fraction)[0],
      predict_tails(tails, [x], 0.2, 0.5)[0],
    ]
    for item in intervals_from_json(intervals_to_json(rows)) {
      assert_true(item.is_empty())
      assert_eq(item.width(), 0.0)
      assert_eq(evaluate_intervals([x], [item]).empty, 1)
    }
    let bounded = predict_tails(tails, [0.0], 0.1, fraction)[0]
    assert_true(bounded.contains(sign))
    assert_eq(evaluate_intervals([sign], [bounded]).unbounded, 1)
  }
}

///|
test "classifier snapshot checks rule ranges and gaps between regularized ranks" {
  for
    (rule, penalty, after, score) in [
      ("lac", 0, 0, "1.00000000005"),
      ("aps", 0, 0, "0.1"),
      ("raps", 1, 0, "0.7"),
      ("raps", 2, 1, "1.75"),
      ("raps", 2, 1, "2.9"),
    ] {
    let text = "{\"schema\":1,\"kind\":\"classifier\",\"classes\":2,\"rule\":\"\{rule}\",\"penalty\":\{penalty},\"after\":\{after},\"scores\":[\{score}]}"
    assert_true(
      try {
        ClassCalibrator::from_snapshot(text) |> ignore
        false
      } catch {
        Invalid(_) => true
        _ => false
      },
    )
  }
  for n in [2, 3, 1024] {
    let row = Array::make(n, (1.0 - 9.99e-11) / n.to_double())
    for rule in [Lac, Aps, Raps(2.0, 1), Raps(0.1, 0), Raps(1.0e308, n - 1)] {
      let model = calibrate_classifier([row, row], [0, n - 1], rule)
      let restored = ClassCalibrator::from_snapshot(model.to_snapshot())
      assert_eq(restored.p_values([row]), model.p_values([row]))
    }
  }
}

///|
test "probability tolerance is independent of column order on both sides" {
  let x = 0.49999999990000005
  for rule in [Lac, Aps, Raps(0.1, 1)] {
    let good = [[0.1, 0.4, x], [x, 0.4, 0.1]]
    let fit = calibrate_classifier(good, [1, 1], rule)
    fit.predict(good, 0.5) |> ignore
    fit.p_values(good) |> ignore
    for i in [0, 511, 1023] {
      let bad = Array::make(1024, 9.78e-14)
      bad[i] = 1.0
      assert_true(
        try {
          label_scores(bad, rule) |> ignore
          false
        } catch {
          Invalid(_) => true
          _ => false
        },
      )
    }
  }
}

///|
test "mean width rounds once at overflow, including grouped and vector reports" {
  let a : Interval = {
    lower: -1.3482698511467367e308,
    upper: 1.3482698511467367e308,
  }
  for b in [8.988465674311579e307, 8.98846567431158e307] {
    let other : Interval = { lower: 0.0, upper: b, }
    let max = 1.7976931348623157e308
    let group = evaluate_grouped_intervals([0.0, 0.0], [a, other], ["x", "x"])[0].metrics
    assert_eq(group.mean_width, max)
    assert_eq(group.unbounded, 0)
    assert_eq(
      evaluate_vectors([[0.0], [0.0]], [[other], [a]]).per_dimension[0].mean_width,
      max,
    )
  }
  assert_true(evaluate_intervals([0.0], [a]).mean_width.is_pos_inf())
  let zero : Interval = { lower: 0.0, upper: 0.0, }
  let tiny : Interval = { lower: 0.0, upper: 5.0e-324, }
  let triple : Interval = { lower: 0.0, upper: 1.5e-323, }
  assert_eq(evaluate_intervals([0.0, 0.0], [tiny, zero]).mean_width, 0.0)
  assert_eq(evaluate_intervals([0.0, 0.0], [triple, zero]).mean_width, 1.0e-323)
}

///|
test "CV+ sentinel ranks need no candidate arithmetic but still validate input" {
  let cv = cvplus_calibrate([1.0e308, 1.0e308], [0.0, 0.0], [0, 1], 2)
  let row = [1.0e308, 1.0e308]
  let result = cv.predict([row], 0.1)[0]
  assert_eq(result.lower, @double.neg_infinity)
  assert_eq(result.upper, @double.infinity)
  for bad in [[1.0], [0.0, @double.infinity]] {
    assert_true(
      try {
        cv.predict([row, bad], 0.1) |> ignore
        false
      } catch {
        Invalid(_) => true
        _ => false
      },
    )
  }
  assert_true(
    try {
      cv.predict([row], 0.4) |> ignore
      false
    } catch {
      Invalid(_) => true
      _ => false
    },
  )
}

///|
test "large split roles remain indexable with a separate extraction budget" {
  let ids = Array::makei(100001, i => i + 1)
  let values = Array::make(100003, 1.0)
  let cal = data_split(100003, [0], ids, [100002])
  let eval = data_split(100003, [0], [100002], ids)
  let (_, rows, _) = cal.indices()
  assert_eq(rows.length(), 100001)
  assert_true(
    try {
      cal.calibration_values(values) |> ignore
      false
    } catch {
      ResourceLimit(_) => true
      _ => false
    },
  )
  assert_true(
    try {
      eval.evaluation_values(values) |> ignore
      false
    } catch {
      ResourceLimit(_) => true
      _ => false
    },
  )
  assert_eq(eval.calibration_values(values), [1.0])
  assert_eq(cal.evaluation_values(values), [1.0])
}

///|
test "nonzero JSON decimals must not silently become zero in restored states" {
  for value in ["1e-400", "-1e-400", "2.4703282292062327e-324", "1e-999999999"] {
    assert_true(
      try {
        Scores::from_snapshot(
          "{\"schema\":1,\"kind\":\"scores\",\"scores\":[\{value}]}",
        )
        |> ignore
        false
      } catch {
        Invalid(_) => true
        _ => false
      },
    )
    assert_true(
      try {
        intervals_from_json(
          "{\"schema\":1,\"kind\":\"intervals\",\"rows\":[{\"lower\":\{value},\"upper\":0}]}",
        )
        |> ignore
        false
      } catch {
        Invalid(_) => true
        _ => false
      },
    )
    assert_true(
      try {
        ClassCalibrator::from_snapshot(
          "{\"schema\":1,\"kind\":\"classifier\",\"classes\":2,\"rule\":\"raps\",\"penalty\":\{value},\"after\":1,\"scores\":[0.5]}",
        )
        |> ignore
        false
      } catch {
        Invalid(_) => true
        _ => false
      },
    )
    assert_true(
      try {
        GroupScores::from_snapshot(
          "{\"schema\":1,\"kind\":\"groups\",\"groups\":[{\"name\":\"g\",\"scores\":[\{value}]}]}",
        )
        |> ignore
        false
      } catch {
        Invalid(_) => true
        _ => false
      },
    )
  }
  let scores = Scores::from_snapshot(
    "{\"schema\":1,\"kind\":\"scores\",\"scores\":[0.000e-400, -0e+400, -5e-324,5e-324]}",
  )
  assert_eq(scores.values(), [-5.0e-324, 0.0, 0.0, 5.0e-324])
}
