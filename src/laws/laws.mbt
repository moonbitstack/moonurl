///|
/// Clamp a TCP/UDP URL port number to `[0, 65535]`.
pub fn clamp_port_num(
  port : Int32,
) -> Int32 where {
  proof_ensure: r => valid_port_num(r),
} {
  if port < 0 {
    0
  } else if port > 65535 {
    65535
  } else {
    port
  }
}

///|
/// Compute the remaining URL path bytes from `pos` to `len`.
pub fn remaining_path_len(
  pos : Int32,
  len : Int32,
) -> Int32 where {
  proof_require: pos >= 0 && len >= 0 && pos <= len,
  proof_ensure: r => r >= 0 && pos + r == len,
} {
  len - pos
}

///|
/// Verify that a DNS host label length lies in `[1, 63]`.
pub fn valid_label_len(
  len : Int32,
) -> Bool where {
  proof_require: len >= 1 && len <= 63,
  proof_ensure: r => r,
} {
  len >= 1 && len <= 63
}
