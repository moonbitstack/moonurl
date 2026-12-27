// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
fn relative_step(
  url : Parts,
  base : Parts?,
  c : Char?,
  pointer : Int32,
  warnings : Array[String]?,
) -> (State, Int32) raise Refused {
  let base = match base {
    Some(b) => b
    None => raise Scheme(at=pointer)
  }
  url.scheme = base.scheme
  if c == Some('/') || (special(url.scheme[:]) && c == Some('\\')) {
    if c == Some('\\') {
      warn(warnings, "invalid-reverse-solidus")
    }
    return (RelativeSlash, pointer)
  }
  url.username = base.username
  url.password = base.password
  url.host = base.host
  url.port = base.port
  url.path = base.path.copy()
  url.query = base.query
  if c == Some('?') {
    url.query = Some("")
    (Query, pointer)
  } else if c == Some('#') {
    url.fragment = Some("")
    (Fragment, pointer)
  } else if c is Some(_) {
    url.query = None
    shorten(url)
    (Path, pointer - 1)
  } else {
    (Relative, pointer)
  }
}

///|
fn relative_slash_step(
  url : Parts,
  base : Parts?,
  c : Char?,
  pointer : Int32,
  warnings : Array[String]?,
) -> (State, Int32) raise Refused {
  if special(url.scheme[:]) && (c == Some('/') || c == Some('\\')) {
    if c == Some('\\') {
      warn(warnings, "invalid-reverse-solidus")
    }
    return (SpecialAuthorityIgnoreSlashes, pointer)
  }
  if c == Some('/') {
    return (Authority, pointer)
  }
  let base = match base {
    Some(b) => b
    None => raise Scheme(at=pointer)
  }
  url.username = base.username
  url.password = base.password
  url.host = base.host
  url.port = base.port
  (Path, pointer - 1)
}

///|
fn file_step(
  url : Parts,
  base : Parts?,
  input : Array[Char],
  c : Char?,
  pointer : Int32,
) -> (State, Int32) {
  url.scheme = "file"
  url.host = Some("")
  if c == Some('/') || c == Some('\\') {
    return (FileSlash, pointer)
  }
  match base {
    Some(base) if base.scheme == "file" => {
      url.host = base.host
      url.path = base.path.copy()
      url.query = base.query
      if c == Some('?') {
        url.query = Some("")
        (Query, pointer)
      } else if c == Some('#') {
        url.fragment = Some("")
        (Fragment, pointer)
      } else if c is Some(_) {
        url.query = None
        if drive_at(input, pointer) is Some(_) {
          url.path = []
        } else {
          shorten(url)
        }
        (Path, pointer - 1)
      } else {
        (File, pointer)
      }
    }
    _ => (Path, pointer - 1)
  }
}

///|
fn file_slash_step(
  url : Parts,
  base : Parts?,
  input : Array[Char],
  c : Char?,
  pointer : Int32,
) -> (State, Int32) {
  if c == Some('/') || c == Some('\\') {
    return (FileHost, pointer)
  }
  match base {
    Some(base) if base.scheme == "file" => {
      url.host = base.host
      if drive_at(input, pointer) is None &&
        base.path.length() > 0 &&
        drive(base.path[0][:]) == Some(true) {
        url.path.push(base.path[0])
      }
    }
    _ => ()
  }
  (Path, pointer - 1)
}

///|
fn file_host_step(
  url : Parts,
  c : Char?,
  pointer : Int32,
  buffer : Array[Char],
  host_at : Int32,
  only : Bool,
) -> (Bool, State, Int32) raise Refused {
  if c is None ||
    c == Some('/') ||
    c == Some('\\') ||
    c == Some('?') ||
    c == Some('#') {
    if !only && drive(text_of(buffer)[:]) is Some(_) {
      return (false, Path, pointer - 1)
    }
    if buffer.length() == 0 {
      url.host = Some("")
      return (only, PathStart, pointer - 1)
    }
    let name = host(text_of(buffer)[:], special=true, at=host_at)
    url.host = Some(if name == "localhost" { "" } else { name })
    buffer.clear()
    return (only, PathStart, pointer - 1)
  }
  if c is Some(character) {
    buffer.push(character)
  }
  (false, FileHost, pointer)
}

///|
fn path_start_step(
  url : Parts,
  c : Char?,
  pointer : Int32,
  only : Bool,
) -> (State, Int32) {
  if special(url.scheme[:]) {
    let next_ptr = if c != Some('/') && c != Some('\\') {
      pointer - 1
    } else {
      pointer
    }
    (Path, next_ptr)
  } else if !only && c == Some('?') {
    url.query = Some("")
    (Query, pointer)
  } else if !only && c == Some('#') {
    url.fragment = Some("")
    (Fragment, pointer)
  } else if c is Some(_) {
    let next_ptr = if c != Some('/') { pointer - 1 } else { pointer }
    (Path, next_ptr)
  } else {
    if only && url.host is None {
      url.path.push("")
    }
    (PathStart, pointer)
  }
}

