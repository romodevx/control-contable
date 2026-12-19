// Package filesystem reads deterministic JSONL catalog input directories.
package filesystem

import (
	"bufio"
	"bytes"
	"encoding/json"
	"fmt"
	"io"
	"os"
	"path/filepath"

	"github.com/romodevx/control-contable/backend/internal/activitycatalog/loader"
)

const maxJSONLLineSize = 1 << 20

// ReadDataset reads and validates manifest.json, source.snapshot and catalog JSONL files.
func ReadDataset(dir string) (loader.Dataset, error) {
	var d loader.Dataset
	b, err := os.ReadFile(filepath.Join(dir, "manifest.json")) //nolint:gosec // fixed filename in operator-selected directory
	if err != nil {
		return d, fmt.Errorf("read activity manifest: %w", err)
	}
	if err := decodeStrict(b, &d.Manifest); err != nil {
		return d, fmt.Errorf("decode activity manifest: %w", err)
	}
	d.Source, err = os.ReadFile(filepath.Join(dir, "source.snapshot")) //nolint:gosec // fixed filename in operator-selected directory
	if err != nil {
		return d, fmt.Errorf("read source snapshot: %w", err)
	}
	if d.Activities, err = readJSONL[loader.Activity](filepath.Join(dir, "activities.jsonl")); err != nil {
		return d, fmt.Errorf("read activities: %w", err)
	}
	if d.Hints, err = readJSONL[loader.Hint](filepath.Join(dir, "hints.jsonl")); err != nil {
		return d, fmt.Errorf("read hints: %w", err)
	}
	if err := loader.ValidateDataset(d); err != nil {
		return d, fmt.Errorf("validate activity dataset: %w", err)
	}
	return d, nil
}

func readJSONL[T any](path string) ([]T, error) {
	f, err := os.Open(path) //nolint:gosec // fixed filename in operator-selected directory
	if err != nil {
		return nil, err
	}
	defer f.Close()
	var values []T
	s := bufio.NewScanner(f)
	s.Buffer(make([]byte, 64<<10), maxJSONLLineSize)
	for line := 1; s.Scan(); line++ {
		var value T
		if err := decodeStrict(s.Bytes(), &value); err != nil {
			return nil, fmt.Errorf("line %d: %w", line, err)
		}
		values = append(values, value)
	}
	if err := s.Err(); err != nil {
		return nil, err
	}
	return values, nil
}

func decodeStrict(data []byte, dst any) error {
	d := json.NewDecoder(bytes.NewReader(data))
	d.DisallowUnknownFields()
	if err := d.Decode(dst); err != nil {
		return err
	}
	if err := d.Decode(new(any)); err != io.EOF {
		if err == nil {
			return fmt.Errorf("unexpected trailing JSON")
		}
		return err
	}
	return nil
}
