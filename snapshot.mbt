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
/// The JSON lexer has checked syntax. Its exponent cap can precede the
/// decimal-point adjustment, so a long fraction and a compensating exponent
/// can yield a plausible but wrong Double. Inspect the original digits before
/// trusting the conversion. Short tokens cannot offset a capped exponent.
fn snapshot_decimal(
  text : String,
  parsed : Double,
  integer : Bool,
) -> Double raise ConformalError {
  // Both RC2 conversion paths retain exponents at least up to 65535.
  // Keep the ordinary path for short numbers, well below either cap.
  let long = text.length() > 1024
  if !long && !integer && parsed != 0.0 {
    return parsed
  }
  // A binary64 midpoint is m * 2^k with m < 2^54 and -1075 <= k <= 970.
  // Even m * 5^1075 needs at most 768 significant decimal digits.
  // A nonzero tail beyond this prefix only matters for breaking a tie.
  let limit = 768
  let prefix = if long { Some(StringBuilder()) } else { None }
  let mut digits = 0
  let mut last_nonzero = 0
  let mut fraction = false
  let mut fractional_digits = 0
  let mut in_exponent = false
  let mut negative_exponent = false
  let mut exponent = 0
  for c in text.iter() {
    if in_exponent {
      if c == '-' {
        negative_exponent = true
      } else if c != '+' && exponent <= text.length() + 324 {
        // Beyond this bound no mantissa can bring a nonzero value back
        // into range. The four-million-unit budget keeps the step in Int32.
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
      if digits > 0 || c != '0' {
        digits += 1
        if c != '0' {
          last_nonzero = digits
        }
        if digits <= limit && prefix is Some(out) {
          out.write_char(c)
        }
      }
    }
  }
  if digits == 0 {
    return if text.has_prefix("-") { -0.0 } else { 0.0 }
  }
  let shift = if negative_exponent { -exponent } else { exponent }
  // Decimal point relative to the first nonzero digit. The exponent of
  // that digit is point - 1; only -324..308 can round to a finite nonzero.
  let point = digits - fractional_digits + shift
  if point < -323 {
    raise Invalid("nonzero snapshot number underflows to zero")
  }
  if point > 309 {
    raise Invalid("nonfinite snapshot number")
  }
  if integer && last_nonzero > point {
    raise Invalid("expected an exact integer")
  }
  let number = if prefix is Some(out) {
    if last_nonzero > limit {
      out.write_char('1')
    }
    let mantissa = out.to_string()
    let sign = if text.has_prefix("-") { "-" } else { "" }
    let compact = "\{sign}\{mantissa}e\{point - mantissa.length()}"
    let value = @json.parse(compact) catch {
      _ => raise Invalid("invalid snapshot number")
    }
    guard value is Number(n, ..) else {
      raise Invalid("expected snapshot number")
    }
    n
  } else {
    parsed
  }
  if number == 0.0 {
    raise Invalid("nonzero snapshot number underflows to zero")
  }
  number
}

///|
fn snapshot_number(
  value : Json,
  integer~ : Bool = false,
) -> Double raise ConformalError {
  guard value is Number(parsed, repr~) else {
    raise Invalid("expected snapshot number")
  }
  let number = match repr {
    Some(text) => snapshot_decimal(text, parsed, integer)
    None => parsed
  }
  if !finite(number) {
    raise Invalid("nonfinite snapshot number")
  }
  number
}

///|
fn snapshot_scores(value : Json) -> Scores raise ConformalError {
  match value {
    Array(values) => {
      if values.length() > 100000 {
        raise ResourceLimit("snapshot score limit exceeded")
      }
      Scores::new(values.map(value => snapshot_number(value)))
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
