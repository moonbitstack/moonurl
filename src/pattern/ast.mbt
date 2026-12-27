// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
/// A single token in a compiled URLPattern component pattern.
#derive(Eq, Debug)
priv enum Token {
  /// Exact literal text.
  Lit(String)
  /// Named parameter (`:id`) matching up to the delimiter (or end).
  Param(name~ : String, optional~ : Bool, prefix~ : String, suffix~ : String)
  /// Wildcard (`*`) matching any remaining run of characters.
  Wild(name~ : String, optional~ : Bool)
  /// Optional literal group (`{text}?`).
  OptLit(String)
}

///|
/// Compiled linear-time matcher for a single URL component.
#derive(Eq, Debug)
priv struct CompPattern {
  tokens : Array[Token]
  delimiter : Char
  wildcard_all : Bool
}

///|
/// A compiled WHATWG `URLPattern` matching across all eight URL components.
#derive(Eq, Debug)
struct UrlPattern {
  protocol : CompPattern
  username : CompPattern
  password : CompPattern
  hostname : CompPattern
  port : CompPattern
  pathname : CompPattern
  search : CompPattern
  hash : CompPattern
}

///|
/// Why a `URLPattern` string failed to parse.
#derive(Eq, Debug)
pub(all) suberror PatternError {
  InvalidSyntax(at~ : Int32, reason~ : String)
  InvalidBase(reason~ : String)
}

///|
pub extend PatternError with Eq::{equal, not_equal}

///|
pub extend PatternError with Debug::{to_repr}

///|
pub impl Show for PatternError with fn output(self, logger) {
  match self {
    InvalidSyntax(at~, reason~) =>
      logger.write_string("invalid pattern at \{at}: \{reason}")
    InvalidBase(reason~) => logger.write_string("invalid base URL: \{reason}")
  }
}

///|
/// Parse a single component pattern into a sequence of linear tokens.
fn parse_tokens(text : StringView) -> Array[Token] raise PatternError {
  let chars : Array[Char] = []
  for ch in text {
    chars.push(ch)
  }
  let n = chars.length()
  let tokens : Array[Token] = []
  let mut lit = StringBuilder()
  let mut i = 0
  let mut wild_idx = 0
  while i < n {
    let ch = chars[i]
    if ch == '\\' {
      guard i + 1 < n else {
        raise InvalidSyntax(at=i, reason="trailing backslash")
      }
      lit.write_char(chars[i + 1])
      i += 2
    } else if ch == '{' {
      flush_lit(lit, tokens)
      lit = StringBuilder()
      let (tok, next, next_w) = parse_group(chars, i, wild_idx)
      tokens.push(tok)
      i = next
      wild_idx = next_w
    } else if ch == '}' {
      raise InvalidSyntax(at=i, reason="unmatched '}'")
    } else if ch == ':' {
      flush_lit(lit, tokens)
      lit = StringBuilder()
      let (name, next) = read_ident(chars[:], i + 1)
      guard !name.is_empty() else {
        raise InvalidSyntax(at=i, reason="empty parameter name")
      }
      let mut optional = false
      let mut stop = next
      if stop < n && chars[stop] == '?' {
        optional = true
        stop += 1
      }
      tokens.push(Param(name~, optional~, prefix="", suffix=""))
      i = stop
    } else if ch == '*' {
      flush_lit(lit, tokens)
      lit = StringBuilder()
      let name = wild_idx.to_string()
      wild_idx += 1
      let mut optional = false
      i += 1
      if i < n && chars[i] == '?' {
        optional = true
        i += 1
      }
      tokens.push(Wild(name~, optional~))
    } else {
      lit.write_char(ch)
      i += 1
    }
  }
  flush_lit(lit, tokens)
  tokens
}

///|
fn parse_group(
  chars : Array[Char],
  open : Int32,
  wild_idx : Int32,
) -> (Token, Int32, Int32) raise PatternError {
  let n = chars.length()
  let mut close = -1
  let mut i = open + 1
  while i < n {
    if chars[i] == '\\' {
      i += 2
      continue
    }
    if chars[i] == '}' {
      close = i
      break
    }
    i += 1
  }
  guard close >= 0 else { raise InvalidSyntax(at=open, reason="unclosed '{'") }
  let mut next = close + 1
  let mut optional = false
  if next < n && chars[next] == '?' {
    optional = true
    next += 1
  }
  let inner = chars[open + 1:close]
  // Look for `:name` or `*` inside `{prefix:name}` / `{prefix*}`.
  let mut colon = -1
  let mut star = -1
  for j = 0; j < inner.length(); j = j + 1 {
    if inner[j] == ':' && colon < 0 {
      colon = j
    } else if inner[j] == '*' && star < 0 {
      star = j
    }
  }
  if colon >= 0 {
    let prefix = chars_to_string(inner[:colon])
    let (name, after_name) = read_ident(inner, colon + 1)
    guard !name.is_empty() else {
      raise InvalidSyntax(at=open + 1 + colon, reason="empty group parameter")
    }
    let suffix = chars_to_string(inner[after_name:])
    return (Param(name~, optional~, prefix~, suffix~), next, wild_idx)
  }
  if star >= 0 {
    let name = wild_idx.to_string()
    return (Wild(name~, optional~), next, wild_idx + 1)
  }
  let text = chars_to_string(inner)
  if optional {
    (OptLit(text), next, wild_idx)
  } else {
    (Lit(text), next, wild_idx)
  }
}

///|
fn read_ident(chars : ArrayView[Char], start : Int32) -> (String, Int32) {
  let out = StringBuilder()
  let mut i = start
  while i < chars.length() {
    let ch = chars[i]
    let cp = ch.to_int()
    let ok = (cp >= 0x41 && cp <= 0x5A) ||
      (cp >= 0x61 && cp <= 0x7A) ||
      (cp >= 0x30 && cp <= 0x39) ||
      ch == '_' ||
      ch == '$'
    if !ok {
      break
    }
    out.write_char(ch)
    i += 1
  }
  (out.to_string(), i)
}

///|
fn flush_lit(lit : StringBuilder, tokens : Array[Token]) -> Unit {
  if !lit.is_empty() {
    tokens.push(Lit(lit.to_string()))
  }
}

///|
fn chars_to_string(chars : ArrayView[Char]) -> String {
  let out = StringBuilder()
  for ch in chars {
    out.write_char(ch)
  }
  out.to_string()
}
