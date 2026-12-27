// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
/// An Internationalized Resource Identifier (RFC 3987).
///
/// Unlike [`Url`], an `Iri` preserves valid non-ASCII Unicode characters in the
/// host, userinfo, path, query, and fragment while still keeping ASCII
/// structural escapes such as `%2F` and `%3F` intact.
#derive(Eq, Compare, Hash, Debug)
pub(all) struct Iri {
  scheme : String?
  userinfo : String?
  host : String?
  port : Int32?
  path : String
  query : String?
  fragment : String?
}

///|
pub extend Iri with Eq::{equal, not_equal}

///|
pub extend Iri with Compare::{compare}

///|
pub extend Iri with Hash::{hash_combine}

///|
pub extend Iri with Debug::{to_repr}

///|
pub impl Show for Iri with fn output(self, logger) {
  logger.write_string(self.encode())
}

///|
pub impl @json.ToJson for Iri with fn to_json(self) {
  @json.Json::string(self.encode())
}

///|
pub impl @json.FromJson for Iri with fn from_json(json, path) {
  match json {
    @json.Json::String(text) =>
      Iri::parse(text[:]) catch {
        err =>
          raise @json.JsonDecodeError((path, "invalid IRI '\{text}': \{err}"))
      }
    _ => raise @json.JsonDecodeError((path, "expected IRI string"))
  }
}

///|
/// Parse an RFC 3987 IRI reference.
#callsite(autofill(loc))
pub fn Iri::parse(text : StringView, loc~ : SourceLoc) -> Iri raise Refused {
  let _ = loc
  let parsed = split(text)
  {
    scheme: parsed.scheme,
    userinfo: parsed.userinfo,
    host: parsed.host,
    port: parsed.port,
    path: parsed.path,
    query: parsed.query,
    fragment: parsed.fragment,
  }
}

///|
/// Serialize this IRI back to a string.
pub fn Iri::encode(self : Iri) -> String {
  let url : Url = {
    scheme: self.scheme,
    userinfo: self.userinfo,
    host: self.host,
    port: self.port,
    path: self.path,
    query: self.query,
    fragment: self.fragment,
  }
  url.encode()
}

///|
/// Convert this RFC 3987 IRI into an ASCII RFC 3986 / WHATWG [`Url`].
///
/// Non-ASCII host labels are encoded with UTS #46 `to_ascii`; non-ASCII UTF-8
/// characters in userinfo, path, query, and fragment are percent-encoded.
pub fn Iri::to_url(self : Iri) -> Url raise Refused {
  let ascii_host = match self.host {
    None => None
    Some(h) =>
      if h.is_empty() || literal(h) {
        Some(h)
      } else if is_ascii_str(h[:]) {
        Some(h)
      } else {
        let out = @idna.to_ascii(h[:])
        if !out.is_ok() {
          raise Name(at=0)
        }
        Some(out.name)
      }
  }
  {
    scheme: self.scheme,
    userinfo: self.userinfo.map(s => escape_non_ascii(s[:])),
    host: ascii_host,
    port: self.port,
    path: escape_non_ascii(self.path[:]),
    query: self.query.map(s => escape_non_ascii(s[:])),
    fragment: self.fragment.map(s => escape_non_ascii(s[:])),
  }
}

///|
/// Convert this [`Url`] into an RFC 3987 [`Iri`].
///
/// Punycode host labels are decoded with UTS #46 `to_unicode`; valid percent-
/// encoded UTF-8 sequences for non-ASCII `ucschar` / `iprivate` code points are
/// restored while ASCII percent-escapes (`%2F`, `%3F`, `%25`, etc.) stay
/// escaped so structural delimiters are never altered.
pub fn Url::to_iri(self : Url) -> Iri {
  let uni_host = match self.host {
    None => None
    Some(h) =>
      if h.is_empty() || literal(h) {
        Some(h)
      } else {
        let out = @idna.to_unicode(h[:])
        if out.is_ok() {
          Some(out.name)
        } else {
          Some(h)
        }
      }
  }
  {
    scheme: self.scheme,
    userinfo: self.userinfo.map(s => unescape_non_ascii(s[:])),
    host: uni_host,
    port: self.port,
    path: unescape_non_ascii(self.path[:]),
    query: self.query.map(s => unescape_non_ascii(s[:])),
    fragment: self.fragment.map(s => unescape_non_ascii(s[:])),
  }
}

///|
fn is_ascii_str(text : StringView) -> Bool {
  for ch in text {
    if ch.to_int() >= 0x80 {
      return false
    }
  }
  true
}

///|
/// Percent-encode only non-ASCII UTF-8 bytes, keeping ASCII and existing `%XX`.
fn escape_non_ascii(text : StringView) -> String {
  let digits = "0123456789ABCDEF"
  let out = StringBuilder()
  for ch in text {
    let cp = ch.to_int()
    if cp < 0x80 {
      out.write_char(ch)
    } else {
      for b in @utf8.encode(one(ch)[:]) {
        let v = b.to_int()
        out.write_char('%')
        out.write_char(digits[v >> 4].unsafe_to_char())
        out.write_char(digits[v & 0xF].unsafe_to_char())
      }
    }
  }
  out.to_string()
}

///|
/// Decode contiguous percent-encoded UTF-8 sequences whose code points are
/// non-ASCII (`>= 0xA0`), preserving ASCII escapes like `%2F` and `%25`.
fn unescape_non_ascii(text : StringView) -> String {
  let raw = @utf8.encode(text)
  let n = raw.length()
  let out = Buffer(capacity=n)
  let mut i = 0
  while i < n {
    if raw[i] == b'%' && i + 2 < n {
      let mut j = i
      let run : Array[Byte] = []
      while j + 2 < n && raw[j] == b'%' {
        let hi = nibble(raw[j + 1])
        let lo = nibble(raw[j + 2])
        if hi < 0 || lo < 0 {
          break
        }
        let b = (hi << 4) | lo
        if b < 0x80 {
          break
        }
        run.push(b.to_byte())
        j += 3
      }
      if run.length() > 0 {
        let decoded = Some(@utf8.decode(Bytes::from_array(run)[:])) catch {
          _ => None
        }
        match decoded {
          Some(s) if all_iri_chars(s[:]) => {
            for b in @utf8.encode(s[:]) {
              out.write_byte(b)
            }
            i = j
            continue
          }
          _ => ()
        }
      }
    }
    out.write_byte(raw[i])
    i += 1
  }
  @utf8.decode_lossy(out.to_bytes())
}

///|
/// Check that decoded code points are legal RFC 3987 non-ASCII characters.
fn all_iri_chars(text : StringView) -> Bool {
  for ch in text {
    let cp = ch.to_int()
    if cp < 0xA0 {
      return false
    }
    // Reject Unicode bidi formatting controls and non-characters.
    if (cp >= 0x200E && cp <= 0x200F) || (cp >= 0x202A && cp <= 0x202E) {
      return false
    }
    if cp >= 0xFDD0 && cp <= 0xFDEF {
      return false
    }
    if (cp & 0xFFFF) == 0xFFFE || (cp & 0xFFFF) == 0xFFFF {
      return false
    }
  }
  true
}
