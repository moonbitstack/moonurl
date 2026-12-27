// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
/// The origin of a URL (§4.7): what two URLs have to share to be the same
/// site, written `scheme://host:port`.
///
/// A `blob:` URL carries the origin of the URL inside it. Everything else that
/// is not a scheme with an authority of its own — `file:`, `data:`, `mailto:`
/// — has an origin no other URL shares, which is written `"null"`.
///
/// ```mbt check
/// test {
///   let url = @moonurl.Url::decode(
///     "https://example.test/a",
///     syntax=@moonurl.Whatwg,
///   )
///   assert_eq(url.origin(), "https://example.test")
///   let file = @moonurl.Url::decode("file:///tmp/x", syntax=@moonurl.Whatwg)
///   assert_eq(file.origin(), "null")
/// }
/// ```
pub fn Url::origin(self : Url) -> String {
  let scheme = self.scheme.unwrap_or("")
  if scheme == "blob" {
    let inner = Some(Url::decode(self.path[:], syntax=Whatwg)) catch {
      _ => None
    }
    guard inner is Some(inner) else { return "null" }
    let scheme = inner.scheme.unwrap_or("")
    return if scheme == "http" || scheme == "https" || scheme == "file" {
      inner.origin()
    } else {
      "null"
    }
  }
  match scheme {
    "ftp" | "http" | "https" | "ws" | "wss" => {
      let host = self.host.unwrap_or("")
      let out = StringBuilder()
      out.write_string(scheme)
      out.write_string("://")
      if literal(host) {
        out.write_char('[')
        out.write_string(host)
        out.write_char(']')
      } else {
        out.write_string(host)
      }
      match self.port {
        Some(port) => {
          out.write_char(':')
          out.write_string(port.to_string())
        }
        None => ()
      }
      out.to_string()
    }
    _ => "null"
  }
}

///|
fn with_credentials(parts : Parts) -> Bool {
  parts.host is Some(host) && host != "" && parts.scheme != "file"
}

///|
fn read_parts(url : Url) -> Parts? {
  Some(parts_of(url)) catch {
    _ => None
  }
}

///|
/// This URL with its scheme replaced, or this URL if the value is not a scheme.
///
/// ```mbt check
/// test {
///   let url = @moonurl.Url::decode(
///     "http://example.test/a",
///     syntax=@moonurl.Whatwg,
///   )
///   assert_eq(url.set_scheme("https").encode(), "https://example.test/a")
///   assert_eq(url.set_scheme("1bad").encode(), "http://example.test/a")
/// }
/// ```
pub fn Url::set_scheme(self : Url, value : StringView) -> Url {
  set_by(self, value.to_owned() + ":", SchemeStart)
}

///|
/// This URL with its username replaced.
pub fn Url::set_username(self : Url, value : StringView) -> Url {
  let parts = match read_parts(self) {
    Some(parts) => parts
    None => return self
  }
  guard with_credentials(parts) else { return self }
  parts.username = escape_with(value, Userinfo)
  to_url(parts)
}

///|
/// This URL with its password replaced.
pub fn Url::set_password(self : Url, value : StringView) -> Url {
  let parts = match read_parts(self) {
    Some(parts) => parts
    None => return self
  }
  guard with_credentials(parts) else { return self }
  parts.password = escape_with(value, Userinfo)
  to_url(parts)
}

///|
/// This URL with its host replaced, and its port too if the value carries one.
pub fn Url::set_host(self : Url, value : StringView) -> Url {
  let parts = match read_parts(self) {
    Some(parts) => parts
    None => return self
  }
  guard !parts.opaque_path else { return self }
  set_parts(parts, value, Host)
}

///|
/// This URL with its host replaced and its port left alone.
pub fn Url::set_hostname(self : Url, value : StringView) -> Url {
  let parts = match read_parts(self) {
    Some(parts) => parts
    None => return self
  }
  guard !parts.opaque_path else { return self }
  set_parts(parts, value, Hostname)
}

///|
/// This URL with its port replaced. An empty value takes the port away.
pub fn Url::set_port(self : Url, value : StringView) -> Url {
  let parts = match read_parts(self) {
    Some(parts) => parts
    None => return self
  }
  guard with_credentials(parts) else { return self }
  if value.length() == 0 {
    parts.port = None
    return to_url(parts)
  }
  set_parts(parts, value, Port)
}

///|
/// This URL with its path replaced. Opaque paths keep what they have.
pub fn Url::set_path(self : Url, value : StringView) -> Url {
  let parts = match read_parts(self) {
    Some(parts) => parts
    None => return self
  }
  guard !parts.opaque_path else { return self }
  parts.path = []
  set_parts(parts, value, PathStart)
}

///|
/// This URL with its query replaced, leading `?` optional.
pub fn Url::set_query(self : Url, value : StringView) -> Url {
  let parts = match read_parts(self) {
    Some(parts) => parts
    None => return self
  }
  if value.length() == 0 {
    parts.query = None
    return to_url(parts)
  }
  let text = if value[0].to_int() == 0x3F { value[1:] } else { value }
  parts.query = Some("")
  set_parts(parts, text, Query)
}

///|
/// This URL with its fragment replaced, leading `#` optional.
pub fn Url::set_fragment(self : Url, value : StringView) -> Url {
  let parts = match read_parts(self) {
    Some(parts) => parts
    None => return self
  }
  if value.length() == 0 {
    parts.fragment = None
    return to_url(parts)
  }
  let text = if value[0].to_int() == 0x23 { value[1:] } else { value }
  parts.fragment = Some("")
  set_parts(parts, text, Fragment)
}

