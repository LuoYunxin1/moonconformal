///|
test "two separately calibrated tails retain signed residuals" {
  let s = tail_scores([1.0, 2.0, 3.0, 4.0], [0.0, 0.0, 0.0, 0.0])
  assert_eq(s.count(), 4)
  let p = predict_tails(s, [10.0], 0.4, 0.5)[0]
  assert_eq(p.lower, 11.0)
  assert_eq(p.upper, 14.0)
}

///|
test "both tails share one discrete exclusion budget even below a grid point" {
  // The rounded products separately admit 1/21 and 4/21. Together 5/21
  // exceeds the requested level by one ULP, so only four misses are allowed.
  let s = tail_scores(
    Array::makei(20, i => (i + 1).to_double()),
    Array::make(20, 0.0),
  )
  let grid = 5.0 / 21.0
  let below = (grid.reinterpret_as_uint64() - 1UL).reinterpret_as_double()
  let p = predict_tails(s, [0.0], below, 0.2)[0]
  assert_eq(p.lower, 1.0)
  assert_eq(p.upper, 18.0)
  assert_eq(predict_tails(s, [0.0], grid, 0.2)[0].upper, 17.0)
}

///|
test "leave one out bounds the total number of tail misses on the p grid" {
  for size in [6, 12, 21, 28] {
    for k in 2..<size {
      let grid = k.to_double() / size.to_double()
      let below = (grid.reinterpret_as_uint64() - 1UL).reinterpret_as_double()
      for fraction in [0.2, 0.5, 0.8, 1.0 / k.to_double()] {
        for alpha in [below, grid] {
          let mut misses = 0
          for held in 0..<size {
            let values = Array::makei(size - 1, i => {
              if i < held {
                i.to_double()
              } else {
                (i + 1).to_double()
              }
            })
            let tails = tail_scores(values, Array::make(size - 1, 0.0))
            let pred = predict_tails(tails, [0.0], alpha, fraction)[0]
            if !pred.contains(held.to_double()) {
              misses += 1
            }
          }
          assert_true(misses.to_double() / size.to_double() <= alpha)
        }
      }
    }
  }
}

///|
test "increasing total alpha never reassigns an earlier upper exclusion" {
  let s = tail_scores(
    Array::makei(10, i => (i + 1).to_double()),
    Array::make(10, 0.0),
  )
  let grid = 9.0 / 11.0
  let first = (grid.reinterpret_as_uint64() - 2UL).reinterpret_as_double()
  let next = (grid.reinterpret_as_uint64() - 1UL).reinterpret_as_double()
  // At first, six upper and two lower exclusions already fit in the budget.
  // At next, the lower product rounds up, but the total still permits eight.
  for alpha in [first, next, grid] {
    let p = predict_tails(s, [0.0], alpha, 1.0 / 3.0)[0]
    assert_eq(p.upper, 5.0)
    assert_eq(p.lower, if alpha == grid { 3.0 } else { 2.0 })
  }
}