///|
fn path_step(
  url : Parts,
  c : Char?,
  pointer : Int32,
  buffer : Array[Char],
  only : Bool,
  warnings : Array[String]?,
) -> (State, Int32) {
  if c is None ||
    c == Some('/') ||
    (special(url.scheme[:]) && c == Some('\\')) ||
    (!only && (c == Some('?') || c == Some('#'))) {
    if special(url.scheme[:]) && c == Some('\\') {
      warn(warnings, "invalid-reverse-solidus")
    }
    let piece = text_of(buffer)
    let slash = c == Some('/') || (special(url.scheme[:]) && c == Some('\\'))
    if dots(piece[:]) == 2 {
      shorten(url)
      if !slash {
        url.path.push("")
      }
    } else if dots(piece[:]) == 1 {
      if !slash {
        url.path.push("")
      }
    } else {
      if url.scheme == "file" &&
        url.path.length() == 0 &&
        drive(piece[:]) is Some(_) {
        buffer[1] = ':'
      }
      url.path.push(text_of(buffer))
    }
    buffer.clear()
    if c == Some('?') {
      url.query = Some("")
      (Query, pointer)
    } else if c == Some('#') {
      url.fragment = Some("")
      (Fragment, pointer)
    } else {
      (Path, pointer)
    }
  } else {
    if c is Some(character) {
      push_escaped(buffer, character, Path)
    }
    (Path, pointer)
  }
}

///|
fn opaque_path_step(
  url : Parts,
  input : Array[Char],
  c : Char?,
  pointer : Int32,
) -> State {
  if c == Some('?') {
    url.query = Some("")
    Query
  } else if c == Some('#') {
    url.fragment = Some("")
    Fragment
  } else if c == Some(' ') {
    let next = code(input, pointer + 1)
    if next == Some('?') || next == Some('#') {
      url.path[0] = url.path[0] + "%20"
    } else {
      url.path[0] = url.path[0] + " "
    }
    OpaquePath
  } else {
    if c is Some(character) {
      let out = StringBuilder()
      out.write_string(url.path[0])
      escape_point(out, character, C0Control)
      url.path[0] = out.to_string()
    }
    OpaquePath
  }
}

///|
fn to_url(parts : Parts) -> Url {
  let userinfo = if parts.username == "" && parts.password == "" {
    None
  } else if parts.password == "" {
    Some(parts.username)
  } else {
    Some(parts.username + ":" + parts.password)
  }
  let path = if parts.opaque_path {
    if parts.path.length() > 0 {
      parts.path[0]
    } else {
      ""
    }
  } else {
    let out = StringBuilder()
    for segment in parts.path {
      out.write_char('/')
      out.write_string(segment)
    }
    out.to_string()
  }
  {
    scheme: Some(parts.scheme),
    userinfo,
    host: parts.host,
    port: parts.port,
    path,
    query: parts.query,
    fragment: parts.fragment,
  }
}

///|
fn credentials(url : Parts) -> Bool {
  url.username != "" || url.password != ""
}

///|
fn shorten(url : Parts) -> Unit {
  if url.scheme == "file" &&
    url.path.length() == 1 &&
    drive(url.path[0][:]) is Some(_) {
    return
  }
  if url.path.length() > 0 {
    let _ = url.path.pop()
  }
}

///|
fn drive(text : StringView) -> Bool? {
  if text.length() != 2 || !alpha(text[0].to_int()) {
    return None
  }
  if text[1].to_int() == 0x3A {
    Some(true)
  } else if text[1].to_int() == 0x7C {
    Some(false)
  } else {
    None
  }
}

///|
fn drive_at(input : Array[Char], pointer : Int32) -> Bool? {
  guard pointer + 1 < input.length() && alpha(input[pointer].to_int()) else {
    return None
  }
  let kind = match input[pointer + 1] {
    ':' => Some(true)
    '|' => Some(false)
    _ => return None
  }
  if pointer + 2 == input.length() {
    return kind
  }
  match input[pointer + 2] {
    '/' | '\\' | '?' | '#' => kind
    _ => None
  }
}

///|
fn dots(text : StringView) -> Int32 {
  let mut rest = text
  let mut count = 0
  while true {
    if starts(rest, "%2e") || starts(rest, "%2E") {
      rest = rest[3:]
    } else if rest.length() > 0 && rest[0].to_int() == 0x2E {
      rest = rest[1:]
    } else {
      break
    }
    count += 1
  }
  if rest.length() > 0 || count > 2 {
    0
  } else {
    count
  }
}
