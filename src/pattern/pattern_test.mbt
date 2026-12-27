// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
test "UrlPattern parses full URL and extracts named captures" {
  let pat = @pattern.UrlPattern::parse(
    "https://*.example.com/users/:id/posts/*",
  )
  assert_true(pat.test_("https://blog.example.com/users/42/posts/hello/world"))
  assert_false(pat.test_("http://blog.example.com/users/42/posts/hello"))
  let res = pat.exec("https://blog.example.com/users/42/posts/hello/world")
  guard res is Some(m) else { fail("expected match") }
  assert_eq(m.hostname["0"], "blog")
  assert_eq(m.pathname["id"], "42")
  assert_eq(m.pathname["0"], "hello/world")
}

///|
test "UrlPattern supports optional groups and base_url" {
  let pat = @pattern.UrlPattern::parse(
    "/api/v1/:resource{/id}?",
    base_url="https://api.example.com",
  )
  assert_true(pat.test_("https://api.example.com/api/v1/items"))
  assert_true(pat.test_("https://api.example.com/api/v1/items/id"))
  let res = pat.exec("https://api.example.com/api/v1/items")
  guard res is Some(m) else { fail("expected match") }
  assert_eq(m.pathname["resource"], "items")
}

///|
test "UrlPattern::new matches individual components" {
  let pat = @pattern.UrlPattern::new(
    protocol="https",
    hostname="example.com",
    pathname="/items/:id",
  )
  let res = pat.exec("https://example.com/items/99?sort=asc#top")
  guard res is Some(m) else { fail("expected match") }
  assert_eq(m.pathname["id"], "99")
  assert_eq(m.search.input, "sort=asc")
  assert_eq(m.hash.input, "top")
}

///|
test "UrlPattern linear-time stress on repeated slashes" {
  let pat = @pattern.UrlPattern::new(pathname="/a/*/b")
  let slashes = StringBuilder()
  slashes.write_string("/a/")
  for i = 0; i < 1000; i = i + 1 {
    slashes.write_string("x/")
  }
  slashes.write_string("c")
  assert_false(pat.test_("https://example.com" + slashes.to_string()))
}
