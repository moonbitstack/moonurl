// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
/// Section of the Public Suffix List a rule belongs to.
#derive(Eq, Debug)
pub(all) enum Section {
  /// Official ICANN-managed top-level and second-level domains.
  Icann
  /// Privately-managed shared hosting suffixes (e.g. `github.io`).
  Private
}

///|
pub extend Section with Eq::{equal, not_equal}

///|
pub extend Section with Debug::{to_repr}

///|
/// Open source of additional suffix rules for [`Psl::with_rules`].
pub(open) trait SuffixRuleSource {
  fn rules(Self) -> Array[(String, Section)]
}

///|
pub impl SuffixRuleSource for Array[String] with fn rules(self) {
  self.map(r => (r, Private))
}

///|
priv struct RuleSet {
  exact : Map[String, Section]
  wildcards : Map[String, Section]
  exceptions : Map[String, Section]
}

///|
/// Public Suffix List matcher with optional custom rule overlays.
struct Psl {
  rules : RuleSet
}

///|
/// Construct the default PSL instance containing both ICANN and Private rules.
pub fn Psl::new() -> Psl {
  let rs : RuleSet = { exact: {}, wildcards: {}, exceptions: {}, }
  for r in icann_rules {
    insert_rule(rs, r, Icann)
  }
  for r in private_rules {
    insert_rule(rs, r, Private)
  }
  { rules: rs, }
}

///|
/// Extend this PSL with custom rules (e.g. internal corporate domains).
pub fn[T : SuffixRuleSource] Psl::with_rules(self : Psl, extra : T) -> Psl {
  let rs : RuleSet = { exact: {}, wildcards: {}, exceptions: {}, }
  for k, v in self.rules.exact {
    rs.exact.set(k, v)
  }
  for k, v in self.rules.wildcards {
    rs.wildcards.set(k, v)
  }
  for k, v in self.rules.exceptions {
    rs.exceptions.set(k, v)
  }
  for pair in extra.rules() {
    insert_rule(rs, pair.0, pair.1)
  }
  { rules: rs, }
}

///|
fn insert_rule(rs : RuleSet, raw : String, section : Section) -> Unit {
  let rule = lower_ascii(raw[:])
  if rule.is_empty() {
    return
  }
  if rule.has_prefix("!") {
    rs.exceptions.set(rule[1:].to_owned(), section)
  } else if rule.has_prefix("*.") {
    rs.wildcards.set(rule[2:].to_owned(), section)
  } else {
    rs.exact.set(rule, section)
  }
}

///|
fn default_psl() -> Psl {
  Psl::new()
}

///|
/// Find the matching public suffix for `host` (e.g. `"co.uk"` for `"a.b.co.uk"`).
///
/// If `include_private` is `false`, Private-section rules such as `github.io`
/// are ignored and only ICANN suffixes match.
pub fn Psl::public_suffix(
  self : Psl,
  host : StringView,
  include_private~ : Bool = true,
) -> String? {
  let normalized = normalize_host(host)
  if normalized.is_empty() {
    return None
  }
  let labels = split_labels(normalized[:])
  let n = labels.length()
  if n == 0 {
    return None
  }
  // Check exception rules first (highest precedence per PSL spec).
  for i = 0; i < n; i = i + 1 {
    let candidate = join_labels(labels, i)
    match self.rules.exceptions.get(candidate) {
      Some(sec) if include_private || sec == Icann => {
        if i + 1 < n {
          return Some(join_labels(labels, i + 1))
        }
        return Some(candidate)
      }
      _ => ()
    }
  }
  // Track longest exact and wildcard matches.
  let mut best_len = 0
  let mut best : String? = None
  for i = 0; i < n; i = i + 1 {
    let candidate = join_labels(labels, i)
    let count = n - i
    match self.rules.exact.get(candidate) {
      Some(sec) if include_private || sec == Icann =>
        if count > best_len {
          best_len = count
          best = Some(candidate)
        }
      _ => ()
    }
    if i > 0 {
      match self.rules.wildcards.get(candidate) {
        Some(sec) if include_private || sec == Icann =>
          if count + 1 > best_len {
            best_len = count + 1
            best = Some(join_labels(labels, i - 1))
          }
        _ => ()
      }
    }
  }
  match best {
    Some(s) => Some(s)
    None => Some(labels[n - 1].to_owned())
  }
}

///|
/// Return the registrable domain (`eTLD+1`) for `host`, or `None` if `host`
/// itself is a public suffix or empty.
pub fn Psl::registrable_domain(
  self : Psl,
  host : StringView,
  include_private~ : Bool = true,
) -> String? {
  let normalized = normalize_host(host)
  if normalized.is_empty() {
    return None
  }
  let suffix = match self.public_suffix(normalized[:], include_private~) {
    Some(s) => s
    None => return None
  }
  let h_labels = split_labels(normalized[:])
  let s_labels = split_labels(suffix[:])
  if h_labels.length() <= s_labels.length() {
    return None
  }
  let start = h_labels.length() - s_labels.length() - 1
  Some(join_labels(h_labels, start))
}

///|
/// Whether `host` equals its own public suffix.
pub fn Psl::is_public_suffix(
  self : Psl,
  host : StringView,
  include_private~ : Bool = true,
) -> Bool {
  let normalized = normalize_host(host)
  if normalized.is_empty() {
    return false
  }
  match self.public_suffix(normalized[:], include_private~) {
    Some(s) => s == normalized
    None => false
  }
}

///|
/// Package-level convenience wrapper for [`Psl::public_suffix`].
pub fn public_suffix(
  host : StringView,
  include_private~ : Bool = true,
) -> String? {
  default_psl().public_suffix(host, include_private~)
}

///|
/// Package-level convenience wrapper for [`Psl::registrable_domain`].
pub fn registrable_domain(
  host : StringView,
  include_private~ : Bool = true,
) -> String? {
  default_psl().registrable_domain(host, include_private~)
}

///|
/// Package-level convenience wrapper for [`Psl::is_public_suffix`].
pub fn is_public_suffix(
  host : StringView,
  include_private~ : Bool = true,
) -> Bool {
  default_psl().is_public_suffix(host, include_private~)
}

///|
fn normalize_host(host : StringView) -> String {
  let mut s = lower_ascii(host)
  while s.length() > 0 && s[s.length() - 1].to_int() == 0x2E {
    s = s[:s.length() - 1].to_owned()
  }
  if s.length() > 0 && s[0].to_int() == 0x2E {
    return ""
  }
  s
}

///|
fn lower_ascii(text : StringView) -> String {
  let out = StringBuilder()
  for ch in text {
    let cp = ch.to_int()
    if cp >= 0x41 && cp <= 0x5A {
      out.write_char((cp + 32).unsafe_to_char())
    } else {
      out.write_char(ch)
    }
  }
  out.to_string()
}

///|
fn split_labels(text : StringView) -> Array[StringView] {
  let out : Array[StringView] = []
  let mut start = 0
  for i = 0; i <= text.length(); i = i + 1 {
    if i == text.length() || text[i].to_int() == 0x2E {
      if i > start {
        out.push(text[start:i])
      }
      start = i + 1
    }
  }
  out
}

///|
fn join_labels(labels : Array[StringView], start : Int32) -> String {
  let out = StringBuilder()
  for i = start; i < labels.length(); i = i + 1 {
    if i > start {
      out.write_char('.')
    }
    out.write_string(labels[i].to_owned())
  }
  out.to_string()
}
