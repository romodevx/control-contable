// Package main regenerates deterministic synthetic evaluation fixtures.
package main

import (
	"flag"
	"fmt"
	"os"

	"github.com/romodevx/control-contable/backend/internal/aiassist/eval/gen"
)

func main() {
	seed := flag.Int64("seed", 23023, "deterministic generator seed")
	dir := flag.String("dir", "internal/aiassist/eval/testdata", "fixture output directory")
	flag.Parse()
	if flag.NArg() != 0 {
		fmt.Fprintln(os.Stderr, "unexpected positional arguments")
		os.Exit(2)
	}
	if err := gen.Write(*dir, *seed); err != nil {
		fmt.Fprintln(os.Stderr, "generate fixtures:", err)
		os.Exit(1)
	}
}
