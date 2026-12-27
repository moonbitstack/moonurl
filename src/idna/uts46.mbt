// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
/// What UTS 46 leaves to the caller. Its two presets cover the two callers
/// there are: a browser reading a host name out of a link, and a zone file.
#derive(Eq, Debug)
pub(all) struct Options {
  /// Treat ß, ς and the two joiners the way IDNA2003 did. Deprecated by the
  /// standard, and kept because some names still exist in that spelling.
  transitional : Bool
  /// Refuse a label with a hyphen where one may not be: leading, trailing, or
  /// in the third and fourth positions of a label that is not an A-label.
  check_hyphens : Bool
  /// Refuse a name whose right-to-left labels break the bidi rule of RFC 5893.
  check_bidi : Bool
  /// Refuse a zero width joiner or non-joiner outside the context that allows
  /// one (RFC 5892 Appendix A).
  check_joiners : Bool
  /// Refuse ASCII outside `a` to `z`, `0` to `9` and `-`, the STD 3 rules.
  std3 : Bool
  /// Refuse a name past the DNS limits: 253 octets, 63 to a label.
  dns_length : Bool
  /// Pass an `xn--` label that is not Punycode through untouched instead of
  /// refusing it.
  ignore_invalid_punycode : Bool
}

///|
pub extend Options with Eq::{equal, not_equal}

///|
pub extend Options with Debug::{to_repr}

///|
/// Three-layer merge (`Preset < Config < Flat`) via `@moonknob.Merge`.
pub impl @moonknob.Mergeable for Options with fn merge_into(
  base,
  extra,
  m,
  prefix,
) {
  {
    transitional: m.pick(
      @moonknob.Merge::scoped_name(prefix, "transitional"),
      base.transitional,
      Some(extra.transitional),
    ),
    check_hyphens: m.pick(
      @moonknob.Merge::scoped_name(prefix, "check_hyphens"),
      base.check_hyphens,
      Some(extra.check_hyphens),
    ),
    check_bidi: m.pick(
      @moonknob.Merge::scoped_name(prefix, "check_bidi"),
      base.check_bidi,
      Some(extra.check_bidi),
    ),
    check_joiners: m.pick(
      @moonknob.Merge::scoped_name(prefix, "check_joiners"),
      base.check_joiners,
      Some(extra.check_joiners),
    ),
    std3: m.pick(
      @moonknob.Merge::scoped_name(prefix, "std3"),
      base.std3,
      Some(extra.std3),
    ),
    dns_length: m.pick(
      @moonknob.Merge::scoped_name(prefix, "dns_length"),
      base.dns_length,
      Some(extra.dns_length),
    ),
    ignore_invalid_punycode: m.pick(
      @moonknob.Merge::scoped_name(prefix, "ignore_invalid_punycode"),
      base.ignore_invalid_punycode,
      Some(extra.ignore_invalid_punycode),
    ),
  }
}

///|
/// Combine two `Options` values using `@moonknob.Merge`.
pub fn Options::merge(
  self : Options,
  extra : Options,
  wins~ : @moonknob.Wins = Extra,
) -> Options {
  @moonknob.Merge::new(wins).combine(self, extra)
}

///|
/// What a host name gets: no STD 3, no hyphen rule, bidi and joiner rules on,
/// and no DNS length check.
pub let options : Options = {
  transitional: false,
  check_hyphens: false,
  check_bidi: true,
  check_joiners: true,
  std3: false,
  dns_length: false,
  ignore_invalid_punycode: true,
}

///|
/// What a zone file gets: everything `options` turns off, turned on.
pub let strict : Options = {
  ..options,
  check_hyphens: true,
  std3: true,
  dns_length: true,
  ignore_invalid_punycode: false,
}

///|
/// Why a name is not the name the standard would accept.
#derive(Eq, Debug)
pub(all) enum Fault {
  Shape(at~ : Int32)
  Hyphen(at~ : Int32)
  Dot(at~ : Int32)
  Disallowed(at~ : Int32, got~ : Char)
  Std3(at~ : Int32, got~ : Char)
  Punycode(at~ : Int32)
  Joiner(at~ : Int32)
  Bidi(at~ : Int32)
  Empty(at~ : Int32)
  Length(limit~ : Int32, got~ : Int32)
}

///|
pub extend Fault with Eq::{equal, not_equal}

///|
pub extend Fault with Debug::{to_repr}

///|
/// A name as far as the standard could convert it, and what it objected to on
/// the way.
#derive(Eq, Debug)
pub(all) struct Outcome {
  name : String
  errors : Array[Fault]
}

///|
pub extend Outcome with Eq::{equal, not_equal}

///|
pub extend Outcome with Debug::{to_repr}

///|
/// Whether the name is one the standard accepts.
pub fn Outcome::is_ok(self : Outcome) -> Bool {
  self.errors.is_empty()
}

///|
/// A name as ASCII, the form that goes on the wire (UTS 46 §4.2).
///
/// ```mbt check
/// test {
///   let converted = @idna.to_ascii("münchen.example")
///   assert_eq(converted.name, "xn--mnchen-3ya.example")
///   assert_eq(converted.is_ok(), true)
/// }
/// ```
pub fn to_ascii(name : StringView, options~ : Options = options) -> Outcome {
  let errors : Array[Fault] = []
  let labels = prepare(name, options, errors)
  let bidi = bidi_domain(labels)
  for label in labels {
    if label.chars.length() > 0 && !label.unreadable {
      for error in check(label, bidi, options) {
        errors.push(error)
      }
    }
  }
  let out = StringBuilder()
  for i, label in labels {
    if i > 0 {
      out.write_char('.')
    }
    let text = text_of(label.chars)
    if ascii_only(text[:]) {
      out.write_string(text)
    } else {
      out.write_string("xn--")
      out.write_string(encode(text[:]))
    }
  }
  let text = out.to_string()
  if options.dns_length {
    audit(text[:], labels, errors)
  }
  { name: text, errors, }
}

