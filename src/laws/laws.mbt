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

///|
/// Worst-case percent-encoded output length never exceeds `3 * n`.
pub fn percent_max_len(
  n : Int32,
) -> Int32 where {
  proof_require: n >= 0 && n <= 100000000,
  proof_ensure: r => r >= n && r == n * 3 && r >= 0,
} {
  n * 3
}

///|
/// Popping a dot-segment (`..`) from a segment stack keeps depth non-negative.
pub fn pop_dot_depth(
  depth : Int32,
) -> Int32 where {
  proof_require: depth >= 0,
  proof_ensure: r => r >= 0 && r <= depth,
} {
  if depth > 0 {
    depth - 1
  } else {
    0
  }
}

///|
/// Punycode bias adaptation step stays strictly bounded in `[0, 72]`.
pub fn clamp_punycode_bias(
  bias : Int32,
) -> Int32 where {
  proof_ensure: r => valid_bias(r),
} {
  if bias < 0 {
    0
  } else if bias > 72 {
    72
  } else {
    bias
  }
}

///|
/// Remaining query pair budget decrements monotonically and stays non-negative.
pub fn consume_pair_budget(
  budget : Int32,
) -> Int32 where {
  proof_require: budget > 0,
  proof_ensure: r => r >= 0 && r < budget,
} {
  budget - 1
}
