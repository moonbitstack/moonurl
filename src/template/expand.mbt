// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
/// Fill the template in (§3.2).
///
/// ```mbt check
/// test {
///   let values : Map[String, @template.Value] = Map([])
///   values.set("who", @template.Value::Text("moon"))
///   values.set("list", @template.Value::List(["a", "b"]))
///   let template = @template.Template::decode("{/who}{?list}")
///   assert_eq(template.expand(values), "/moon?list=a,b")
/// }
/// ```
pub fn[T : Variables] Template::expand(
  self : Template,
  variables : T,
) -> String raise Refused {
  let out = StringBuilder()
  for part in self.parts {
    match part {
      Literal(text) => out.write_string(encode_literal(text))
      Expression(operator, specs) => {
        let pieces : Array[String] = []
        for spec in specs {
          let value = variables.get(spec.name[:])
          if value is Some(value) {
            for piece in expanded(operator, spec, value) {
              pieces.push(piece)
            }
          }
        }
        if pieces.length() > 0 {
          match prefix_char(operator) {
            Some(character) => out.write_char(character)
            None => ()
          }
          for i, piece in pieces {
            if i > 0 {
              out.write_char(separator(operator))
            }
            out.write_string(piece)
          }
        }
      }
    }
  }
  out.to_string()
}

///|
fn expanded(
  operator : Operator,
  spec : Variable,
  value : Value,
) -> Array[String] raise Refused {
  let pieces : Array[String] = []
  let is_named = named(operator)
  let reserved = operator == Reserved || operator == Fragment
  match value {
    Text(text) => {
      let text = match spec.prefix {
        Some(length) => first_chars(text, length)
        None => text
      }
      let encoded = encode(text[:], reserved~)
      if is_named {
        if encoded.length() == 0 {
          pieces.push(spec.name + empty_suffix(operator))
        } else {
          pieces.push(spec.name + "=" + encoded)
        }
      } else {
        pieces.push(encoded)
      }
    }
    List(items) => {
      if spec.prefix is Some(_) {
        raise Composite(name=spec.name)
      }
      if items.length() == 0 {
        return pieces
      }
      if spec.explode {
        for item in items {
          let encoded = encode(item[:], reserved~)
          if is_named {
            if encoded.length() == 0 {
              pieces.push(spec.name + empty_suffix(operator))
            } else {
              pieces.push(spec.name + "=" + encoded)
            }
          } else {
            pieces.push(encoded)
          }
        }
      } else {
        let joined = StringBuilder()
        for i, item in items {
          if i > 0 {
            joined.write_char(',')
          }
          joined.write_string(encode(item[:], reserved~))
        }
        let text = joined.to_string()
        if is_named {
          if text.length() == 0 {
            pieces.push(spec.name + empty_suffix(operator))
          } else {
            pieces.push(spec.name + "=" + text)
          }
        } else {
          pieces.push(text)
        }
      }
    }
    Pairs(pairs) => {
      if spec.prefix is Some(_) {
        raise Composite(name=spec.name)
      }
      if pairs.length() == 0 {
        return pieces
      }
      let joined = StringBuilder()
      if spec.explode {
        for pair in pairs {
          let (name, item) = pair
          if !joined.is_empty() {
            joined.write_char(separator(operator))
          }
          let encoded = encode(item[:], reserved~)
          joined.write_string(encode(name[:], reserved~))
          if encoded.length() == 0 {
            joined.write_string(empty_suffix(operator))
          } else {
            joined.write_char('=')
            joined.write_string(encoded)
          }
        }
      } else {
        for i, pair in pairs {
          let (name, item) = pair
          if i > 0 {
            joined.write_char(',')
          }
          joined.write_string(encode(name[:], reserved~))
          joined.write_char(',')
          joined.write_string(encode(item[:], reserved~))
        }
      }
      let text = joined.to_string()
      if is_named && !spec.explode {
        if text.length() == 0 {
          pieces.push(spec.name + empty_suffix(operator))
        } else {
          pieces.push(spec.name + "=" + text)
        }
      } else {
        pieces.push(text)
      }
    }
  }
  pieces
}

