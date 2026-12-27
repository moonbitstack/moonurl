///|
test "laws smoke" {
  assert_eq(@laws.clamp_port_num(-1), 0)
  assert_eq(@laws.clamp_port_num(80), 80)
  assert_eq(@laws.clamp_port_num(70000), 65535)
  assert_eq(@laws.remaining_path_len(2, 10), 8)
  assert_true(@laws.valid_label_len(63))
  assert_eq(@laws.percent_max_len(10), 30)
  assert_eq(@laws.pop_dot_depth(0), 0)
  assert_eq(@laws.pop_dot_depth(3), 2)
  assert_eq(@laws.clamp_punycode_bias(-5), 0)
  assert_eq(@laws.clamp_punycode_bias(100), 72)
  assert_eq(@laws.consume_pair_budget(5), 4)
}
