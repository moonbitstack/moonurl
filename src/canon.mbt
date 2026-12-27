// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
/// Policy controlling URL canonicalization for crawlers and cache keys.
#derive(Eq, Debug)
pub(all) struct CanonPolicy {
  /// Strip default ports for known special schemes (`http`:80, `https`:443, etc.).
  drop_default_port : Bool
  /// Lower-case scheme and host.
  lowercase_authority : Bool
  /// Collapse consecutive `/` in non-opaque paths (`//` -> `/`).
  collapse_slashes : Bool
  /// Sort query parameters by key (preserving arrival order for ties).
  sort_query : Bool
  /// Drop the URL fragment (`#...`).
  drop_fragment : Bool
  /// Query parameter name prefixes to strip (e.g. `utm_`).
  strip_prefixes : Array[String]
  /// Exact query parameter names to strip (e.g. `fbclid`, `gclid`).
  strip_params : Array[String]
}

///|
pub extend CanonPolicy with Eq::{equal, not_equal}

///|
pub extend CanonPolicy with Debug::{to_repr}

///|
/// Default canonicalization policy suitable for HTTP cache keys and dedupe.
pub let canon_policy : CanonPolicy = {
  drop_default_port: true,
  lowercase_authority: true,
  collapse_slashes: true,
  sort_query: true,
  drop_fragment: true,
  strip_prefixes: ["utm_"],
  strip_params: ["fbclid", "gclid", "mc_cid", "mc_eid"],
}

///|
/// Construct a `CanonPolicy` overriding only the specified fields.
pub fn CanonPolicy::new(
  drop_default_port~ : Bool = canon_policy.drop_default_port,
  lowercase_authority~ : Bool = canon_policy.lowercase_authority,
  collapse_slashes~ : Bool = canon_policy.collapse_slashes,
  sort_query~ : Bool = canon_policy.sort_query,
  drop_fragment~ : Bool = canon_policy.drop_fragment,
  strip_prefixes? : Array[String],
  strip_params? : Array[String],
) -> CanonPolicy {
  {
    drop_default_port,
    lowercase_authority,
    collapse_slashes,
    sort_query,
    drop_fragment,
    strip_prefixes: strip_prefixes.unwrap_or(canon_policy.strip_prefixes.copy()),
    strip_params: strip_params.unwrap_or(canon_policy.strip_params.copy()),
  }
}

///|
/// Three-layer merge (`Preset < Config < Flat`) via `@moonknob.Merge`.
pub impl @moonknob.Mergeable for CanonPolicy with fn merge_into(
  base,
  extra,
  m,
  prefix,
) {
  {
    drop_default_port: m.pick(
      @moonknob.Merge::scoped_name(prefix, "drop_default_port"),
      base.drop_default_port,
      Some(extra.drop_default_port),
    ),
    lowercase_authority: m.pick(
      @moonknob.Merge::scoped_name(prefix, "lowercase_authority"),
      base.lowercase_authority,
      Some(extra.lowercase_authority),
    ),
    collapse_slashes: m.pick(
      @moonknob.Merge::scoped_name(prefix, "collapse_slashes"),
      base.collapse_slashes,
      Some(extra.collapse_slashes),
    ),
    sort_query: m.pick(
      @moonknob.Merge::scoped_name(prefix, "sort_query"),
      base.sort_query,
      Some(extra.sort_query),
    ),
    drop_fragment: m.pick(
      @moonknob.Merge::scoped_name(prefix, "drop_fragment"),
      base.drop_fragment,
      Some(extra.drop_fragment),
    ),
    strip_prefixes: m.pick_list(
      @moonknob.Merge::scoped_name(prefix, "strip_prefixes"),
      base.strip_prefixes,
      Some(extra.strip_prefixes),
      strategy=@moonknob.ListMerge::Replace,
    ),
    strip_params: m.pick_list(
      @moonknob.Merge::scoped_name(prefix, "strip_params"),
      base.strip_params,
      Some(extra.strip_params),
      strategy=@moonknob.ListMerge::Replace,
    ),
  }
}