///|
/// A name as Unicode, the form that is read (UTS 46 §4).
pub fn to_unicode(name : StringView, options~ : Options = options) -> Outcome {
  let errors : Array[Fault] = []
  let labels = prepare(name, options, errors)
  let bidi = bidi_domain(labels)
  for i, label in labels {
    if label.chars.length() == 0 {
      if i + 1 < labels.length() || labels.length() == 1 {
        errors.push(Empty(at=label.at))
      }
    } else if !label.unreadable {
      for error in check(label, bidi, options) {
        errors.push(error)
      }
    }
  }
  let out = StringBuilder()
  for i, label in labels {
    if i > 0 {
      out.write_char('.')
    }
    out.write_string(text_of(label.chars))
  }
  { name: out.to_string(), errors, }
}

///|
priv struct Label {
  mut chars : Array[Char]
  at : Int32
  mut converted : Bool
  mut unreadable : Bool
}

///|
fn prepare(
  name : StringView,
  options : Options,
  errors : Array[Fault],
) -> Array[Label] {
  let mapped : Array[Char] = []
  for character in name {
    let (status, target) = entry(character.to_int())
    if status == MAPPED && options.transitional && character == '\u{1E9E}' {
      mapped.push('s')
      mapped.push('s')
    } else if status == IGNORED {
      continue
    } else if status == MAPPED || (status == DEVIATION && options.transitional) {
      for c in target {
        mapped.push(c)
      }
    } else {
      mapped.push(character)
    }
  }
  let chars : Array[Char] = []
  for c in @normalize.normalize(@normalize.Form::NFC, text_of(mapped)[:]) {
    chars.push(c)
  }
  let labels : Array[Label] = []
  let mut start = 0
  for i = 0; i <= chars.length(); i = i + 1 {
    if i == chars.length() || chars[i] == '.' {
      labels.push({
        chars: chars[start:i].to_owned(),
        at: start,
        converted: false,
        unreadable: false,
      })
      start = i + 1
    }
  }
  for label in labels {
    let chars = label.chars
    guard chars.length() >= 4 && prefix(chars) else { continue }
    if !ascii_only(text_of(chars)[:]) {
      errors.push(Punycode(at=label.at))
      label.unreadable = true
      continue
    }
    let decoded = Some(decode(text_of(chars[4:].to_owned())[:])) catch {
      _ => None
    }
    match decoded {
      None => {
        if !options.ignore_invalid_punycode {
          errors.push(Punycode(at=label.at))
        }
        label.unreadable = true
      }
      Some(text) => {
        if text.length() == 0 || ascii_only(text[:]) {
          errors.push(Punycode(at=label.at))
        }
        if text.length() > 0 || chars.length() == 4 {
          let chars : Array[Char] = []
          for c in text {
            chars.push(c)
          }
          label.chars = chars
          label.converted = true
        } else {
          label.unreadable = true
        }
      }
    }
  }
  labels
}

///|
fn prefix(chars : Array[Char]) -> Bool {
  chars.length() >= 4 &&
  chars[0] == 'x' &&
  chars[1] == 'n' &&
  chars[2] == '-' &&
  chars[3] == '-'
}

///|
fn check(label : Label, bidi : Bool, options : Options) -> Array[Fault] {
  let chars = label.chars
  let at = label.at
  let n = chars.length()
  let errors : Array[Fault] = []
  let transitional = options.transitional && !label.converted
  if !@normalize.is_normalized(@normalize.Form::NFC, text_of(chars)[:]) {
    errors.push(Shape(at~))
  }
  if options.check_hyphens {
    if n >= 4 && chars[2] == '-' && chars[3] == '-' {
      errors.push(Hyphen(at=at + 2))
    }
    if chars[0] == '-' || chars[n - 1] == '-' {
      errors.push(Hyphen(at~))
    }
  } else if prefix(chars) {
    errors.push(Shape(at~))
  }
  if mark(chars[0]) {
    errors.push(Shape(at~))
  }
  for i, character in chars {
    if character == '.' {
      errors.push(Dot(at=at + i))
    }
    let (status, _) = entry(character.to_int())
    let allowed = status == VALID || (status == DEVIATION && !transitional)
    if !allowed {
      errors.push(Disallowed(at=at + i, got=character))
    } else if options.std3 && character.to_int() < 0x80 && !std3(character) {
      errors.push(Std3(at=at + i, got=character))
    }
  }
  if options.check_joiners {
    joiners(chars, at, errors)
  }
  if options.check_bidi && bidi {
    rule(chars, at, errors)
  }
  errors
}

///|
fn std3(character : Char) -> Bool {
  let point = character.to_int()
  (point >= 0x61 && point <= 0x7A) ||
  (point >= 0x30 && point <= 0x39) ||
  point == 0x2D
}

///|
fn mark(character : Char) -> Bool {
  match @moonucd.category(character) {
    Mn | Mc | Me => true
    _ => false
  }
}
