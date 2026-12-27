// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
/// What a variable holds (RFC 6570 §2.3): one string, a list of them, or a set
/// of named ones.
#derive(Eq, Debug)
pub(all) enum Value {
  /// A string.
  Text(String)
  /// A list, whose items are expanded in order.
  List(Array[String])
  /// An associative array: names with values, expanded in order.
  Pairs(Array[(String, String)])
}

///|
pub extend Value with Eq::{equal, not_equal}

///|
pub extend Value with Debug::{to_repr}

///|
/// Where the values of a template come from. Implement it for whatever holds
/// them — a map, a configuration record, a request's query.
///
/// ```mbt check
/// test {
///   let values : Map[String, @template.Value] = Map([])
///   values.set("q", @template.Value::Text("moon bit"))
///   assert_eq(
///     @template.Template::decode("?q={q}").expand(values),
///     "?q=moon%20bit",
///   )
/// }
/// ```
pub(open) trait Variables {
  fn get(Self, StringView) -> Value?
}

///|
/// A map of names to values is the obvious place to look.
pub impl Variables for Map[String, Value] with fn get(self, name) {
  self.get_from_string(name)
}

///|
/// Why a template cannot be read, or a value cannot be filled in.
#derive(Eq, Debug)
pub(all) suberror Refused {
  /// A `{` that is never closed, or a `}` that opens nothing, at this offset.
  Bracket(at~ : Int32)
  /// A character that may not stand in a template where this one does.
  Syntax(at~ : Int32, got~ : Char)
  /// A reserved operator: `=`, `,`, `!`, `@` or `|` (RFC 6570 §2.2).
  Operator(at~ : Int32, got~ : Char)
  /// A `:N` prefix that is not one to four digits from 1 to 9999.
  Length(at~ : Int32, limit~ : Int32, got~ : Int32)
  /// A `:N` prefix on a variable bound to a list or a map (RFC 6570 §2.4.1).
  Composite(name~ : String)
}

///|
pub extend Refused with Eq::{equal, not_equal}

///|
pub extend Refused with Debug::{to_repr}

///|
/// The eight operators of §2.2, and the empty one that is no operator at all.
#derive(Eq, Debug)
priv enum Operator {
  Simple
  Reserved
  Fragment
  Label
  Path
  Parameter
  Query
  Continuation
}

///|
/// One variable of an expression: its name and level-4 modifiers.
#derive(Eq, Debug)
priv struct Variable {
  name : String
  prefix : Int32?
  explode : Bool
}

///|
/// A literal, or an expression to fill in.
#derive(Eq, Debug)
priv enum Part {
  Literal(String)
  Expression(Operator, Array[Variable])
}

///|
/// A template (RFC 6570 §2), kept as the pieces it was read into.
#derive(Eq, Debug)
struct Template {
  parts : Array[Part]
}

///|
pub extend Template with Eq::{equal, not_equal}

///|
pub extend Template with Debug::{to_repr}

///|
/// Read a template (§2).
///
/// ```mbt check
/// test {
///   let template = @template.Template::decode("http://h{/list*}{?q,page}")
///   assert_eq(template.encode(), "http://h{/list*}{?q,page}")
/// }
/// ```
pub fn Template::decode(text : StringView) -> Template raise Refused {
  let input : Array[Char] = []
  for character in text {
    input.push(character)
  }
  let parts : Array[Part] = []
  let mut literal = StringBuilder()
  let mut i = 0
  let n = input.length()
  while i < n {
    let character = input[i]
    if character == '{' {
      if !literal.is_empty() {
        parts.push(Literal(literal.to_string()))
        literal = StringBuilder()
      }
      let (part, next) = expression(input, i)
      parts.push(part)
      i = next
    } else if character == '}' {
      raise Bracket(at=i)
    } else {
      guard literal_char(character) else { raise Syntax(at=i, got=character) }
      if character == '%' {
        guard i + 2 < n &&
          hex(input[i + 1].to_int()) &&
          hex(input[i + 2].to_int()) else {
          raise Syntax(at=i, got=character)
        }
        literal.write_char('%')
        literal.write_char(input[i + 1])
        literal.write_char(input[i + 2])
        i += 3
        continue
      }
      literal.write_char(character)
      i += 1
    }
  }
  if !literal.is_empty() {
    parts.push(Literal(literal.to_string()))
  }
  { parts, }
}

