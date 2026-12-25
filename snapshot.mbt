///|
/// Count containers outside JSON strings; the parser validates the syntax.
fn snapshot_json_nesting_exceeds_limit(text : String, limit : Int32) -> Bool {
  let mut depth = 0
  let mut in_string = false
  let mut escaped = false
  for char in text.iter() {
    if in_string {
      if escaped {
        escaped = false
      } else if char == '\\' {
        escaped = true
      } else if char == '"' {
        in_string = false
      }
    } else if char == '"' {
      in_string = true
    } else if char == '{' || char == '[' {
      depth += 1
      if depth > limit {
        return true
      }
    } else if (char == '}' || char == ']') && depth > 0 {
      depth -= 1
    }
  }
  false
}

///|
/// Shared, bounded parser for calibration snapshots and prediction results.
fn snapshot_parse(text : String) -> Json raise ConformalError {
  if text.length() > 4000000 {
    raise ResourceLimit("snapshot exceeds four million code units")
  }
  if snapshot_json_nesting_exceeds_limit(text, 12) {
    raise Invalid("invalid snapshot JSON")
  }
  @json.parse(text, reject_duplicate_keys=true, preserve_number_repr=true) catch {
    _ => raise Invalid("invalid snapshot JSON")
  }
}

///|
fn snapshot_object(
  value : Json,
  keys : Array[String],
) -> Map[String, Json] raise ConformalError {
  match value {
    Object(fields) => {
      if fields.length() != keys.length() {
        raise Invalid("snapshot fields do not match schema")
      }
      for key in keys {
        if !fields.contains(key) {
          raise Invalid("missing snapshot field: " + key)
        }
      }
      fields
    }
    _ => raise Invalid("snapshot must be an object")
  }
}

///|
fn snapshot_field(
  fields : Map[String, Json],
  key : String,
) -> Json raise ConformalError {
  match fields.get(key) {
    Some(value) => value
    None => raise Invalid("missing snapshot field: " + key)
  }
}

///|
fn snapshot_number(value : Json) -> Double raise ConformalError {
  match value {
    Number(number, repr~) => {
      if !finite(number) {
        raise Invalid("nonfinite snapshot number")
      }
      // A nonzero significand rounded all the way to zero can reverse a
      // score comparison or turn an empty interval into a point. Exponent
      // digits do not matter for genuine zeros, including -0.0e-400.
      if number == 0.0 && repr is Some(text) {
        for c in text.iter() {
          if c == 'e' || c == 'E' {
            break
          }
          if c >= '1' && c <= '9' {
            raise Invalid("nonzero snapshot number underflows to zero")
          }
        }
      }
      number
    }
    _ => raise Invalid("expected snapshot number")
  }
}

///|
fn snapshot_scores(value : Json) -> Scores raise ConformalError {
  match value {
    Array(values) => {
      if values.length() > 100000 {
        raise ResourceLimit("snapshot score limit exceeded")
      }
      Scores::new(values.map(snapshot_number))
    }
    _ => raise Invalid("snapshot scores must be an array")
  }
}

///|
fn snapshot_version(
  fields : Map[String, Json],
  kind : String,
) -> Unit raise ConformalError {
  snapshot_integer(snapshot_field(fields, "schema"), 1, 1) |> ignore
  match snapshot_field(fields, "kind") {
    String(value) => if value != kind { raise Invalid("wrong snapshot kind") }
    _ => raise Invalid("invalid snapshot kind")
  }
}

///|
/// Scores are finite, signed, and sorted; alpha is chosen at prediction time.
pub fn Scores::to_snapshot(self : Scores) -> String {
  Json::object(
    Map([
      ("schema", Json::number(1.0)),
      ("kind", Json::string("scores")),
      ("scores", Json::array(self.sorted.map(x => Json::number(x)))),
    ]),
  ).stringify()
}

///|
/// Rejects unknown fields, duplicate keys, nonfinite numbers and resource excess.
pub fn Scores::from_snapshot(text : String) -> Scores raise ConformalError {
  let fields = snapshot_object(snapshot_parse(text), [
    "schema", "kind", "scores",
  ])
  snapshot_version(fields, "scores")
  snapshot_scores(snapshot_field(fields, "scores"))
}
