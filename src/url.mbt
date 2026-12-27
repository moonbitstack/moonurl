// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
/// Which component an octet is going into, and so which octets may stand for
/// themselves (RFC 3986 §2.2, §3).
///
/// `&` is ordinary inside a path and a separator inside a query. The grammar
/// answers that, not the caller.
#derive(Eq, Debug)
pub(all) enum Kind {
  /// Unreserved only — everything else is escaped. This is what one piece of a
  /// query goes out as, since `&` and `=` inside a value must not read as the
  /// separators they look like.
  Bare
  /// `reg-name` (§3.2.2): unreserved and sub-delims.
  Host
  /// `userinfo` (§3.2.1): `reg-name` and `:`.
  Userinfo
  /// One `segment` (§3.3): `pchar`, so `/` is escaped and stays one segment.
  Segment
  /// A whole `path` (§3.3): `pchar` and `/`.
  Path
  /// `query` (§3.4): `pchar`, `/` and `?`.
  Query
  /// `fragment` (§3.5): the same set as `query`.
  Fragment
  /// A whole URI reference: everything the grammar allows anywhere, `%`
  /// included. What a `Location` header carries — the value is already a URI,
  /// and only the octets no URI may contain need escaping.
  Whole
}

///|
pub extend Kind with Eq::{equal, not_equal}

///|
pub extend Kind with Debug::{to_repr}

///|
/// The strictest component, for when nothing says. Escaping an octet that did
/// not need it changes nothing; leaving one that did changes where the
/// component ends.
pub let kind : Kind = Bare

///|
/// A URI reference taken apart (RFC 3986 §3).
///
/// No `scheme` makes it relative (§4.2). No `host` means no authority, which is
/// not an empty host — `file:///tmp` has one, `mailto:x@y` has none.
///
/// Fields stay percent-encoded. Decoding on the way in would lose the difference
/// between a `/` that separates two segments and a `%2F` inside one.
#derive(Eq, Compare, Hash, Debug)
pub(all) struct Url {
  /// The scheme with no colon, `https` rather than `https:`.
  scheme : String?
  /// `user:password` as the authority spelled it, both still escaped.
  userinfo : String?
  /// A name in ASCII, an IPv4 address in dotted decimal, or an IPv6 address
  /// without its brackets.
  host : String?
  /// The port as a number. Nothing means the authority wrote none, which is
  /// not the same as the scheme having a default.
  port : Int32?
  /// The path, always a string: a reference with an authority and nothing
  /// after it has the empty path, not no path.
  path : String
  /// What follows the `?`, still escaped. Nothing means no query at all,
  /// which a bare `?` distinguishes from an empty one.
  query : String?
  /// What follows the `#`, still escaped.
  fragment : String?
}

///|
pub extend Url with Eq::{equal, not_equal}

///|
pub extend Url with Compare::{compare}

///|
pub extend Url with Hash::{hash_combine}

///|
pub extend Url with Debug::{to_repr}

///|
pub impl Show for Url with fn output(self, logger) {
  logger.write_string(self.encode())
}

///|
pub extend Url with Show::{output, to_string}

///|
pub impl @json.ToJson for Url with fn to_json(self) {
  @json.Json::string(self.encode())
}

///|
pub impl @json.FromJson for Url with fn from_json(json, path) {
  match json {
    @json.Json::String(text) =>
      Url::decode(text[:], syntax=Whatwg) catch {
        _ =>
          Url::decode(text[:], syntax=Rfc3986) catch {
            err =>
              raise @json.JsonDecodeError(
                (path, "invalid URL '\{text}': \{err}"),
              )
          }
      }
    _ => raise @json.JsonDecodeError((path, "expected URL string"))
  }
}

///|
/// Why a string is not a URI reference. Only the authority can fail under RFC
/// 3986; WHATWG refuses any malformed input.
#derive(Eq, Debug)
pub(all) suberror Refused {
  /// A port that is not digits, at this offset.
  Port(at~ : Int32)
  /// An IP-literal with no closing bracket, at the opening one's offset.
  Host(at~ : Int32)
  /// A host that is not a host: an empty one where one is needed, a code point
  /// the grammar forbids in one, or a name the IDNA rules refuse.
  Name(at~ : Int32)
  /// A number that reads as an IP address and is not one.
  Address(at~ : Int32)
  /// Input with no scheme, and no base to take one from.
  Scheme(at~ : Int32)
  /// A filesystem path that cannot be represented as a `file://` URL.
  FilePath(at~ : Int32)
}

///|
pub extend Refused with Eq::{equal, not_equal}

///|
pub extend Refused with Debug::{to_repr}

///|
pub impl Show for Refused with fn output(self, logger) {
  match self {
    Port(at~) => logger.write_string("invalid port at \{at}")
    Host(at~) => logger.write_string("invalid host at \{at}")
    Name(at~) => logger.write_string("invalid host name at \{at}")
    Address(at~) => logger.write_string("invalid IP address at \{at}")
    Scheme(at~) => logger.write_string("invalid scheme at \{at}")
    FilePath(at~) => logger.write_string("invalid file path at \{at}")
  }
}

///|
/// Why a form-encoded query exceeded configured resource limits.
#derive(Eq, Debug)
pub(all) suberror Exceeded {
  /// A form-encoded string with more pairs than the limit.
  Pairs(limit~ : Int32)
  /// One form-encoded pair longer than the limit, in octets.
  Pair(limit~ : Int32, got~ : Int32)
}

