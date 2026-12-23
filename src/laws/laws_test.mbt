///|
test "moonurl formal laws" {
  assert_eq(@laws.clamp_port_num(-1), 0)
  assert_eq(@laws.clamp_port_num(70000), 65535)
  assert_eq(@laws.clamp_port_num(443), 443)
  assert_eq(@laws.remaining_path_len(4, 32), 28)
  assert_true(@laws.valid_label_len(12))
}
