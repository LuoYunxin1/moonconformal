///|
/// The rule and class count are necessary to reproduce prediction sets.
pub fn ClassCalibrator::to_snapshot(self : ClassCalibrator) -> String {
  let (rule, penalty, after) = match self.rule {
    Lac => ("lac", 0.0, 0)
    Aps => ("aps", 0.0, 0)
    Raps(penalty, after) => ("raps", penalty, after)
  }
  Json::object(
    Map([
      ("schema", Json::number(1.0)),
      ("kind", Json::string("classifier")),
      ("classes", Json::number(self.classes.to_double())),
      ("rule", Json::string(rule)),
      ("penalty", Json::number(penalty)),
      ("after", Json::number(after.to_double())),
      ("scores", Json::array(self.scores.sorted.map(x => Json::number(x)))),
    ]),
  ).stringify()
}

///|
/// The JSON lexer has checked the grammar. A nonzero decimal is integral iff
/// the exponent shifts its last significant digit to the units place or above.
fn integer_literal(text : String) -> Bool {
  let mut fraction = false
  let mut fractional_digits = 0
  let mut trailing_zeros = 0
  let mut nonzero = false
  let mut in_exponent = false
  let mut negative_exponent = false
  let mut exponent = 0
  for c in text.iter() {
    if in_exponent {
      if c == '-' {
        negative_exponent = true
      } else if c != '+' && exponent <= text.length() {
        // The parser's four-million-unit cap keeps this multiplication safe.
        exponent = exponent * 10 + (c.to_int() - '0'.to_int())
      }
    } else if c == 'e' || c == 'E' {
      in_exponent = true
    } else if c == '.' {
      fraction = true
    } else if c != '-' {
      if fraction {
        fractional_digits += 1
      }
      if c == '0' {
        trailing_zeros += 1
      } else {
        nonzero = true
        trailing_zeros = 0
      }
    }
  }
  let shift = if negative_exponent { -exponent } else { exponent }
  !nonzero || shift >= fractional_digits - trailing_zeros
}

///|
fn snapshot_integer(
  value : Json,
  low : Int32,
  high : Int32,
) -> Int32 raise ConformalError {
  let number = snapshot_number(value)
  if number < low.to_double() ||
    number > high.to_double() ||
    number.floor() != number {
    raise Invalid("snapshot integer outside range")
  }
  if value is Number(_, repr=Some(text)) && !integer_literal(text) {
    raise Invalid("expected an exact integer")
  }
  number.to_int()
}

///|
/// Restores only validated states; it cannot certify how calibration data was obtained.
pub fn ClassCalibrator::from_snapshot(
  text : String,
) -> ClassCalibrator raise ConformalError {
  let fields = snapshot_object(snapshot_parse(text), [
    "schema", "kind", "classes", "rule", "penalty", "after", "scores",
  ])
  snapshot_version(fields, "classifier")
  let classes = snapshot_integer(snapshot_field(fields, "classes"), 2, 1024)
  let penalty = snapshot_number(snapshot_field(fields, "penalty"))
  let after = snapshot_integer(snapshot_field(fields, "after"), 0, classes)
  let rule = match snapshot_field(fields, "rule") {
    String("lac") => {
      if penalty != 0.0 || after != 0 {
        raise Invalid("LAC snapshot has RAPS parameters")
      }
      Lac
    }
    String("aps") => {
      if penalty != 0.0 || after != 0 {
        raise Invalid("APS snapshot has RAPS parameters")
      }
      Aps
    }
    String("raps") => {
      if penalty < 0.0 {
        raise Invalid("negative snapshot penalty")
      }
      Raps(penalty, after)
    }
    _ => raise Invalid("unknown snapshot classification rule")
  }
  let scores = snapshot_scores(snapshot_field(fields, "scores"))
  match rule {
    Lac =>
      if scores.sorted[0] < 0.0 || scores.sorted[scores.count() - 1] > 1.0 {
        raise Invalid("LAC snapshot score outside [0,1]")
      }
    Aps | Raps(_, _) =>
      validate_cumulative_snapshot(scores, classes, penalty, after)
  }
  { scores, classes, rule, }
}

///|
/// At rank r, the largest r entries must carry at least r/classes of the
/// total mass. RAPS can leave gaps between feasible ranks. Sweep the sorted
/// scores once; both bounds are monotone (O(classes + scores), not a product).
fn validate_cumulative_snapshot(
  scores : Scores,
  classes : Int32,
  penalty : Double,
  after : Int32,
) -> Unit raise ConformalError {
  if !finite(penalty * (classes - after).to_double()) {
    raise Invalid("snapshot rule overflows at full rank")
  }
  let mut i = 0
  for rank in 1..<(classes + 1) {
    let extra = penalty * (rank - after).max(0).to_double()
    // Allow binary64 prefix summation and rounding of the lower bound.
    let rounding = rank.to_double() * 2.220446049250313e-16
    let min_mass = (1.0 - 1.0e-10) * (rank.to_double() / classes.to_double()) -
      rounding
    let max_mass = if rank == 1 { 1.0 } else { 1.0 + 1.0e-10 + rounding }
    while i < scores.count() && scores.sorted[i] <= max_mass + extra {
      if scores.sorted[i] < min_mass + extra {
        raise Invalid("snapshot score outside feasible cumulative ranks")
      }
      i += 1
    }
    if i == scores.count() {
      return
    }
  }
  raise Invalid("snapshot score exceeds final cumulative rank")
}