///|
pub extend Exceeded with Eq::{equal, not_equal}

///|
pub extend Exceeded with Debug::{to_repr}

///|
pub impl Show for Exceeded with fn output(self, logger) {
  match self {
    Pairs(limit~) => logger.write_string("query exceeds \{limit} pairs")
    Pair(limit~, got~) =>
      logger.write_string("query pair of \{got} bytes exceeds \{limit}")
  }
}

///|
/// Which grammar decides what a string means.
#derive(Eq, Debug)
pub(all) enum Syntax {
  /// RFC 3986: the generic grammar, where `http://h:80/` keeps its port and
  /// `http:g` is a URI with scheme `http`.
  Rfc3986
  /// The WHATWG URL Standard: special schemes with their default ports,
  /// backslashes as soliduses, IPv4 in any of its spellings, and a host name
  /// run through IDNA.
  Whatwg
}

///|
pub extend Syntax with Eq::{equal, not_equal}

///|
pub extend Syntax with Debug::{to_repr}

///|
/// The grammar [`Url::decode`] uses when nothing says.
pub let rfc3986 : Syntax = Rfc3986

///|
/// Take a reference apart.
///
/// Under `Rfc3986` any string splits (§3), and only the authority can be
/// malformed. Under `Whatwg` the string is what a browser would make of it: a
/// reference that does not parse is refused rather than guessed at.
///
/// `base` resolves a relative reference against one, in whichever grammar is
/// asked for. The WHATWG algorithm takes the base as text and parses it again,
/// so a base that is itself not a URL is refused here too.
///
/// ```mbt check
/// test {
///   // RFC 3986 keeps the reference as it was written.
///   let url = @moonurl.Url::decode("HTTP://EXAMPLE.test:80/a/../b?q#f")
///   assert_eq(url.encode(), "HTTP://EXAMPLE.test:80/a/../b?q#f")
///   let whatwg = @moonurl.Url::decode(
///     "HTTP://EXAMPLE.test:80/a/../b",
///     syntax=@moonurl.Whatwg,
///   )
///   assert_eq(whatwg.encode(), "http://example.test/b")
/// }
/// ```
#callsite(autofill(loc))
pub fn Url::decode(
  text : StringView,
  syntax~ : Syntax = rfc3986,
  base? : Url,
  loc~ : SourceLoc,
) -> Url raise Refused {
  let _ = loc
  match syntax {
    Rfc3986 => {
      let reference = split(text)
      match base {
        Some(base) => base.resolve(reference)
        None => reference
      }
    }
    Whatwg => whatwg_decode(text, base)
  }
}

///|
/// A reference this shape, for building one rather than reading one.
pub fn Url::new(
  scheme? : String,
  userinfo? : String,
  host? : String,
  port? : Int32,
  path~ : String = "",
  query? : String,
  fragment? : String,
) -> Url {
  { scheme, userinfo, host, port, path, query, fragment, }
}

///|
/// Put the reference back together (RFC 3986 §5.3).
pub fn Url::encode(self : Url) -> String {
  let out = StringBuilder()
  match self.scheme {
    Some(scheme) => {
      out.write_string(scheme)
      out.write_char(':')
    }
    None => ()
  }
  match self.authority() {
    Some(authority) => {
      out.write_string("//")
      out.write_string(authority)
    }
    None => ()
  }
  // A path that begins with two soliduses, under no authority, would read
  // back as one: `./` in front of it keeps it a path (§4.5).
  if self.host is None && starts(self.path[:], "//") {
    out.write_string("/.")
  }
  out.write_string(self.path)
  match self.query {
    Some(query) => {
      out.write_char('?')
      out.write_string(query)
    }
    None => ()
  }
  match self.fragment {
    Some(fragment) => {
      out.write_char('#')
      out.write_string(fragment)
    }
    None => ()
  }
  out.to_string()
}

///|
/// The authority as one string, brackets restored around an IP-literal (§3.2).
pub fn Url::authority(self : Url) -> String? {
  match self.host {
    None => None
    Some(host) => {
      let out = StringBuilder()
      match self.userinfo {
        Some(userinfo) => {
          out.write_string(userinfo)
          out.write_char('@')
        }
        None => ()
      }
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
      Some(out.to_string())
    }
  }
}

///|
/// A reference with a scheme and no fragment is a URI (§3); anything else is a
/// relative reference or a same-document one.
pub fn Url::is_absolute(self : Url) -> Bool {
  self.scheme is Some(_) && self.fragment is None
}

///|
fn code(input : Array[Char], pointer : Int32) -> Char? {
  if pointer >= 0 && pointer < input.length() {
    Some(input[pointer])
  } else {
    None
  }
}

///|
fn letter(point : Int32) -> Bool {
  (point >= 0x41 && point <= 0x5A) || (point >= 0x61 && point <= 0x7A)
}

///|
fn plus_minus_dot(character : Char) -> Bool {
  character == '+' || character == '-' || character == '.'
}

///|
fn down(character : Char) -> Char {
  let point = character.to_int()
  if point >= 0x41 && point <= 0x5A {
    (point + 32).unsafe_to_char()
  } else {
    character
  }
}

///|
fn special(scheme : StringView) -> Bool {
  port_of(scheme) is Some(_) || scheme == "file"
}

///|
fn port_of(scheme : StringView) -> Int32? {
  match scheme {
    "ftp" => Some(21)
    "http" => Some(80)
    "https" => Some(443)
    "ws" => Some(80)
    "wss" => Some(443)
    _ => None
  }
}
