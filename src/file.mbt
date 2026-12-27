// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
/// Target filesystem convention for `file://` URL conversion.
#derive(Eq, Debug)
pub(all) enum FilePlatform {
  /// POSIX paths starting with `/` (e.g. `/tmp/hello.txt`).
  Posix
  /// Windows drive (`C:\foo`) or UNC (`\\server\share\foo`) paths.
  Windows
}

///|
pub extend FilePlatform with Eq::{equal, not_equal}

///|
pub extend FilePlatform with Debug::{to_repr}

///|
/// Convert a filesystem path to a `file://` [`Url`] without touching disk.
///
/// Rejects relative paths and paths containing NUL bytes (`\u{0}`).
pub fn Url::from_file_path(
  path : StringView,
  platform~ : FilePlatform,
) -> Url raise Refused {
  for i, ch in path {
    if ch.to_int() == 0 {
      raise FilePath(at=i)
    }
  }
  match platform {
    Posix => {
      guard path.length() > 0 && path[0].to_int() == 0x2F else {
        raise FilePath(at=0)
      }
      let encoded = encode_file_segment_path(path, allow_slash=true)
      {
        scheme: Some("file"),
        userinfo: None,
        host: Some(""),
        port: None,
        path: encoded,
        query: None,
        fragment: None,
      }
    }
    Windows => from_windows_path(path)
  }
}

///|
/// Convert a `file://` [`Url`] back into a filesystem path without touching disk.
///
/// Rejects non-`file` schemes, embedded NUL bytes (`%00`), and malformed drive
/// prefixes on Windows.
pub fn Url::to_file_path(
  self : Url,
  platform~ : FilePlatform,
) -> String raise Refused {
  guard self.scheme == Some("file") else { raise FilePath(at=0) }
  let raw_bytes = unescape(@utf8.encode(self.path[:])[:])
  for i = 0; i < raw_bytes.length(); i = i + 1 {
    if raw_bytes[i] == b'\x00' {
      raise FilePath(at=i)
    }
  }
  let decoded = @utf8.decode_lossy(raw_bytes[:])
  match platform {
    Posix => {
      let host = self.host.unwrap_or("")
      guard host == "" || host == "localhost" else { raise FilePath(at=0) }
      guard decoded.length() > 0 && decoded[0].to_int() == 0x2F else {
        raise FilePath(at=0)
      }
      decoded
    }
    Windows => to_windows_path(self.host.unwrap_or(""), decoded[:])
  }
}

///|
fn from_windows_path(path : StringView) -> Url raise Refused {
  let n = path.length()
  // UNC path: \\server\share\rest or //server/share/rest
  if n >= 2 && is_win_sep(path[0].to_int()) && is_win_sep(path[1].to_int()) {
    let rest = path[2:]
    let mut sep = -1
    for i = 0; i < rest.length(); i = i + 1 {
      if is_win_sep(rest[i].to_int()) {
        sep = i
        break
      }
    }
    guard sep > 0 else { raise FilePath(at=2) }
    let server = lower(rest[:sep].to_owned())
    let tail = encode_file_segment_path(rest[sep:], allow_slash=true)
    return {
      scheme: Some("file"),
      userinfo: None,
      host: Some(server),
      port: None,
      path: tail,
      query: None,
      fragment: None,
    }
  }
  // Drive letter path: C:\foo or C:/foo or C:
  if n >= 2 && alpha(path[0].to_int()) && path[1].to_int() == 0x3A {
    let drive_letter = path[:2].to_owned()
    let rest = if n == 2 {
      "/"[:]
    } else if is_win_sep(path[2].to_int()) {
      path[2:]
    } else {
      raise FilePath(at=2)
    }
    let tail = encode_file_segment_path(rest, allow_slash=true)
    return {
      scheme: Some("file"),
      userinfo: None,
      host: Some(""),
      port: None,
      path: "/" + drive_letter + tail,
      query: None,
      fragment: None,
    }
  }
  raise FilePath(at=0)
}

///|
fn to_windows_path(host : String, decoded : StringView) -> String raise Refused {
  if host != "" && host != "localhost" {
    let out = StringBuilder()
    out.write_string("\\\\")
    out.write_string(host)
    for ch in decoded {
      if ch == '/' {
        out.write_char('\\')
      } else {
        out.write_char(ch)
      }
    }
    return out.to_string()
  }
  // Expect /C:/... or /C:...
  guard decoded.length() >= 3 &&
    decoded[0].to_int() == 0x2F &&
    alpha(decoded[1].to_int()) &&
    (decoded[2].to_int() == 0x3A || decoded[2].to_int() == 0x7C) else {
    raise FilePath(at=0)
  }
  let out = StringBuilder()
  out.write_char(decoded[1].to_int().unsafe_to_char())
  out.write_char(':')
  let rest = decoded[3:]
  if rest.length() == 0 {
    out.write_char('\\')
  } else {
    for ch in rest {
      if ch == '/' {
        out.write_char('\\')
      } else {
        out.write_char(ch)
      }
    }
  }
  out.to_string()
}

///|
fn is_win_sep(cp : Int32) -> Bool {
  cp == 0x5C || cp == 0x2F
}

///|
fn encode_file_segment_path(path : StringView, allow_slash~ : Bool) -> String {
  let digits = "0123456789ABCDEF"
  let out = StringBuilder()
  for ch in path {
    let cp = ch.to_int()
    if cp == 0x5C && allow_slash {
      out.write_char('/')
    } else if cp == 0x2F && allow_slash {
      out.write_char('/')
    } else if cp == 0x20 ||
      cp == 0x23 ||
      cp == 0x25 ||
      cp == 0x3F ||
      cp < 0x20 ||
      cp >= 0x7F {
      for b in @utf8.encode(one(ch)[:]) {
        let v = b.to_int()
        out.write_char('%')
        out.write_char(digits[v >> 4].unsafe_to_char())
        out.write_char(digits[v & 0xF].unsafe_to_char())
      }
    } else {
      out.write_char(ch)
    }
  }
  out.to_string()
}
