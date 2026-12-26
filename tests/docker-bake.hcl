target "default" {
  dockerfile-inline = "FROM scratch\nCOPY README.md /README.md"
  tags = ["ci-sample:production"]
}
