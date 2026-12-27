// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
test "PSL standard ICANN rules" {
  assert_eq(@psl.public_suffix("example.com"), Some("com"))
  assert_eq(@psl.registrable_domain("a.b.example.com"), Some("example.com"))
  assert_eq(@psl.public_suffix("foo.bar.co.uk"), Some("co.uk"))
  assert_eq(@psl.registrable_domain("foo.bar.co.uk"), Some("bar.co.uk"))
  assert_eq(@psl.registrable_domain("co.uk"), None)
  assert_true(@psl.is_public_suffix("co.uk"))
  assert_false(@psl.is_public_suffix("example.co.uk"))
}

///|
test "PSL wildcard and exception rules" {
  assert_eq(@psl.public_suffix("foo.ck"), Some("foo.ck"))
  assert_eq(@psl.registrable_domain("bar.foo.ck"), Some("bar.foo.ck"))
  assert_eq(@psl.public_suffix("www.ck"), Some("ck"))
  assert_eq(@psl.registrable_domain("www.ck"), Some("www.ck"))
  assert_eq(@psl.public_suffix("sub.city.kobe.jp"), Some("kobe.jp"))
  assert_eq(@psl.public_suffix("sub.ward.kobe.jp"), Some("ward.kobe.jp"))
}

///|
test "PSL private section and custom rule overlays" {
  assert_eq(@psl.public_suffix("app.github.io"), Some("github.io"))
  assert_eq(@psl.registrable_domain("app.github.io"), Some("app.github.io"))
  assert_eq(
    @psl.public_suffix("app.github.io", include_private=false),
    Some("io"),
  )
  let custom = @psl.Psl::new().with_rules(["corp.internal"])
  assert_eq(
    custom.registrable_domain("team.corp.internal"),
    Some("team.corp.internal"),
  )
  assert_true(custom.is_public_suffix("corp.internal"))
}

///|
test "PSL punycode and trailing dot handling" {
  assert_eq(@psl.public_suffix("EXAMPLE.XN--P1AI."), Some("xn--p1ai"))
  assert_eq(
    @psl.registrable_domain("sub.example.xn--p1ai."),
    Some("example.xn--p1ai"),
  )
  assert_eq(@psl.public_suffix(""), None)
  assert_eq(@psl.registrable_domain(".bad"), None)
}
