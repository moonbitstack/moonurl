// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
/// Percent-encode octets directly into a `Logger` without allocating an
/// intermediate `String` (RFC 3986 §2.1).
pub fn escape_into(
  out : &Logger,
  raw : BytesView,
  kind~ : Kind = kind,
  spare~ : StringView = ""[:],
) -> Unit {
  let digits = "0123456789ABCDEF"
  for i = 0; i < raw.length(); i = i + 1 {
    let b = raw[i].to_int()
    if allowed(kind, b) || spared(spare, b) {
      out.write_char(b.unsafe_to_char())
    } else {
      out.write_char('%')
      out.write_char(digits[b / 16].unsafe_to_char())
      out.write_char(digits[b % 16].unsafe_to_char())
    }
  }
}

///|
/// Percent-encode octets for `kind` (RFC 3986 §2.1).
///
/// Octets, not text: what travels inside a URI is whatever the caller encoded it
/// as. [`escape_text`] is the one that assumes UTF-8.
///
/// `spare` is for percent coding that is not going into a URI at all — gRPC's
/// `grpc-message` keeps all of printable ASCII but `%`, which is no component of
/// RFC 3986's. A URI component names its `kind` and leaves `spare` alone.
pub fn escape(
  raw : BytesView,
  kind~ : Kind = kind,
  spare~ : StringView = ""[:],
) -> String {
  let out = StringBuilder()
  escape_into(out, raw, kind~, spare~)
  out.to_string()
}

///|
/// Percent-encode text as UTF-8 (RFC 3986 §2.5).
///
/// ```mbt check
/// test {
///   assert_eq(@moonurl.escape_text("a b/c", kind=@moonurl.Path), "a%20b/c")
///   assert_eq(@moonurl.escape_text("a b/c", kind=@moonurl.Segment), "a%20b%2Fc")
/// }
/// ```
pub fn escape_text(
  text : StringView,
  kind~ : Kind = kind,
  spare~ : StringView = ""[:],
) -> String {
  escape(@utf8.encode(text)[:], kind~, spare~)
}

///|
/// Undo percent-encoding (RFC 3986 §2.1).
///
/// A `%` without two hex digits after it stands for itself. This runs on request
/// targets and form bodies, where refusing the whole message over one stray `%`
/// helps nobody; [`escaped`] is for the caller who would rather be told.
pub fn unescape(raw : BytesView) -> Bytes {
  let out : Array[Byte] = []
  let mut i = 0
  while i < raw.length() {
    if raw[i] == b'%' && i + 2 < raw.length() {
      let hi = nibble(raw[i + 1])
      let lo = nibble(raw[i + 2])
      if hi >= 0 && lo >= 0 {
        out.push(((hi << 4) | lo).to_byte())
        i += 3
        continue
      }
    }
    out.push(raw[i])
    i += 1
  }
  Bytes::from_array(out)
}

///|
/// Undo percent-encoding and read the result as UTF-8, replacing what is not.
pub fn unescape_text(text : StringView) -> String {
  @utf8.decode_lossy(unescape(@utf8.encode(text)[:]))
}

///|
/// Whether every `%` is a complete escape and nothing outside `kind`'s set is
/// there unescaped — the check [`unescape`] does not make.
pub fn escaped(
  text : StringView,
  kind~ : Kind = kind,
  spare~ : StringView = ""[:],
) -> Bool {
  let raw = @utf8.encode(text)
  let mut i = 0
  while i < raw.length() {
    let b = raw[i].to_int()
    if b == 0x25 {
      if i + 2 >= raw.length() ||
        nibble(raw[i + 1]) < 0 ||
        nibble(raw[i + 2]) < 0 {
        return false
      }
      i += 3
    } else {
      if !allowed(kind, b) && !spared(spare, b) {
        return false
      }
      i += 1
    }
  }
  true
}

///|
/// Percent-encoding normalised (RFC 3986 §6.2.2.2): hex digits in upper case,
/// and escapes of unreserved octets written out plainly.
pub fn normalize_escapes(text : StringView) -> String {
  let digits = b"0123456789ABCDEF"
  let raw = @utf8.encode(text)
  let out = Buffer(capacity=raw.length())
  let mut i = 0
  while i < raw.length() {
    if raw[i] == b'%' && i + 2 < raw.length() {
      let hi = nibble(raw[i + 1])
      let lo = nibble(raw[i + 2])
      if hi >= 0 && lo >= 0 {
        let b = (hi << 4) | lo
        if unreserved(b) {
          out.write_byte(b.to_byte())
        } else {
          out.write_byte(b'%')
          out.write_byte(digits[b / 16])
          out.write_byte(digits[b % 16])
        }
        i += 3
        continue
      }
    }
    out.write_byte(raw[i])
    i += 1
  }
  @utf8.decode_lossy(out.to_bytes())
}

