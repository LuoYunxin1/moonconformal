///|
test "compensated exponents preserve thresholds, groups and interval membership" {
  // The first nonzero digit is at decimal place 100000, so this is 10.
  let ten = "0." + String::make(99999, '0') + "1e100001"
  let scores = Scores::from_snapshot(
    "{\"schema\":1,\"kind\":\"scores\",\"scores\":[\{ten}]}",
  )
  assert_eq(scores.threshold(0.5), 10.0)
  assert_true(predict_absolute(scores, [0.0], 0.5)[0].contains(5.0))
  let groups = GroupScores::from_snapshot(
    "{\"schema\":1,\"kind\":\"groups\",\"groups\":[{\"name\":\"A\",\"scores\":[-\{ten}]}]}",
  )
  assert_eq(groups.get("A").threshold(0.5), -10.0)
  let rows = intervals_from_json(
    "{\"schema\":1,\"kind\":\"intervals\",\"rows\":[{\"lower\":5,\"upper\":\{ten}}]}",
  )
  assert_false(rows[0].is_empty())
  assert_eq(rows[0].upper, 10.0)
}

///|
test "compensated exponents cannot disguise a wrong version or LAC score" {
  let ten = "0." + String::make(99999, '0') + "1e100001"
  assert_true(
    try {
      Scores::from_snapshot(
        "{\"schema\":\{ten},\"kind\":\"scores\",\"scores\":[1]}",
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
        "{\"schema\":1,\"kind\":\"classifier\",\"classes\":2,\"rule\":\"lac\",\"penalty\":0,\"after\":0,\"scores\":[\{ten}]}",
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
test "long equivalent decimal integers work for versions, labels and RAPS" {
  let prefix = "0." + String::make(100000, '0')
  let one = prefix + "1E+0100001"
  let ten = prefix + "1e100002"
  let twenty = prefix + "2e100002"
  let (classes, rows) = sets_from_json(
    "{\"schema\":\{one},\"kind\":\"sets\",\"classes\":\{twenty},\"rows\":[[\{ten}]]}",
  )
  assert_eq(classes, 20)
  assert_eq(rows, [[10]])
  let model = ClassCalibrator::from_snapshot(
    "{\"schema\":1,\"kind\":\"classifier\",\"classes\":20,\"rule\":\"raps\",\"penalty\":\{ten},\"after\":\{ten},\"scores\":[1]}",
  )
  assert_true(model.rule is Raps(10.0, 10))
}

///|
test "long numbers distinguish cancellation, subnormals, actual zero and range errors" {
  let zeros = String::make(100001, '0')
  let fraction = "0." + zeros
  assert_eq(snapshot_number(snapshot_parse("-12" + zeros + "e-100002")), -1.2)
  assert_eq(snapshot_number(snapshot_parse(fraction + "5e99678")), 5.0e-324)
  assert_eq(
    snapshot_number(snapshot_parse("-" + fraction + "e9999999999999")).reinterpret_as_uint64(),
    (-0.0).reinterpret_as_uint64(),
  )
  for
    s in [
      fraction + "1e99678",
      fraction + "2e100310",
      fraction + "1e9999999999999",
      "1" + zeros + "e-9999999999999",
    ] {
    assert_true(
      try {
        snapshot_number(snapshot_parse(s)) |> ignore
        false
      } catch {
        Invalid(_) => true
        _ => false
      },
    )
  }
}

///|
test "a distant final digit breaks a rounding tie but cannot fake an integer" {
  let zeros = String::make(100001, '0')
  // Exactly halfway between 1 and its successor in binary64.
  let tie = "1.00000000000000011102230246251565404236316680908203125" + zeros
  assert_eq(snapshot_number(snapshot_parse(tie)), 1.0)
  assert_eq(snapshot_number(snapshot_parse(tie + "1")), 1.0000000000000002)
  assert_true(
    try {
      snapshot_integer(snapshot_parse("1." + zeros + "1"), 1, 1) |> ignore
      false
    } catch {
      Invalid(_) => true
      _ => false
    },
  )
}
