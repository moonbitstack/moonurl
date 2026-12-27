// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
test "U01: Url supports Show, Compare, Hash, ToJson, FromJson" {
  let a = @moonurl.Url::decode("https://a.example/x", syntax=@moonurl.Whatwg)
  let b = @moonurl.Url::decode("https://b.example/x", syntax=@moonurl.Whatwg)
  assert_eq(a.to_string(), "https://a.example/x")
  assert_true(a < b)
  let seen : Map[@moonurl.Url, Int32] = Map([])
  seen.set(a, 1)
  seen.set(b, 2)
  assert_eq(seen.get(a), Some(1))
  let json = @json.ToJson::to_json(a)
  let decoded : @moonurl.Url = @json.from_json(json)
  assert_eq(decoded, a)
}

///|
test "U03: decode_with_warnings collects non-fatal WHATWG warnings" {
  let (url, warnings) = @moonurl.decode_with_warnings(
    "  https:\\\\example.test/a\\b\n",
  )
  assert_eq(url.encode(), "https://example.test/a/b")
  assert_true(warnings.length() > 0)
  let (clean, no_warn) = @moonurl.decode_with_warnings(
    "https://example.test/a/b",
  )
  assert_eq(clean.encode(), "https://example.test/a/b")
  assert_eq(no_warn.length(), 0)
}

///|
test "U05: escape_into writes percent-encoded octets directly to Logger" {
  let out = StringBuilder()
  @moonurl.escape_into(out, b"a b/c?d"[:], kind=@moonurl.Segment)
  assert_eq(out.to_string(), "a%20b%2Fc%3Fd")
}

///|
test "U06: Query indexing, iter2, length, is_empty, and Limits::merge" {
  let empty = @moonurl.Query::new()
  assert_true(empty.is_empty())
  assert_eq(empty.length(), 0)
  let q = @moonurl.Query::decode(b"a=1&b=2+3&a=4"[:])
  assert_false(q.is_empty())
  assert_eq(q.length(), 3)
  assert_eq(q["a"], "1")
  assert_eq(q["b"], "2 3")
  assert_eq(q["missing"], "")
  let seen : Array[(String, String)] = []
  for k, v in q {
    seen.push((k, v))
  }
  assert_eq(seen, [("a", "1"), ("b", "2 3"), ("a", "4")])
  let merged = @moonurl.limits.merge(@moonurl.Limits::new(pairs=10))
  assert_eq(merged.pairs, 10)
  assert_eq(merged.size, @moonurl.limits.size)
  let err_caught = try {
    let _ = @moonurl.Query::decode(
      b"a=1&b=2&c=3"[:],
      limits=@moonurl.Limits::new(pairs=2),
    )
    false
  } catch {
    @moonurl.Pairs(limit=2) => true
    _ => false
  }
  assert_true(err_caught)
}

///|
test "U08: idna Options::merge via moonknob" {
  let base = @idna.options
  let extra : @idna.Options = { ..@idna.options, std3: true, dns_length: true, }
  let merged = base.merge(extra)
  assert_true(merged.std3)
  assert_true(merged.dns_length)
  let kept = base.merge(extra, wins=Base)
  assert_false(kept.std3)
}

///|
test "U11: RFC 3987 Iri bidirectional mapping preserves structural escapes" {
  let url = @moonurl.Url::decode(
    "https://xn--mnchen-3ya.example/a%2Fb/%E9%AA%87%E5%85%94?q=%E4%B8%AD%E6%96%87#top",
    syntax=@moonurl.Whatwg,
  )
  let iri = url.to_iri()
  assert_eq(iri.host, Some("münchen.example"))
  assert_eq(iri.path, "/a%2Fb/骇兔")
  assert_eq(iri.query, Some("q=中文"))
  let back = iri.to_url()
  assert_eq(back.host, Some("xn--mnchen-3ya.example"))
  assert_eq(back.path, "/a%2Fb/%E9%AA%87%E5%85%94")
  assert_eq(back.query, Some("q=%E4%B8%AD%E6%96%87"))
  let parsed = @moonurl.Iri::parse("https://例子.测试/路径/a%2Fb")
  assert_eq(parsed.encode(), "https://例子.测试/路径/a%2Fb")
  let ascii = parsed.to_url()
  assert_eq(ascii.host, Some("xn--fsqu00a.xn--0zwm56d"))
  assert_true(ascii.path.contains("%2F"))
}