///|
fn set_parts(parts : Parts, value : StringView, state : State) -> Url {
  let parsed = Some(parse(value, None, Some(parts), Some(state), None)) catch {
    _ => None
  }
  match parsed {
    Some(parsed) => to_url(parsed)
    None => to_url(parts)
  }
}

///|
fn set_by(url : Url, value : String, state : State) -> Url {
  let parts = match read_parts(url) {
    Some(parts) => parts
    None => return url
  }
  set_parts(parts, value[:], state)
}

///|
/// The query as pairs, read the way `URLSearchParams` reads it (WHATWG URL
/// Standard §5.1).
///
/// ```mbt check
/// test {
///   let url = @moonurl.Url::decode(
///     "https://h/?a=1&a=2&b=x+y",
///     syntax=@moonurl.Whatwg,
///   )
///   assert_eq(url.params().values("a").length(), 2)
///   assert_eq(url.params().get("b").unwrap(), "x y")
/// }
/// ```
pub fn Url::params(self : Url) -> Query raise Exceeded {
  match self.query {
    Some(query) => Query::decode(@utf8.encode(query[:]))
    None => Query::new()
  }
}

///|
fn authority_step(
  url : Parts,
  c : Char?,
  pointer : Int32,
  buffer : Array[Char],
  at_sign : Bool,
  host_at : Int32,
  password_token : Bool,
  warnings : Array[String]?,
) -> (State, Int32, Bool, Int32, Bool) raise Refused {
  let mut pw = password_token
  if c == Some('@') {
    warn(warnings, "invalid-credentials")
    if at_sign {
      let prefix = string_chars("%40")
      let copy = buffer.copy()
      buffer.clear()
      for ch in prefix {
        buffer.push(ch)
      }
      for ch in copy {
        buffer.push(ch)
      }
    }
    for character in buffer {
      if character == ':' && !pw {
        pw = true
        continue
      }
      let piece = escape_with(one(character)[:], Userinfo)
      if pw {
        url.password = url.password + piece
      } else {
        url.username = url.username + piece
      }
    }
    buffer.clear()
    (Authority, pointer, true, host_at, pw)
  } else if c is None ||
    c == Some('/') ||
    c == Some('?') ||
    c == Some('#') ||
    (special(url.scheme[:]) && c == Some('\\')) {
    if at_sign && buffer.length() == 0 {
      raise Host(at=pointer)
    }
    let next_ptr = pointer - buffer.length() - 1
    buffer.clear()
    (Host, next_ptr, at_sign, next_ptr + 1, pw)
  } else {
    if c is Some(character) {
      buffer.push(character)
    }
    (Authority, pointer, at_sign, host_at, pw)
  }
}

///|
fn host_step(
  url : Parts,
  is_name : Bool,
  c : Char?,
  pointer : Int32,
  buffer : Array[Char],
  in_brackets : Bool,
  host_at : Int32,
  only : Bool,
) -> (Bool, State, Int32, Bool) raise Refused {
  if only && url.scheme == "file" {
    return (false, FileHost, pointer - 1, in_brackets)
  }
  if c == Some(':') && !in_brackets {
    if buffer.length() == 0 || is_name {
      raise Host(at=pointer)
    }
    url.host = Some(
      host(text_of(buffer)[:], special=special(url.scheme[:]), at=host_at),
    )
    buffer.clear()
    return (false, Port, pointer, in_brackets)
  }
  if c is None ||
    c == Some('/') ||
    c == Some('?') ||
    c == Some('#') ||
    (special(url.scheme[:]) && c == Some('\\')) {
    if special(url.scheme[:]) && buffer.length() == 0 {
      raise Host(at=pointer - 1)
    }
    if only && buffer.length() == 0 && (credentials(url) || url.port is Some(_)) {
      raise Host(at=pointer - 1)
    }
    url.host = Some(
      host(text_of(buffer)[:], special=special(url.scheme[:]), at=host_at),
    )
    buffer.clear()
    return (only, PathStart, pointer - 1, in_brackets)
  }
  let next_brackets = match c {
    Some('[') => true
    Some(']') => false
    _ => in_brackets
  }
  if c is Some(character) {
    buffer.push(character)
  }
  (false, if is_name { Hostname } else { Host }, pointer, next_brackets)
}

///|
fn port_step(
  url : Parts,
  c : Char?,
  pointer : Int32,
  buffer : Array[Char],
  only : Bool,
) -> (Bool, State, Int32) raise Refused {
  match c {
    Some(character) if digit(character.to_int()) => {
      buffer.push(character)
      (false, Port, pointer)
    }
    _ if c is None ||
      c == Some('/') ||
      c == Some('?') ||
      c == Some('#') ||
      (special(url.scheme[:]) && c == Some('\\')) ||
      only => {
      if buffer.length() > 0 {
        let mut value = 0
        for character in buffer {
          value = value * 10 + (character.to_int() - 0x30)
          guard value <= 0xFFFF else { raise Port(at=pointer) }
        }
        url.port = if Some(value) == port_of(url.scheme[:]) {
          None
        } else {
          Some(value)
        }
        buffer.clear()
        if only {
          return (true, PathStart, pointer)
        }
      } else if only {
        raise Port(at=pointer)
      }
      (false, PathStart, pointer - 1)
    }
    _ => raise Port(at=pointer)
  }
}
