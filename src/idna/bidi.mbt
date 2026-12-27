// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
/// The ContextJ rules of RFC 5892 Appendix A:
///
/// - a zero width non-joiner needs `(L|D) T* ZWNJ T* (R|D)`, or a virama in
///   front of it;
/// - a zero width joiner needs `(L|D) T* ZWJ`, or a virama in front of it.
fn joiners(chars : Array[Char], at : Int32, errors : Array[Fault]) -> Unit {
  for i, character in chars {
    if character != '\u{200C}' && character != '\u{200D}' {
      continue
    }
    let mut ok = i > 0 && @normalize.combining(chars[i - 1]) == 9
    if !ok && i > 0 {
      let mut back = i
      while back > 0 {
        back -= 1
        let kind = joining(chars[back])
        if kind == 5 {
          continue
        }
        ok = kind == 2 || kind == 3
        break
      }
      if ok && character == '\u{200C}' {
        let mut forward = i + 1
        ok = false
        while forward < chars.length() {
          let kind = joining(chars[forward])
          if kind != 5 {
            ok = kind == 1 || kind == 3
            break
          }
          forward += 1
        }
      }
    }
    if !ok {
      errors.push(Joiner(at=at + i))
    }
  }
}

///|
/// Whether the name is a bidi domain name: one with a right-to-left character
/// anywhere in it (UTS 46 §2.3).
fn bidi_domain(labels : Array[Label]) -> Bool {
  for label in labels {
    for character in label.chars {
      match @moonucd.bidi(character) {
        R | AL | AN => return true
        _ => ()
      }
    }
  }
  false
}

///|
/// The six conditions of RFC 5893 §2, whose wording the six branches follow.
fn rule(chars : Array[Char], at : Int32, errors : Array[Fault]) -> Unit {
  let n = chars.length()
  let first = @moonucd.bidi(chars[0])
  if first == R || first == AL {
    for character in chars {
      let kind = @moonucd.bidi(character)
      let allowed = kind == R ||
        kind == AL ||
        kind == AN ||
        kind == EN ||
        kind == ES ||
        kind == CS ||
        kind == ET ||
        kind == ON ||
        kind == BN ||
        kind == NSM
      if !allowed {
        errors.push(Bidi(at~))
        return
      }
    }
    let mut last = n - 1
    while last > 0 && @moonucd.bidi(chars[last]) == NSM {
      last -= 1
    }
    let kind = @moonucd.bidi(chars[last])
    if !(kind == R || kind == AL || kind == EN || kind == AN) {
      errors.push(Bidi(at~))
      return
    }
    let mut european = false
    let mut arabic = false
    for character in chars {
      let kind = @moonucd.bidi(character)
      if kind == EN {
        european = true
      } else if kind == AN {
        arabic = true
      }
    }
    if european && arabic {
      errors.push(Bidi(at~))
    }
  } else if first == L {
    for character in chars {
      let kind = @moonucd.bidi(character)
      let allowed = kind == L ||
        kind == EN ||
        kind == ES ||
        kind == CS ||
        kind == ET ||
        kind == ON ||
        kind == BN ||
        kind == NSM
      if !allowed {
        errors.push(Bidi(at~))
        return
      }
    }
    let mut last = n - 1
    while last > 0 && @moonucd.bidi(chars[last]) == NSM {
      last -= 1
    }
    let kind = @moonucd.bidi(chars[last])
    if !(kind == L || kind == EN) {
      errors.push(Bidi(at~))
    }
  } else {
    errors.push(Bidi(at~))
  }
}

///|
fn audit(
  text : StringView,
  labels : Array[Label],
  errors : Array[Fault],
) -> Unit {
  let mut name = text
  if name.length() > 0 && name[name.length() - 1] == '.' {
    name = name[:name.length() - 1]
  }
  if name.length() == 0 || name.length() > 253 {
    errors.push(Length(limit=253, got=name.length()))
  }
  for label in labels {
    let text = text_of(label.chars)
    let size = if ascii_only(text[:]) {
      text.length()
    } else {
      4 + encode(text[:]).length()
    }
    if size == 0 {
      errors.push(Empty(at=label.at))
    } else if size > 63 {
      errors.push(Length(limit=63, got=size))
    }
  }
}

///|
fn text_of(chars : Array[Char]) -> String {
  let out = StringBuilder()
  for character in chars {
    out.write_char(character)
  }
  out.to_string()
}

///|
fn ascii_only(text : StringView) -> Bool {
  for character in text {
    if character.to_int() >= 0x80 {
      return false
    }
  }
  true
}
