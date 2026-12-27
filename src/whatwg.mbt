// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
/// A URL under construction: what the WHATWG algorithms hold while reading.
priv struct Parts {
  mut scheme : String
  mut username : String
  mut password : String
  mut host : String?
  mut port : Int32?
  mut path : Array[String]
  mut opaque_path : Bool
  mut query : String?
  mut fragment : String?
}

///|
fn empty_parts() -> Parts {
  {
    scheme: "",
    username: "",
    password: "",
    host: None,
    port: None,
    path: [],
    opaque_path: false,
    query: None,
    fragment: None,
  }
}

///|
/// The states of the WHATWG basic URL parser (§4.4).
#derive(Eq)
priv enum State {
  SchemeStart
  Scheme
  NoScheme
  SpecialRelativeOrAuthority
  PathOrAuthority
  Relative
  RelativeSlash
  SpecialAuthoritySlashes
  SpecialAuthorityIgnoreSlashes
  Authority
  Host
  Hostname
  Port
  File
  FileSlash
  FileHost
  PathStart
  Path
  OpaquePath
  Query
  Fragment
}

///|
fn whatwg_decode(text : StringView, base : Url?) -> Url raise Refused {
  let base = match base {
    Some(base) => Some(parts_of(base))
    None => None
  }
  to_url(parse(text, base, None, None, None))
}

///|
/// Parse a URL under `syntax` and return both the parsed `Url` and any
/// non-fatal WHATWG validation warning codes encountered during parsing.
#callsite(autofill(loc))
pub fn decode_with_warnings(
  text : StringView,
  syntax~ : Syntax = Whatwg,
  base? : Url,
  loc~ : SourceLoc,
) -> (Url, Array[String]) raise Refused {
  let _ = loc
  match syntax {
    Rfc3986 => (Url::decode(text, syntax=Rfc3986, base?), [])
    Whatwg => {
      let warnings : Array[String] = []
      let base_parts = match base {
        Some(base) => Some(parts_of(base))
        None => None
      }
      let parts = parse(text, base_parts, None, None, Some(warnings))
      (to_url(parts), warnings)
    }
  }
}

///|
fn parts_of(url : Url) -> Parts raise Refused {
  parse(url.encode()[:], None, None, None, None)
}

///|
fn warn(warnings : Array[String]?, code : String) -> Unit {
  match warnings {
    Some(list) => list.push(code)
    None => ()
  }
}

