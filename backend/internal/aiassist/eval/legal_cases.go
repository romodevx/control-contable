package eval

import (
	"bufio"
	"encoding/json"
	"fmt"
	"io"
	"os"
	"strings"
)

// LegalCase is one synthetic, explicitly unverified legal evaluation example.
type LegalCase struct {
	ID          string                     `json:"id"`
	LabelStatus string                     `json:"label_status"`
	LabelledBy  string                     `json:"labelled_by"`
	Fields      map[string]json.RawMessage `json:"-"`
	Raw         map[string]json.RawMessage `json:"-"`
}

// LoadLegalCases reads and validates JSONL legal evaluation data.
func LoadLegalCases(path string) ([]LegalCase, error) {
	file, err := os.Open(path) // #nosec G304 -- caller explicitly selects a local eval fixture path.
	if err != nil {
		return nil, fmt.Errorf("open legal cases: %w", err)
	}
	defer file.Close()
	return DecodeLegalCases(file)
}

// DecodeLegalCases reads JSONL from a stream. Each row must include draft status
// and an empty label owner until a CPA accepts the labels.
func DecodeLegalCases(reader io.Reader) ([]LegalCase, error) {
	scanner := bufio.NewScanner(reader)
	scanner.Buffer(make([]byte, 4096), 1<<20)
	var cases []LegalCase
	seen := make(map[string]struct{})
	for line := 1; scanner.Scan(); line++ {
		var row map[string]json.RawMessage
		if err := json.Unmarshal(scanner.Bytes(), &row); err != nil {
			return nil, fmt.Errorf("decode legal case line %d: %w", line, err)
		}
		var current LegalCase
		if err := json.Unmarshal(scanner.Bytes(), &current); err != nil {
			return nil, fmt.Errorf("decode legal case line %d: %w", line, err)
		}
		if strings.TrimSpace(current.ID) == "" || current.LabelStatus != "draft" || current.LabelledBy != "" {
			return nil, fmt.Errorf("invalid legal case metadata at line %d", line)
		}
		if _, duplicate := seen[current.ID]; duplicate {
			return nil, fmt.Errorf("duplicate legal case id %q", current.ID)
		}
		seen[current.ID] = struct{}{}
		current.Raw = row
		cases = append(cases, current)
	}
	if err := scanner.Err(); err != nil {
		return nil, fmt.Errorf("read legal cases: %w", err)
	}
	if len(cases) == 0 {
		return nil, fmt.Errorf("legal case set is empty")
	}
	return cases, nil
}