///|
fn separator(operator : Operator) -> Char {
  match operator {
    Simple | Reserved | Fragment => ','
    Label => '.'
    Path => '/'
    Parameter => ';'
    Query | Continuation => '&'
  }
}

///|
fn named(operator : Operator) -> Bool {
  operator == Parameter || operator == Query || operator == Continuation
}

///|
fn empty_suffix(operator : Operator) -> String {
  match operator {
    Query | Continuation => "="
    _ => ""
  }
}

///|
fn first_chars(text : String, length : Int32) -> String {
  let out = StringBuilder()
  let mut taken = 0
  for character in text {
    if taken == length {
      break
    }
    out.write_char(character)
    taken += 1
  }
  out.to_string()
}

///|
fn encode(text : StringView, reserved~ : Bool) -> String {
  let input : Array[Char] = []
  for character in text {
    input.push(character)
  }
  let out = StringBuilder()
  let n = input.length()
  let mut i = 0
  while i < n {
    let character = input[i]
    let point = character.to_int()
    if reserved &&
      point == 0x25 &&
      i + 2 < n &&
      hex(input[i + 1].to_int()) &&
      hex(input[i + 2].to_int()) {
      out.write_char(character)
      out.write_char(input[i + 1])
      out.write_char(input[i + 2])
      i += 3
      continue
    }
    if unreserved(point) || (reserved && delimiter(point)) {
      out.write_char(character)
    } else {
      for byte in @utf8.encode(one(character)[:]) {
        let value = byte.to_int()
        out.write_char('%')
        out.write_char(hex_char(value >> 4))
        out.write_char(hex_char(value & 0xF))
      }
    }
    i += 1
  }
  out.to_string()
}

///|
fn encode_literal(text : String) -> String {
  let input : Array[Char] = []
  for character in text {
    input.push(character)
  }
  let out = StringBuilder()
  let n = input.length()
  let mut i = 0
  while i < n {
    let character = input[i]
    let point = character.to_int()
    if point == 0x25 &&
      i + 2 < n &&
      hex(input[i + 1].to_int()) &&
      hex(input[i + 2].to_int()) {
      out.write_char(character)
      out.write_char(input[i + 1])
      out.write_char(input[i + 2])
      i += 3
      continue
    }
    if point < 0x80 {
      out.write_char(character)
    } else {
      for byte in @utf8.encode(one(character)[:]) {
        let value = byte.to_int()
        out.write_char('%')
        out.write_char(hex_char(value >> 4))
        out.write_char(hex_char(value & 0xF))
      }
    }
    i += 1
  }
  out.to_string()
}

///|
fn unreserved(point : Int32) -> Bool {
  (point >= 0x41 && point <= 0x5A) ||
  (point >= 0x61 && point <= 0x7A) ||
  (point >= 0x30 && point <= 0x39) ||
  point == 0x2D ||
  point == 0x2E ||
  point == 0x5F ||
  point == 0x7E
}

///|
fn delimiter(point : Int32) -> Bool {
  match point {
    0x3A | 0x2F | 0x3F | 0x23 | 0x5B | 0x5D | 0x40 => true
    0x21 | 0x24 | 0x26 | 0x27 | 0x28 | 0x29 | 0x2A => true
    0x2B | 0x2C | 0x3B | 0x3D => true
    _ => false
  }
}

///|
fn hex_char(value : Int32) -> Char {
  if value < 10 {
    (0x30 + value).unsafe_to_char()
  } else {
    (0x41 + value - 10).unsafe_to_char()
  }
}

///|
fn one(character : Char) -> String {
  let out = StringBuilder()
  out.write_char(character)
  out.to_string()
}