///|
/// The basic URL parser (§4.4).
fn parse(
  text : StringView,
  base : Parts?,
  seed : Parts?,
  only : State?,
  warnings : Array[String]?,
) -> Parts raise Refused {
  let input = clean(text, trim=seed is None && only is None, warnings)
  let n = input.length()
  let url = seed.unwrap_or_else(empty_parts)
  let mut state = only.unwrap_or(SchemeStart)
  let mut buffer : Array[Char] = []
  let mut at_sign = false
  let mut in_brackets = false
  let mut password_token = false
  let mut host_at = 0
  let mut pointer = 0
  while true {
    let c = code(input, pointer)
    match state {
      SchemeStart =>
        match c {
          Some(character) if letter(character.to_int()) => {
            buffer.push(down(character))
            state = Scheme
          }
          _ =>
            if only is None {
              state = NoScheme
              pointer -= 1
            } else {
              raise Scheme(at=pointer)
            }
        }
      Scheme =>
        match c {
          Some(character) if alpha(character.to_int()) ||
            digit(character.to_int()) ||
            plus_minus_dot(character) => buffer.push(down(character))
          Some(':') => {
            if only is Some(_) {
              let name = text_of(buffer)
              if special(url.scheme) != special(name[:]) {
                return url
              }
              if (credentials(url) || url.port is Some(_)) && name == "file" {
                return url
              }
              if url.scheme == "file" && url.host is Some("") {
                return url
              }
            }
            url.scheme = text_of(buffer)
            if only is Some(_) {
              if url.port == port_of(url.scheme[:]) {
                url.port = None
              }
              return url
            }
            buffer = []
            if url.scheme == "file" {
              state = File
            } else if special(url.scheme[:]) {
              match base {
                Some(base) if base.scheme == url.scheme =>
                  state = SpecialRelativeOrAuthority
                _ => state = SpecialAuthoritySlashes
              }
            } else if code(input, pointer + 1) is Some('/') {
              state = PathOrAuthority
              pointer += 1
            } else {
              url.path = [""]
              url.opaque_path = true
              state = OpaquePath
            }
          }
          _ =>
            if only is None {
              buffer = []
              state = NoScheme
              pointer = -1
            } else {
              raise Scheme(at=pointer)
            }
        }
      NoScheme =>
        match base {
          None => raise Scheme(at=pointer)
          Some(base) =>
            if base.opaque_path && c != Some('#') {
              raise Scheme(at=pointer)
            } else if base.opaque_path {
              url.scheme = base.scheme
              url.path = base.path.copy()
              url.opaque_path = true
              url.query = base.query
              url.fragment = Some("")
              state = Fragment
            } else if base.scheme != "file" {
              state = Relative
              pointer -= 1
            } else {
              state = File
              pointer -= 1
            }
        }
      SpecialRelativeOrAuthority =>
        if c == Some('/') && code(input, pointer + 1) == Some('/') {
          state = SpecialAuthorityIgnoreSlashes
          pointer += 1
        } else {
          warn(warnings, "special-scheme-missing-following-solidus")
          state = Relative
          pointer -= 1
        }
      PathOrAuthority =>
        if c == Some('/') {
          state = Authority
        } else {
          state = Path
          pointer -= 1
        }
      Relative => {
        let (next_state, next_ptr) = relative_step(
          url, base, c, pointer, warnings,
        )
        state = next_state
        pointer = next_ptr
      }
      RelativeSlash => {
        let (next_state, next_ptr) = relative_slash_step(
          url, base, c, pointer, warnings,
        )
        state = next_state
        pointer = next_ptr
      }
      SpecialAuthoritySlashes =>
        if c == Some('/') && code(input, pointer + 1) == Some('/') {
          state = SpecialAuthorityIgnoreSlashes
          pointer += 1
        } else {
          warn(warnings, "special-scheme-missing-following-solidus")
          state = SpecialAuthorityIgnoreSlashes
          pointer -= 1
        }
      SpecialAuthorityIgnoreSlashes =>
        if c != Some('/') && c != Some('\\') {
          state = Authority
          pointer -= 1
        } else {
          warn(warnings, "special-scheme-missing-following-solidus")
        }
      Authority => {
        let (next_state, next_ptr, next_at, next_host_at, next_pw) = authority_step(
          url, c, pointer, buffer, at_sign, host_at, password_token, warnings,
        )
        state = next_state
        pointer = next_ptr
        at_sign = next_at
        host_at = next_host_at
        password_token = next_pw
      }
      Host | Hostname => {
        let (done, next_state, next_ptr, next_brackets) = host_step(
          url,
          state == Hostname,
          c,
          pointer,
          buffer,
          in_brackets,
          host_at,
          only is Some(_),
        )
        if done {
          return url
        }
        state = next_state
        pointer = next_ptr
        in_brackets = next_brackets
      }
      Port => {
        let (done, next_state, next_ptr) = port_step(
          url,
          c,
          pointer,
          buffer,
          only is Some(_),
        )
        if done {
          return url
        }
        state = next_state
        pointer = next_ptr
      }
      File => {
        let (next_state, next_ptr) = file_step(url, base, input, c, pointer)
        state = next_state
        pointer = next_ptr
      }
      FileSlash => {
        let (next_state, next_ptr) = file_slash_step(
          url, base, input, c, pointer,
        )
        state = next_state
        pointer = next_ptr
      }
      FileHost => {
        let (done, next_state, next_ptr) = file_host_step(
          url,
          c,
          pointer,
          buffer,
          host_at,
          only is Some(_),
        )
        if done {
          return url
        }
        state = next_state
        pointer = next_ptr
      }
      PathStart => {
        let (next_state, next_ptr) = path_start_step(
          url,
          c,
          pointer,
          only is Some(_),
        )
        state = next_state
        pointer = next_ptr
      }
      Path => {
        let (next_state, next_ptr) = path_step(
          url,
          c,
          pointer,
          buffer,
          only is Some(_),
          warnings,
        )
        state = next_state
        pointer = next_ptr
      }
      OpaquePath => state = opaque_path_step(url, input, c, pointer)
      Query =>
        if (only is None && c == Some('#')) || c is None {
          let set = if special(url.scheme[:]) { SpecialQuery } else { Query }
          url.query = Some(
            url.query.unwrap_or("") + escape_with(text_of(buffer)[:], set),
          )
          buffer = []
          if c == Some('#') {
            url.fragment = Some("")
            state = Fragment
          }
        } else if c is Some(character) {
          buffer.push(character)
        }
      Fragment =>
        if c is Some(character) {
          push_escaped(buffer, character, Fragment)
        }
    }
    if pointer >= n {
      break
    }
    pointer += 1
  }
  if buffer.length() > 0 && state == Fragment {
    url.fragment = Some(
      url.fragment.unwrap_or("") + escape_with(text_of(buffer)[:], Fragment),
    )
  }
  url
}
