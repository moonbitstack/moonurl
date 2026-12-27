// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
/// The variables a URI spells out, in the order the template names them, or
/// nothing if the URI is not one this template could have produced.
///
/// ```mbt check
/// test {
///   let template = @template.Template::decode("/users/{id}{?page}")
///   assert_eq(template.capture("/users/42?page=2").unwrap(), [
///     ("id", "42"),
///     ("page", "2"),
///   ])
/// }
/// ```
pub fn Template::capture(
  self : Template,
  uri : StringView,
) -> Array[(String, String)]? {
  let bindings : Array[(String, String)] = []
  let mut at = 0
  for i, part in self.parts {
    match part {
      Literal(text) => {
        guard starts_at(uri, at, text[:]) else { return None }
        at += text.length()
      }
      Expression(operator, specs) => {
        let stop = match boundary(self.parts, i + 1, uri, at) {
          Some(stop) => stop
          None => return None
        }
        let slice = uri[at:stop]
        at = stop
        if !captured(operator, specs, slice, bindings) {
          return None
        }
      }
    }
  }
  guard at == uri.length() else { return None }
  Some(bindings)
}

///|
fn captured(
  operator : Operator,
  specs : Array[Variable],
  text : StringView,
  bindings : Array[(String, String)],
) -> Bool {
  let text = match prefix_char(operator) {
    Some(character) =>
      if text.length() > 0 && text[0].to_int() == character.to_int() {
        text[1:]
      } else {
        text
      }
    None => text
  }
  if text.length() == 0 {
    return true
  }
  let pieces = split(text, separator(operator))
  let mut i = 0
  for piece in pieces {
    if i >= specs.length() {
      guard specs[specs.length() - 1].explode else { return false }
      break
    }
    let spec = specs[i]
    i += 1
    let value = if named(operator) {
      match split_at(piece, '=') {
        Some((name, value)) =>
          if name[:] == spec.name[:] {
            value
          } else {
            return false
          }
        None => if piece == spec.name[:] { ""[:] } else { return false }
      }
    } else {
      piece
    }
    bindings.push((spec.name, unescaped(value.to_owned()[:])))
  }
  true
}

///|
fn boundary(
  parts : Array[Part],
  at : Int32,
  uri : StringView,
  from : Int32,
) -> Int32? {
  guard at < parts.length() else { return Some(uri.length()) }
  match parts[at] {
    Literal(text) => find(uri, from, text[:])
    Expression(operator, _) =>
      match prefix_char(operator) {
        Some(character) =>
          match find_char(uri, from, character) {
            Some(found) => Some(found)
            None => Some(uri.length())
          }
        None => Some(uri.length())
      }
  }
}

///|
fn find_char(text : StringView, at : Int32, character : Char) -> Int32? {
  let mut i = at
  while i < text.length() {
    if text[i].to_int() == character.to_int() {
      return Some(i)
    }
    i += 1
  }
  None
}

///|
fn starts_at(text : StringView, at : Int32, prefix : StringView) -> Bool {
  if at + prefix.length() > text.length() {
    return false
  }
  for i = 0; i < prefix.length(); i = i + 1 {
    if text[at + i].to_int() != prefix[i].to_int() {
      return false
    }
  }
  true
}

///|
fn find(haystack : StringView, at : Int32, text : StringView) -> Int32? {
  let mut i = at
  while i + text.length() <= haystack.length() {
    if starts_at(haystack, i, text) {
      return Some(i)
    }
    i += 1
  }
  None
}

///|
fn split(text : StringView, at : Char) -> Array[StringView] {
  let pieces : Array[StringView] = []
  let mut start = 0
  for i = 0; i <= text.length(); i = i + 1 {
    if i == text.length() || text[i].to_int() == at.to_int() {
      pieces.push(text[start:i])
      start = i + 1
    }
  }
  pieces
}

///|
fn split_at(text : StringView, at : Char) -> (StringView, StringView)? {
  for i = 0; i < text.length(); i = i + 1 {
    if text[i].to_int() == at.to_int() {
      return Some((text[:i], text[i + 1:]))
    }
  }
  None
}

///|
fn unescaped(text : StringView) -> String {
  let input : Array[Char] = []
  for character in text {
    input.push(character)
  }
  let bytes : Array[Int32] = []
  let n = input.length()
  let mut i = 0
  while i < n {
    if input[i].to_int() == 0x25 &&
      i + 2 < n &&
      hex(input[i + 1].to_int()) &&
      hex(input[i + 2].to_int()) {
      bytes.push(
        (hex_value(input[i + 1].to_int()) << 4) |
        hex_value(input[i + 2].to_int()),
      )
      i += 3
    } else {
      bytes.push(input[i].to_int())
      i += 1
    }
  }
  let raw : Array[Byte] = []
  for byte in bytes {
    raw.push(byte.to_byte())
  }
  @utf8.decode_lossy(Bytes::from_array(raw)[:])
}

///|
fn hex_value(point : Int32) -> Int32 {
  if point >= 0x30 && point <= 0x39 {
    point - 0x30
  } else if point >= 0x41 && point <= 0x46 {
    point - 0x37
  } else {
    point - 0x57
  }
}
