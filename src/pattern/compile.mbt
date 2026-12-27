// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
fn compile_component(
  raw : StringView?,
  delimiter : Char,
) -> CompPattern raise PatternError {
  match raw {
    None => { tokens: [], delimiter, wildcard_all: true, }
    Some(s) if s == "*" => { tokens: [], delimiter, wildcard_all: true, }
    Some(s) => { tokens: parse_tokens(s), delimiter, wildcard_all: false, }
  }
}

///|
/// Construct a `UrlPattern` from individual component patterns.
///
/// Any omitted component defaults to wildcard `*`.
pub fn UrlPattern::new(
  protocol? : StringView,
  username? : StringView,
  password? : StringView,
  hostname? : StringView,
  port? : StringView,
  pathname? : StringView,
  search? : StringView,
  hash? : StringView,
) -> UrlPattern raise PatternError {
  {
    protocol: compile_component(protocol, '\u{0}'),
    username: compile_component(username, '\u{0}'),
    password: compile_component(password, '\u{0}'),
    hostname: compile_component(hostname, '.'),
    port: compile_component(port, '\u{0}'),
    pathname: compile_component(pathname, '/'),
    search: compile_component(search, '\u{0}'),
    hash: compile_component(hash, '\u{0}'),
  }
}

///|
/// Parse a full WHATWG `URLPattern` string (with optional `base_url`).
///
/// Supports forms like:
/// - `"https://*.example.com/users/:id/posts/*"`
/// - `"/api/v1/:resource{/id}?"` (with `base_url`)
/// - `"https://example.com:8080/items/:id?sort=:sort#top"`
pub fn UrlPattern::parse(
  input : StringView,
  base_url? : StringView,
) -> UrlPattern raise PatternError {
  let mut protocol : StringView? = None
  let mut username : StringView? = None
  let mut password : StringView? = None
  let mut hostname : StringView? = None
  let mut port : StringView? = None
  let mut pathname : StringView? = None
  let mut search : StringView? = None
  let mut hash : StringView? = None

  // Fill defaults from base URL when given.
  match base_url {
    Some(b) => {
      let base = @moonurl.Url::decode(b, syntax=Whatwg) catch {
        err => raise InvalidBase(reason="\{err}")
      }
      protocol = base.scheme.map(s => s[:])
      hostname = base.host.map(s => s[:])
      port = base.port.map(p => p.to_string()[:])
      pathname = Some(base.path[:])
      search = base.query.map(s => s[:])
      hash = base.fragment.map(s => s[:])
    }
    None => ()
  }

  let mut rest = input
  // Extract fragment `#...` (ignoring `#` inside `{...}`).
  match find_top_level(rest, '#') {
    Some(idx) => {
      hash = Some(rest[idx + 1:])
      rest = rest[:idx]
    }
    None => ()
  }
  // Extract search `?...`.
  match find_top_level(rest, '?') {
    Some(idx) => {
      search = Some(rest[idx + 1:])
      rest = rest[:idx]
    }
    None => ()
  }
  // Extract scheme `scheme://...`.
  match find_scheme_sep(rest) {
    Some(idx) => {
      protocol = Some(rest[:idx])
      rest = rest[idx + 3:]
      // Split authority from pathname at first top-level `/`.
      let (auth, path) = match find_top_level(rest, '/') {
        Some(slash) => (rest[:slash], rest[slash:])
        None => (rest, "/"[:])
      }
      pathname = Some(path)
      // Split userinfo from host:port at last `@`.
      let mut at_idx = -1
      for i = 0; i < auth.length(); i = i + 1 {
        if auth[i].to_int() == 0x40 {
          at_idx = i
        }
      }
      let hostport = if at_idx >= 0 {
        let ui = auth[:at_idx]
        match find_top_level(ui, ':') {
          Some(c) => {
            username = Some(ui[:c])
            password = Some(ui[c + 1:])
          }
          None => username = Some(ui)
        }
        auth[at_idx + 1:]
      } else {
        auth
      }
      match split_host_port(hostport) {
        (h, Some(p)) => {
          hostname = Some(h)
          port = Some(p)
        }
        (h, None) => {
          hostname = Some(h)
          port = None
        }
      }
    }
    None => if rest.length() > 0 { pathname = Some(rest) }
  }
  UrlPattern::new(
    protocol?,
    username?,
    password?,
    hostname?,
    port?,
    pathname?,
    search?,
    hash?,
  )
}

///|
fn find_top_level(text : StringView, target : Char) -> Int32? {
  let mut depth = 0
  let mut i = 0
  while i < text.length() {
    let cp = text[i].to_int()
    if cp == 0x5C {
      i += 2
      continue
    }
    if cp == 0x7B {
      depth += 1
    } else if cp == 0x7D && depth > 0 {
      depth -= 1
    } else if depth == 0 && cp == target.to_int() {
      // A `?` immediately after `}` is an optional-group modifier, not the
      // start of the query/search component.
      if target == '?' && i > 0 && text[i - 1].to_int() == 0x7D {
        i += 1
        continue
      }
      return Some(i)
    }
    i += 1
  }
  None
}

///|
fn find_scheme_sep(text : StringView) -> Int32? {
  let n = text.length()
  for i = 0; i + 2 < n; i = i + 1 {
    if text[i].to_int() == 0x3A &&
      text[i + 1].to_int() == 0x2F &&
      text[i + 2].to_int() == 0x2F {
      return Some(i)
    }
    if text[i].to_int() == 0x2F {
      return None
    }
  }
  None
}

///|
fn split_host_port(hostport : StringView) -> (StringView, StringView?) {
  let mut depth = 0
  let mut in_bracket = false
  let mut i = 0
  while i < hostport.length() {
    let cp = hostport[i].to_int()
    if cp == 0x5B {
      in_bracket = true
    } else if cp == 0x5D {
      in_bracket = false
    } else if cp == 0x7B {
      depth += 1
    } else if cp == 0x7D && depth > 0 {
      depth -= 1
    } else if cp == 0x3A && !in_bracket && depth == 0 {
      return (hostport[:i], Some(hostport[i + 1:]))
    }
    i += 1
  }
  (hostport, None)
}