///|
/// Combine two `CanonPolicy` values using `@moonknob.Merge`.
pub fn CanonPolicy::merge(
  self : CanonPolicy,
  extra : CanonPolicy,
  wins~ : @moonknob.Wins = Extra,
) -> CanonPolicy {
  @moonknob.Merge::new(wins).combine(self, extra)
}

///|
/// Canonicalize this URL according to `policy` for caching or deduplication.
pub fn Url::canonicalize(
  self : Url,
  policy~ : CanonPolicy = canon_policy,
) -> Url {
  let scheme = match self.scheme {
    Some(s) if policy.lowercase_authority => Some(lower(s))
    other => other
  }
  let host = match self.host {
    Some(h) if policy.lowercase_authority =>
      Some(lower(normalize_escapes(h[:])))
    Some(h) => Some(normalize_escapes(h[:]))
    None => None
  }
  let port = match (scheme, self.port) {
    (Some(s), Some(p)) if policy.drop_default_port && port_of(s[:]) == Some(p) =>
      None
    _ => self.port
  }
  let mut path = remove_dots(normalize_escapes(self.path[:]))
  if policy.collapse_slashes {
    path = collapse_dup_slashes(path[:])
  }
  let query = match self.query {
    None => None
    Some(q) =>
      try {
        let parsed = Query::decode(@utf8.encode(q[:]))
        let kept : Array[(String, String)] = []
        for pair in parsed.entries() {
          if !should_strip(pair.0, policy) {
            kept.push(pair)
          }
        }
        let filtered = Query::new(pairs=kept)
        if policy.sort_query {
          filtered.sort()
        }
        if filtered.is_empty() {
          None
        } else {
          Some(filtered.encode())
        }
      } catch {
        _ => Some(q)
      }
  }
  let fragment = if policy.drop_fragment { None } else { self.fragment }
  { scheme, userinfo: self.userinfo, host, port, path, query, fragment, }
}

///|
fn collapse_dup_slashes(path : StringView) -> String {
  let out = StringBuilder()
  let mut prev_slash = false
  for ch in path {
    if ch == '/' {
      if !prev_slash {
        out.write_char('/')
      }
      prev_slash = true
    } else {
      out.write_char(ch)
      prev_slash = false
    }
  }
  out.to_string()
}

///|
fn should_strip(name : String, policy : CanonPolicy) -> Bool {
  let low = lower(name)
  for exact in policy.strip_params {
    if low == lower(exact) {
      return true
    }
  }
  for pfx in policy.strip_prefixes {
    if starts(low[:], lower(pfx)[:]) {
      return true
    }
  }
  false
}

///|
/// Whether two URLs share the exact same origin tuple (`scheme`, `host`, `port`).
///
/// Opaque origins (`"null"`) are never same-origin with anything.
pub fn same_origin(a : Url, b : Url) -> Bool {
  let oa = a.origin()
  let ob = b.origin()
  oa != "null" && oa == ob
}

///|
/// RFC 6265bis schemeful `same_site` check using the Public Suffix List.
///
/// Two URLs are same-site iff they share the same non-opaque scheme and the
/// same registrable domain (`eTLD+1`), or the exact same IP/host when no
/// registrable domain exists.
pub fn same_site(a : Url, b : Url, include_private~ : Bool = true) -> Bool {
  if a.origin() == "null" || b.origin() == "null" {
    return false
  }
  let sa = match a.scheme {
    Some(s) => lower(s)
    None => return false
  }
  let sb = match b.scheme {
    Some(s) => lower(s)
    None => return false
  }
  if sa != sb {
    return false
  }
  let ha = match a.host {
    Some(h) if !h.is_empty() => lower(h)
    _ => return false
  }
  let hb = match b.host {
    Some(h) if !h.is_empty() => lower(h)
    _ => return false
  }
  if ha == hb {
    return true
  }
  if literal(ha) || literal(hb) {
    return false
  }
  let ra = @psl.registrable_domain(ha[:], include_private~)
  let rb = @psl.registrable_domain(hb[:], include_private~)
  match (ra, rb) {
    (Some(x), Some(y)) => x == y
    _ => false
  }
}
