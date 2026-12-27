// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
/// Match result for a single URL component with named parameter captures.
#derive(Eq, Debug)
pub struct ComponentResult {
  /// The matched input text for this component.
  input : String
  /// Captured parameter groups (`:name` or wildcard indices `"0"`, `"1"`, ...).
  groups : Map[String, String]
}

///|
pub extend ComponentResult with Eq::{equal, not_equal}

///|
pub extend ComponentResult with Debug::{to_repr}

///|
/// Look up a captured group by name (returns `""` if absent).
#alias("_[_]")
pub fn ComponentResult::at(self : ComponentResult, name : String) -> String {
  self.groups.get(name).unwrap_or("")
}

///|
/// Structured match result across all eight URL components.
#derive(Eq, Debug)
pub struct PatternResult {
  protocol : ComponentResult
  username : ComponentResult
  password : ComponentResult
  hostname : ComponentResult
  port : ComponentResult
  pathname : ComponentResult
  search : ComponentResult
  hash : ComponentResult
}

///|
pub extend PatternResult with Eq::{equal, not_equal}

///|
pub extend PatternResult with Debug::{to_repr}

///|
/// Match a parsed [`@moonurl.Url`] against this pattern, returning structured
/// captures across all eight components if every component matches.
pub fn UrlPattern::exec_url(
  self : UrlPattern,
  url : @moonurl.Url,
) -> PatternResult? {
  let (user, pass) = match url.userinfo {
    None => ("", "")
    Some(ui) =>
      match find_colon(ui[:]) {
        Some(c) => (ui[:c].to_owned(), ui[c + 1:].to_owned())
        None => (ui, "")
      }
  }
  let proto = match match_comp(self.protocol, url.scheme.unwrap_or("")[:]) {
    Some(r) => r
    None => return None
  }
  let u = match match_comp(self.username, user[:]) {
    Some(r) => r
    None => return None
  }
  let pw = match match_comp(self.password, pass[:]) {
    Some(r) => r
    None => return None
  }
  let host = match match_comp(self.hostname, url.host.unwrap_or("")[:]) {
    Some(r) => r
    None => return None
  }
  let prt = match
    match_comp(self.port, url.port.map(p => p.to_string()).unwrap_or("")[:]) {
    Some(r) => r
    None => return None
  }
  let path = match match_comp(self.pathname, url.path[:]) {
    Some(r) => r
    None => return None
  }
  let q = match match_comp(self.search, url.query.unwrap_or("")[:]) {
    Some(r) => r
    None => return None
  }
  let h = match match_comp(self.hash, url.fragment.unwrap_or("")[:]) {
    Some(r) => r
    None => return None
  }
  Some({
    protocol: proto,
    username: u,
    password: pw,
    hostname: host,
    port: prt,
    pathname: path,
    search: q,
    hash: h,
  })
}

///|
/// Parse `input` as a WHATWG URL and match it against this pattern.
pub fn UrlPattern::exec(
  self : UrlPattern,
  input : StringView,
  base_url? : StringView,
) -> PatternResult? {
  let base = match base_url {
    Some(b) =>
      Some(@moonurl.Url::decode(b, syntax=Whatwg)) catch {
        _ => return None
      }
    None => None
  }
  let url = @moonurl.Url::decode(input, syntax=Whatwg, base?) catch {
    _ => return None
  }
  self.exec_url(url)
}

///|
/// Whether `input` matches this pattern.
pub fn UrlPattern::test_(
  self : UrlPattern,
  input : StringView,
  base_url? : StringView,
) -> Bool {
  self.exec(input, base_url?) is Some(_)
}

///|
/// Linear-time deterministic matcher for a single component pattern.
fn match_comp(comp : CompPattern, input : StringView) -> ComponentResult? {
  let groups : Map[String, String] = Map([])
  if comp.wildcard_all {
    groups.set("0", input.to_owned())
    return Some({ input: input.to_owned(), groups, })
  }
  let tokens = comp.tokens
  let mut pos = 0
  let n = input.length()
  let m = tokens.length()
  for idx = 0; idx < m; idx = idx + 1 {
    match tokens[idx] {
      Lit(lit) => {
        if !starts_with_at(input, pos, lit[:]) {
          return None
        }
        pos += lit.length()
      }
      OptLit(lit) =>
        if starts_with_at(input, pos, lit[:]) {
          pos += lit.length()
        }
      Param(name~, optional~, prefix~, suffix~) => {
        if !prefix.is_empty() {
          if starts_with_at(input, pos, prefix[:]) {
            pos += prefix.length()
          } else if optional {
            continue
          } else {
            return None
          }
        }
        let start = pos
        // Find next delimiter (or suffix / end of input).
        let mut stop = pos
        while stop < n && input[stop].to_int() != comp.delimiter.to_int() {
          if !suffix.is_empty() && starts_with_at(input, stop, suffix[:]) {
            break
          }
          stop += 1
        }
        if stop == start {
          if optional {
            continue
          }
          return None
        }
        groups.set(name, input[start:stop].to_owned())
        pos = stop
        if !suffix.is_empty() {
          if starts_with_at(input, pos, suffix[:]) {
            pos += suffix.length()
          } else {
            return None
          }
        }
      }
      Wild(name~, optional~) => {
        let start = pos
        let stop = find_next_anchor(tokens, idx + 1, input, pos)
        if stop < 0 {
          return None
        }
        if stop == start && !optional && idx + 1 < m {
          // Allow empty match only if optional or at end when nothing follows.
          ()
        }
        groups.set(name, input[start:stop].to_owned())
        pos = stop
      }
    }
  }
  if pos != n {
    return None
  }
  Some({ input: input.to_owned(), groups, })
}

///|
/// Find the earliest position of the next literal anchor for a wildcard token.
fn find_next_anchor(
  tokens : Array[Token],
  next_idx : Int32,
  input : StringView,
  from : Int32,
) -> Int32 {
  if next_idx >= tokens.length() {
    return input.length()
  }
  match tokens[next_idx] {
    Lit(lit) =>
      if lit.is_empty() {
        from
      } else {
        let mut i = from
        while i + lit.length() <= input.length() {
          if starts_with_at(input, i, lit[:]) {
            return i
          }
          i += 1
        }
        -1
      }
    OptLit(_) => from
    _ => input.length()
  }
}

///|
fn starts_with_at(text : StringView, pos : Int32, prefix : StringView) -> Bool {
  if pos + prefix.length() > text.length() {
    return false
  }
  for i = 0; i < prefix.length(); i = i + 1 {
    if text[pos + i].to_int() != prefix[i].to_int() {
      return false
    }
  }
  true
}

///|
fn find_colon(text : StringView) -> Int32? {
  for i = 0; i < text.length(); i = i + 1 {
    if text[i].to_int() == 0x3A {
      return Some(i)
    }
  }
  None
}