///|
fn allowed(kind : Kind, b : Int32) -> Bool {
  if unreserved(b) {
    return true
  }
  match kind {
    Bare => false
    Host => sub_delim(b)
    Userinfo => sub_delim(b) || b == 0x3A
    Segment => sub_delim(b) || b == 0x3A || b == 0x40
    Path => sub_delim(b) || b == 0x3A || b == 0x40 || b == 0x2F
    Query | Fragment =>
      sub_delim(b) || b == 0x3A || b == 0x40 || b == 0x2F || b == 0x3F
    Whole => sub_delim(b) || gen_delim(b) || b == 0x25
  }
}

///|
fn spared(spare : StringView, b : Int32) -> Bool {
  if b >= 0x80 {
    return false
  }
  for c in spare {
    if c.to_int() == b {
      return true
    }
  }
  false
}

///|
fn nibble(b : Byte) -> Int32 {
  let c = b.to_int()
  if c >= 0x30 && c <= 0x39 {
    c - 0x30
  } else if c >= 0x41 && c <= 0x46 {
    c - 0x37
  } else if c >= 0x61 && c <= 0x66 {
    c - 0x57
  } else {
    -1
  }
}

///|
/// The WHATWG percent-encode sets (§1.3).
priv enum Escaping {
  C0Control
  Fragment
  Query
  SpecialQuery
  Path
  Userinfo
}

///|
fn escapes(set : Escaping, point : Int32) -> Bool {
  if point < 0x20 || point > 0x7E {
    return true
  }
  match set {
    C0Control => false
    Fragment =>
      point == 0x20 ||
      point == 0x22 ||
      point == 0x3C ||
      point == 0x3E ||
      point == 0x60
    Query =>
      point == 0x20 ||
      point == 0x22 ||
      point == 0x23 ||
      point == 0x3C ||
      point == 0x3E
    SpecialQuery =>
      point == 0x20 ||
      point == 0x22 ||
      point == 0x23 ||
      point == 0x27 ||
      point == 0x3C ||
      point == 0x3E
    Path =>
      point == 0x20 ||
      point == 0x22 ||
      point == 0x23 ||
      point == 0x3C ||
      point == 0x3E ||
      point == 0x3F ||
      point == 0x5E ||
      point == 0x60 ||
      point == 0x7B ||
      point == 0x7D
    Userinfo =>
      point == 0x20 ||
      point == 0x22 ||
      point == 0x23 ||
      point == 0x2F ||
      point == 0x3A ||
      point == 0x3B ||
      point == 0x3C ||
      point == 0x3D ||
      point == 0x3E ||
      point == 0x3F ||
      point == 0x40 ||
      point == 0x5B ||
      point == 0x5C ||
      point == 0x5D ||
      point == 0x5E ||
      point == 0x60 ||
      point == 0x7B ||
      point == 0x7C ||
      point == 0x7D
  }
}

///|
fn escape_point(out : StringBuilder, character : Char, set : Escaping) -> Unit {
  let point = character.to_int()
  if !escapes(set, point) {
    out.write_char(character)
    return
  }
  for byte in @utf8.encode(one(character)[:]) {
    let value = byte.to_int()
    out.write_char('%')
    out.write_char(hex_char(value >> 4))
    out.write_char(hex_char(value & 0xF))
  }
}

///|
fn escape_each(out : StringBuilder, text : StringView, set : Escaping) -> Unit {
  for character in text {
    escape_point(out, character, set)
  }
}

///|
fn escape_with(text : StringView, set : Escaping) -> String {
  let out = StringBuilder()
  escape_each(out, text, set)
  out.to_string()
}

///|
fn push_escaped(buffer : Array[Char], character : Char, set : Escaping) -> Unit {
  let out = StringBuilder()
  escape_point(out, character, set)
  for ch in out.to_string() {
    buffer.push(ch)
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

///|
fn clean(
  text : StringView,
  trim~ : Bool,
  warnings : Array[String]?,
) -> Array[Char] {
  let all : Array[Char] = []
  for ch in text {
    all.push(ch)
  }
  let mut begin = 0
  let mut stop = all.length()
  if trim {
    while begin < stop && all[begin].to_int() <= 0x20 {
      begin += 1
    }
    while stop > begin && all[stop - 1].to_int() <= 0x20 {
      stop -= 1
    }
    if begin > 0 || stop < all.length() {
      warn(warnings, "invalid-url-unit")
    }
  }
  let out : Array[Char] = []
  let mut saw_tab_nl = false
  for i = begin; i < stop; i = i + 1 {
    let pt = all[i].to_int()
    if pt == 0x09 || pt == 0x0A || pt == 0x0D {
      saw_tab_nl = true
    } else {
      out.push(all[i])
    }
  }
  if saw_tab_nl {
    warn(warnings, "invalid-url-unit")
  }
  out
}

///|
fn text_of(buffer : Array[Char]) -> String {
  let out = StringBuilder()
  for ch in buffer {
    out.write_char(ch)
  }
  out.to_string()
}

///|
fn string_chars(text : StringView) -> Array[Char] {
  let out : Array[Char] = []
  for ch in text {
    out.push(ch)
  }
  out
}
