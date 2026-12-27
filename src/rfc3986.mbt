// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
/// The RFC 3986 reading of a reference: the five components, split where §B
/// says to split them.
fn split(text : StringView) -> Url raise Refused {
  let n = text.length()
  let mut i = 0
  let scheme = scheme_of(text)
  match scheme {
    Some(name) => i = name.length() + 1
    None => ()
  }
  let mut userinfo = None
  let mut host = None
  let mut port = None
  if i + 1 < n && text[i].to_int() == 0x2F && text[i + 1].to_int() == 0x2F {
    i += 2
    let start = i
    while i < n && not_in(text[i].to_int(), [0x2F, 0x3F, 0x23]) {
      i += 1
    }
    let (u, h, p) = authority(text[start:i], start)
    userinfo = u
    host = Some(h)
    port = p
  }
  let start = i
  while i < n && not_in(text[i].to_int(), [0x3F, 0x23]) {
    i += 1
  }
  let path = text[start:i].to_owned()
  let mut query = None
  if i < n && text[i].to_int() == 0x3F {
    i += 1
    let start = i
    while i < n && text[i].to_int() != 0x23 {
      i += 1
    }
    query = Some(text[start:i].to_owned())
  }
  let mut fragment = None
  if i < n && text[i].to_int() == 0x23 {
    fragment = Some(text[i + 1:].to_owned())
  }
  { scheme, userinfo, host, port, path, query, fragment, }
}

///|
/// The scheme, if the reference has one (§3.1).
///
/// A colon alone does not make one: `2026:a` has none because a scheme starts
/// with a letter, `a/b:c` because the colon is inside the path.
fn scheme_of(text : StringView) -> String? {
  let n = text.length()
  if n == 0 || !alpha(text[0].to_int()) {
    return None
  }
  for i = 1; i < n; i = i + 1 {
    let b = text[i].to_int()
    if b == 0x3A {
      return Some(text[:i].to_owned())
    }
    let ok = alpha(b) || digit(b) || b == 0x2B || b == 0x2D || b == 0x2E
    if !ok {
      return None
    }
  }
  None
}

///|
/// Split an authority into userinfo, host and port (§3.2).
///
/// The last `@` divides, not the first: a userinfo may not hold an unescaped
/// one, so a second `@` is in the host.
///
/// The host is kept without its brackets — those are IP-literal syntax, not
/// address — and [`Url::encode`] puts them back when it sees a colon.
fn authority(
  text : StringView,
  at : Int32,
) -> (String?, String, Int32?) raise Refused {
  let n = text.length()
  let mut cut = -1
  for i = 0; i < n; i = i + 1 {
    if text[i].to_int() == 0x40 {
      cut = i
    }
  }
  let userinfo = if cut >= 0 { Some(text[:cut].to_owned()) } else { None }
  let rest = text[cut + 1:]
  let base = at + cut + 1
  let m = rest.length()
  let mut stop = 0
  if m > 0 && rest[0].to_int() == 0x5B {
    let mut close = -1
    for i = 1; i < m; i = i + 1 {
      if rest[i].to_int() == 0x5D {
        close = i
        break
      }
    }
    guard close >= 0 else { raise Host(at=base) }
    stop = close + 1
  } else {
    while stop < m && rest[stop].to_int() != 0x3A {
      stop += 1
    }
  }
  let host = if m > 0 && rest[0].to_int() == 0x5B {
    rest[1:stop - 1].to_owned()
  } else {
    rest[:stop].to_owned()
  }
  if stop >= m {
    return (userinfo, host, None)
  }
  guard rest[stop].to_int() == 0x3A else { raise Port(at=base + stop) }
  let text = rest[stop + 1:]
  if text.length() == 0 {
    return (userinfo, host, None)
  }
  let mut value = 0
  for i = 0; i < text.length(); i = i + 1 {
    let b = text[i].to_int()
    guard digit(b) else { raise Port(at=base + stop + 1 + i) }
    value = value * 10 + (b - 0x30)
  }
  (userinfo, host, Some(value))
}

///|
/// Resolve `reference` against this base (RFC 3986 §5.2.2, strict).
///
/// Strict: a reference that repeats the base's scheme stays absolute.
///
/// ```mbt check
/// test {
///   let base = @moonurl.Url::decode("http://example.test/a/b/c")
///   assert_eq(
///     base.resolve(@moonurl.Url::decode("../d")).encode(),
///     "http://example.test/a/d",
///   )
///   assert_eq(
///     base.resolve(@moonurl.Url::decode("//other.test/x")).encode(),
///     "http://other.test/x",
///   )
/// }
/// ```
pub fn Url::resolve(self : Url, reference : Url) -> Url {
  if reference.scheme is Some(_) {
    return { ..reference, path: remove_dots(reference.path), }
  }
  if reference.host is Some(_) {
    return {
      ..reference,
      scheme: self.scheme,
      path: remove_dots(reference.path),
    }
  }
  if reference.path == "" {
    let query = match reference.query {
      Some(_) => reference.query
      None => self.query
    }
    return { ..self, query, fragment: reference.fragment, }
  }
  let path = if reference.path.length() > 0 &&
    reference.path[0].to_int() == 0x2F {
    remove_dots(reference.path)
  } else {
    remove_dots(merge(self, reference.path))
  }
  {
    scheme: self.scheme,
    userinfo: self.userinfo,
    host: self.host,
    port: self.port,
    path,
    query: reference.query,
    fragment: reference.fragment,
  }
}