///|
fn expression(input : Array[Char], open : Int32) -> (Part, Int32) raise Refused {
  let n = input.length()
  let mut i = open + 1
  guard i < n else { raise Bracket(at=open) }
  let operator = match input[i] {
    '+' => Some(Reserved)
    '#' => Some(Fragment)
    '.' => Some(Label)
    '/' => Some(Path)
    ';' => Some(Parameter)
    '?' => Some(Query)
    '&' => Some(Continuation)
    '=' | ',' | '!' | '@' | '|' => raise Operator(at=i, got=input[i])
    _ => None
  }
  match operator {
    Some(_) => i += 1
    None => ()
  }
  let op = operator.unwrap_or(Simple)
  let variables : Array[Variable] = []
  while true {
    let (variable, next) = varspec(input, i)
    variables.push(variable)
    i = next
    guard i < n else { raise Bracket(at=open) }
    if input[i] == ',' {
      i += 1
      continue
    }
    guard input[i] == '}' else { raise Syntax(at=i, got=input[i]) }
    i += 1
    break
  }
  (Expression(op, variables), i)
}

///|
fn varspec(
  input : Array[Char],
  start : Int32,
) -> (Variable, Int32) raise Refused {
  let n = input.length()
  let mut i = start
  let name = StringBuilder()
  let mut after_dot = true
  while i < n {
    let character = input[i]
    if character == ':' ||
      character == '*' ||
      character == ',' ||
      character == '}' {
      break
    }
    if character == '.' {
      guard !after_dot else { raise Syntax(at=i, got=character) }
      name.write_char('.')
      after_dot = true
      i += 1
    } else if character == '_' || varchar(character) {
      name.write_char(character)
      after_dot = false
      i += 1
    } else if character == '%' {
      guard i + 2 < n &&
        hex(input[i + 1].to_int()) &&
        hex(input[i + 2].to_int()) else {
        raise Syntax(at=i, got=character)
      }
      name.write_char('%')
      name.write_char(input[i + 1])
      name.write_char(input[i + 2])
      after_dot = false
      i += 3
    } else {
      raise Syntax(at=i, got=character)
    }
  }
  guard !after_dot else {
    raise Syntax(at=i, got=if i < n { input[i] } else { '}' })
  }
  let mut prefix = None
  if i < n && input[i] == ':' {
    i += 1
    guard i < n && input[i] >= '1' && input[i] <= '9' else {
      raise Length(at=i, limit=9999, got=0)
    }
    let mut digits = 0
    let mut length = 0
    while i < n && input[i] >= '0' && input[i] <= '9' {
      length = length * 10 + (input[i].to_int() - 0x30)
      digits += 1
      i += 1
      guard digits <= 4 && length <= 9999 else {
        raise Length(at=i, limit=9999, got=length)
      }
    }
    prefix = Some(length)
  }
  let mut explode = false
  if i < n && input[i] == '*' {
    explode = true
    i += 1
    guard prefix is None else { raise Syntax(at=i, got='*') }
  }
  ({ name: name.to_string(), prefix, explode, }, i)
}

///|
fn literal_char(character : Char) -> Bool {
  let point = character.to_int()
  if point <= 0x20 {
    return false
  }
  if point < 0x7F {
    return match character {
      '"' | '<' | '>' | '\\' | '^' | '`' | '{' | '|' | '}' => false
      _ => true
    }
  }
  true
}

///|
fn varchar(character : Char) -> Bool {
  let point = character.to_int()
  (point >= 0x41 && point <= 0x5A) ||
  (point >= 0x61 && point <= 0x7A) ||
  (point >= 0x30 && point <= 0x39)
}

///|
fn hex(point : Int32) -> Bool {
  (point >= 0x30 && point <= 0x39) ||
  (point >= 0x41 && point <= 0x46) ||
  (point >= 0x61 && point <= 0x66)
}

///|
/// The template as it was written, the way §2 spells it.
pub fn Template::encode(self : Template) -> String {
  let out = StringBuilder()
  for part in self.parts {
    match part {
      Literal(text) => out.write_string(text)
      Expression(operator, variables) => {
        out.write_char('{')
        match operator_char(operator) {
          Some(character) => out.write_char(character)
          None => ()
        }
        for i, variable in variables {
          if i > 0 {
            out.write_char(',')
          }
          out.write_string(variable.name)
          match variable.prefix {
            Some(length) => {
              out.write_char(':')
              out.write_string(length.to_string())
            }
            None => ()
          }
          if variable.explode {
            out.write_char('*')
          }
        }
        out.write_char('}')
      }
    }
  }
  out.to_string()
}

///|
fn operator_char(operator : Operator) -> Char? {
  match operator {
    Simple => None
    Reserved => Some('+')
    Fragment => Some('#')
    Label => Some('.')
    Path => Some('/')
    Parameter => Some(';')
    Query => Some('?')
    Continuation => Some('&')
  }
}

///|
fn prefix_char(operator : Operator) -> Char? {
  match operator {
    Simple | Reserved => None
    Fragment => Some('#')
    Label => Some('.')
    Path => Some('/')
    Parameter => Some(';')
    Query => Some('?')
    Continuation => Some('&')
  }
}
