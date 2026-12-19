// Package filesystem reads operator-reviewed legal corpus dataset files.
package filesystem

import (
	"bufio"
	"bytes"
	"encoding/json"
	"fmt"
	"io"
	"os"
	"path/filepath"

	"github.com/romodevx/control-contable/backend/internal/legalcorpus/ingest"
	"github.com/romodevx/control-contable/backend/internal/legalcorpus/loader"
	"github.com/romodevx/control-contable/backend/internal/legalcorpus/refs"
)

const (
	initialScannerBuffer = 64 << 10
	maxJSONLLineSize     = 8 << 20
)

// ReadDataset reads manifest.json, each source snapshot and each document's JSONL.
func ReadDataset(dir string) (loader.Dataset, error) {
	var data loader.Dataset
	manifestBytes, err := os.ReadFile(filepath.Join(dir, "manifest.json")) //nolint:gosec // fixed name in operator-selected directory
	if err != nil {
		return data, fmt.Errorf("read corpus manifest: %w", err)
	}
	if err := decodeStrict(manifestBytes, &data.Manifest); err != nil {
		return data, fmt.Errorf("decode corpus manifest: %w", err)
	}
	seed, err := refs.ReadSeed()
	if err != nil {
		return loader.Dataset{}, err
	}
	data.RuleRefs = seed.Entries
	data.Sources = make(map[string][]byte, len(data.Manifest.Documents))
	for _, doc := range data.Manifest.Documents {
		if err := loader.ValidateDocumentCode(doc.Code); err != nil {
			return loader.Dataset{}, err
		}
		sourcePath := filepath.Join(dir, doc.Code+".source")
		source, err := os.ReadFile(sourcePath) //nolint:gosec // code is restricted to safe filename characters
		if err != nil {
			return loader.Dataset{}, fmt.Errorf("read source snapshot for %s: %w", doc.Code, err)
		}
		data.Sources[doc.Code] = source
		passagesPath := filepath.Join(dir, doc.Code+".jsonl")
		file, err := os.Open(passagesPath) //nolint:gosec // code is restricted to safe filename characters
		if err != nil {
			return loader.Dataset{}, fmt.Errorf("open passages for %s: %w", doc.Code, err)
		}
		if err := readPassages(file, doc.Code, &data); err != nil {
			closeErr := file.Close()
			if closeErr != nil {
				return loader.Dataset{}, fmt.Errorf("%w; close passages file: %w", err, closeErr)
			}
			return loader.Dataset{}, err
		}
		if err := file.Close(); err != nil {
			return loader.Dataset{}, fmt.Errorf("close passages for %s: %w", doc.Code, err)
		}
	}
	if err := loader.ValidateDataset(data); err != nil {
		return loader.Dataset{}, fmt.Errorf("validate corpus dataset: %w", err)
	}
	return data, nil
}

func readPassages(reader io.Reader, documentCode string, data *loader.Dataset) error {
	scanner := bufio.NewScanner(reader)
	scanner.Buffer(make([]byte, initialScannerBuffer), maxJSONLLineSize)
	for line := 1; scanner.Scan(); line++ {
		var passage ingest.Passage
		if err := decodeStrict(scanner.Bytes(), &passage); err != nil {
			return fmt.Errorf("decode %s.jsonl:%d: %w", documentCode, line, err)
		}
		data.Passages = append(data.Passages, loader.Passage{DocumentCode: documentCode, Passage: passage})
	}
	if err := scanner.Err(); err != nil {
		return fmt.Errorf("read passages for %s: %w", documentCode, err)
	}
	return nil
}

func decodeStrict(data []byte, dst any) error {
	decoder := json.NewDecoder(bytes.NewReader(data))
	decoder.DisallowUnknownFields()
	if err := decoder.Decode(dst); err != nil {
		return err
	}
	if err := decoder.Decode(new(any)); err != io.EOF {
		if err == nil {
			return fmt.Errorf("unexpected trailing JSON value")
		}
		return err
	}
	return nil
}