///|
/// Graft a relative path onto the base's (§5.2.3).
fn merge(base : Url, path : String) -> String {
  if base.host is Some(_) && base.path == "" {
    return "/" + path
  }
  let mut cut = -1
  for i = 0; i < base.path.length(); i = i + 1 {
    if base.path[i].to_int() == 0x2F {
      cut = i
    }
  }
  if cut < 0 {
    path
  } else {
    base.path[:cut + 1].to_owned() + path
  }
}

///|
/// Take out the `.` and `..` segments (RFC 3986 §5.2.4).
///
/// The section's loop rather than a split-and-rejoin: the two differ at exactly
/// the inputs that matter — a trailing `..`, a path that climbs above its own
/// root, `/..//`.
pub fn remove_dots(path : String) -> String {
  let out : Array[String] = []
  let mut rest = path[:]
  while rest.length() > 0 {
    if starts(rest, "../") {
      rest = rest[3:]
    } else if starts(rest, "./") {
      rest = rest[2:]
    } else if starts(rest, "/./") {
      rest = rest[2:]
    } else if rest == "/." {
      rest = "/"[:]
    } else if starts(rest, "/../") {
      rest = rest[3:]
      let _ = out.pop()
    } else if rest == "/.." {
      rest = "/"[:]
      let _ = out.pop()
    } else if rest == "." || rest == ".." {
      rest = ""[:]
    } else {
      let mut i = if rest[0].to_int() == 0x2F { 1 } else { 0 }
      while i < rest.length() && rest[i].to_int() != 0x2F {
        i += 1
      }
      out.push(rest[:i].to_owned())
      rest = rest[i:]
    }
  }
  let joined = StringBuilder()
  for segment in out {
    joined.write_string(segment)
  }
  joined.to_string()
}

///|
/// Syntax-based normalisation (RFC 3986 §6.2.2): scheme and host to lower case,
/// escapes normalised, dot segments out.
pub fn Url::normalize(self : Url) -> Url {
  {
    scheme: match self.scheme {
      Some(scheme) => Some(lower(scheme))
      None => None
    },
    userinfo: match self.userinfo {
      Some(userinfo) => Some(normalize_escapes(userinfo))
      None => None
    },
    host: match self.host {
      Some(host) => Some(lower(normalize_escapes(host)))
      None => None
    },
    port: self.port,
    path: remove_dots(normalize_escapes(self.path)),
    query: match self.query {
      Some(query) => Some(normalize_escapes(query))
      None => None
    },
    fragment: match self.fragment {
      Some(fragment) => Some(normalize_escapes(fragment))
      None => None
    },
  }
}

///|
fn alpha(b : Int32) -> Bool {
  (b >= 0x41 && b <= 0x5A) || (b >= 0x61 && b <= 0x7A)
}

///|
fn digit(b : Int32) -> Bool {
  b >= 0x30 && b <= 0x39
}

///|
fn unreserved(b : Int32) -> Bool {
  alpha(b) || digit(b) || b == 0x2D || b == 0x2E || b == 0x5F || b == 0x7E
}

///|
fn sub_delim(b : Int32) -> Bool {
  b == 0x21 ||
  b == 0x24 ||
  b == 0x26 ||
  b == 0x27 ||
  b == 0x28 ||
  b == 0x29 ||
  b == 0x2A ||
  b == 0x2B ||
  b == 0x2C ||
  b == 0x3B ||
  b == 0x3D
}

///|
fn gen_delim(b : Int32) -> Bool {
  b == 0x3A ||
  b == 0x2F ||
  b == 0x3F ||
  b == 0x23 ||
  b == 0x5B ||
  b == 0x5D ||
  b == 0x40
}

///|
fn not_in(b : Int32, set : Array[Int32]) -> Bool {
  for c in set {
    if b == c {
      return false
    }
  }
  true
}

///|
fn starts(text : StringView, prefix : StringView) -> Bool {
  if text.length() < prefix.length() {
    return false
  }
  for i = 0; i < prefix.length(); i = i + 1 {
    if text[i].to_int() != prefix[i].to_int() {
      return false
    }
  }
  true
}

///|
fn literal(host : String) -> Bool {
  for i = 0; i < host.length(); i = i + 1 {
    if host[i].to_int() == 0x3A {
      return true
    }
  }
  false
}

///|
fn lower(text : String) -> String {
  let out = StringBuilder()
  for ch in text {
    let b = ch.to_int()
    if b >= 0x41 && b <= 0x5A {
      out.write_char((b + 32).unsafe_to_char())
    } else {
      out.write_char(ch)
    }
  }
  out.to_string()
}