///|
test "U15: CanonPolicy canonicalize, same_origin, and schemeful same_site" {
  let u1 = @moonurl.Url::decode(
    "HTTPS://Example.COM:443/a//b/../c?utm_source=x&z=2&a=1&fbclid=9#frag",
    syntax=@moonurl.Whatwg,
  )
  let u2 = @moonurl.Url::decode(
    "https://example.com/a/c?a=1&z=2",
    syntax=@moonurl.Whatwg,
  )
  assert_eq(u1.canonicalize().encode(), u2.canonicalize().encode())
  assert_true(@moonurl.same_origin(u1, u2))
  let http_u = @moonurl.Url::decode(
    "http://sub.example.com/",
    syntax=@moonurl.Whatwg,
  )
  let https_u = @moonurl.Url::decode(
    "https://sub.example.com/",
    syntax=@moonurl.Whatwg,
  )
  assert_false(@moonurl.same_site(http_u, https_u))
  let uk_a = @moonurl.Url::decode("https://a.co.uk/", syntax=@moonurl.Whatwg)
  let uk_b = @moonurl.Url::decode("https://b.co.uk/", syntax=@moonurl.Whatwg)
  let uk_sub = @moonurl.Url::decode(
    "https://x.a.co.uk/",
    syntax=@moonurl.Whatwg,
  )
  assert_false(@moonurl.same_site(uk_a, uk_b))
  assert_true(@moonurl.same_site(uk_a, uk_sub))
  let custom = @moonurl.canon_policy.merge(
    @moonurl.CanonPolicy::new(drop_fragment=false),
  )
  assert_false(custom.drop_fragment)
}

///|
test "U16: file:// URL and Posix/Windows/UNC path round-trips" {
  let posix_path = "/tmp/my dir/a#b?c%20d.txt"
  let p_url = @moonurl.Url::from_file_path(posix_path, platform=Posix)
  assert_eq(p_url.scheme, Some("file"))
  assert_eq(p_url.to_file_path(platform=Posix), posix_path)
  let win_path = "C:\\Users\\Ada\\file #1?.txt"
  let w_url = @moonurl.Url::from_file_path(win_path, platform=Windows)
  assert_eq(w_url.to_file_path(platform=Windows), win_path)
  let unc_path = "\\\\fileserver\\share\\dir\\doc.pdf"
  let u_url = @moonurl.Url::from_file_path(unc_path, platform=Windows)
  assert_eq(u_url.host, Some("fileserver"))
  assert_eq(u_url.to_file_path(platform=Windows), unc_path)
  let rel_err = try {
    let _ = @moonurl.Url::from_file_path("relative/path", platform=Posix)
    false
  } catch {
    @moonurl.FilePath(_) => true
    _ => false
  }
  assert_true(rel_err)
  let nul_err = try {
    let _ = @moonurl.Url::from_file_path("/tmp/a\u{0}b", platform=Posix)
    false
  } catch {
    @moonurl.FilePath(_) => true
    _ => false
  }
  assert_true(nul_err)
  let pct_nul = @moonurl.Url::decode(
    "file:///tmp/a%00b",
    syntax=@moonurl.Whatwg,
  )
  let pct_nul_err = try {
    let _ = pct_nul.to_file_path(platform=Posix)
    false
  } catch {
    @moonurl.FilePath(_) => true
    _ => false
  }
  assert_true(pct_nul_err)
}
