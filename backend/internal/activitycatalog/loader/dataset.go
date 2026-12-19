// Package loader validates synthetic or operator-reviewed activity catalog datasets.
package loader

import (
	"crypto/sha256"
	"encoding/hex"
	"encoding/json"
	"errors"
	"fmt"
	"math"
	"net/url"
	"regexp"
	"sort"
	"strings"
	"time"
)

var (
	versionPattern      = regexp.MustCompile(`^[0-9]{4}\.[0-9]+$`)
	codePattern         = regexp.MustCompile(`^[0-9]{6,8}$`)
	digestPattern       = regexp.MustCompile(`^[0-9a-f]{64}$`)
	categoryPattern     = regexp.MustCompile(`^[a-z][a-z0-9_]{0,39}$`)
	cpaReferencePattern = regexp.MustCompile(`^[A-Za-z0-9][A-Za-z0-9._/-]{0,79}$`)
	allowedHosts        = map[string]struct{}{"sat.gob.mx": {}, "www.sat.gob.mx": {}, "omawww.sat.gob.mx": {}, "dof.gob.mx": {}, "www.dof.gob.mx": {}}
)

// ValidateCPAReference checks the bounded printable identifier recorded at approval.
func ValidateCPAReference(reference string) error {
	if !cpaReferencePattern.MatchString(strings.TrimSpace(reference)) {
		return errors.New("invalid CPA approval reference")
	}
	return nil
}

// Manifest pins the catalog version and exact official source snapshot.
type Manifest struct {
	Version           string `json:"version"`
	SourceDescription string `json:"source_description"`
	OfficialURL       string `json:"official_url"`
	SourceSHA256      string `json:"source_sha256"`
	RetrievedAt       string `json:"retrieved_at"`
}

// Activity is one Anexo 6 catalog line.
type Activity struct {
	Code         string `json:"code"`
	GroupName    string `json:"group"`
	SubgroupName string `json:"subgroup"`
	Description  string `json:"description"`
	Includes     string `json:"includes"`
}

// Hint links an activity group to a suggested expense category.
type Hint struct {
	GroupName    string  `json:"group"`
	CategoryCode string  `json:"category_code"`
	Confidence   float64 `json:"confidence"`
	Reviewed     bool    `json:"reviewed"`
}

// Dataset is the validated manifest, source snapshot, activities and hints.
type Dataset struct {
	Manifest   Manifest
	Activities []Activity
	Hints      []Hint
	Source     []byte `json:"-"`
}

// Diff summarizes changes against the currently active catalog.
type Diff struct {
	Added, Removed, Changed                []string
	HintsAdded, HintsRemoved, HintsChanged []string
}

// ValidateDataset checks provenance, stable order, codes, groups and hints.
func ValidateDataset(d Dataset) error {
	if !versionPattern.MatchString(d.Manifest.Version) {
		return errors.New("invalid catalog version")
	}
	if strings.TrimSpace(d.Manifest.SourceDescription) == "" {
		return errors.New("source description is required")
	}
	u, err := url.Parse(d.Manifest.OfficialURL)
	if err != nil || u.Scheme != "https" || u.User != nil || u.Port() != "" {
		return errors.New("official_url must be an allow-listed HTTPS URL")
	}
	if _, ok := allowedHosts[strings.ToLower(u.Hostname())]; !ok {
		return errors.New("official_url host is not allow-listed")
	}
	if !digestPattern.MatchString(d.Manifest.SourceSHA256) {
		return errors.New("source_sha256 must be 64 lowercase hexadecimal characters")
	}
	if len(d.Source) == 0 {
		return errors.New("source.snapshot is required")
	}
	sourceHash := sha256.Sum256(d.Source)
	if hex.EncodeToString(sourceHash[:]) != d.Manifest.SourceSHA256 {
		return errors.New("source snapshot sha256 does not match manifest")
	}
	if _, err := time.Parse("2006-01-02", d.Manifest.RetrievedAt); err != nil {
		return fmt.Errorf("retrieved_at must be YYYY-MM-DD: %w", err)
	}
	if len(d.Activities) == 0 {
		return errors.New("catalog has no activities")
	}
	groups := make(map[string]struct{}, len(d.Activities))
	codes := make(map[string]struct{}, len(d.Activities))
	for i, a := range d.Activities {
		if i > 0 && d.Activities[i-1].Code >= a.Code {
			return errors.New("activities must be sorted by unique code")
		}
		if !codePattern.MatchString(a.Code) {
			return fmt.Errorf("activity %d has malformed code", i+1)
		}
		if _, ok := codes[a.Code]; ok {
			return fmt.Errorf("duplicate activity code %s", a.Code)
		}
		codes[a.Code] = struct{}{}
		if strings.TrimSpace(a.GroupName) == "" || strings.TrimSpace(a.SubgroupName) == "" || strings.TrimSpace(a.Description) == "" {
			return fmt.Errorf("activity %s has empty required text", a.Code)
		}
		groups[a.GroupName] = struct{}{}
	}
	seenHints := map[string]struct{}{}
	for i, h := range d.Hints {
		if i > 0 {
			previous := d.Hints[i-1]
			if previous.GroupName > h.GroupName || (previous.GroupName == h.GroupName && previous.CategoryCode >= h.CategoryCode) {
				return errors.New("hints must be sorted by unique group and category")
			}
		}
		if _, ok := groups[h.GroupName]; !ok {
			return fmt.Errorf("hint references unknown group %q", h.GroupName)
		}
		if !categoryPattern.MatchString(h.CategoryCode) {
			return fmt.Errorf("hint references invalid category %q", h.CategoryCode)
		}
		if h.Confidence < 0 || h.Confidence > 1 {
			return errors.New("hint confidence must be between zero and one")
		}
		if math.Abs(h.Confidence*1000-math.Round(h.Confidence*1000)) > 1e-9 {
			return errors.New("hint confidence supports at most three decimal places")
		}
		key := h.GroupName + "\x00" + h.CategoryCode
		if _, ok := seenHints[key]; ok {
			return fmt.Errorf("duplicate activity hint for %q and %q", h.GroupName, h.CategoryCode)
		}
		seenHints[key] = struct{}{}
	}
	return nil
}

// ContentDigest hashes a stable JSON representation independent of input row ordering.
func ContentDigest(d Dataset) (string, error) {
	copyData := d
	copyData.Activities = append([]Activity(nil), d.Activities...)
	copyData.Hints = append([]Hint(nil), d.Hints...)
	sort.Slice(copyData.Activities, func(i, j int) bool { return copyData.Activities[i].Code < copyData.Activities[j].Code })
	sort.Slice(copyData.Hints, func(i, j int) bool {
		if copyData.Hints[i].GroupName == copyData.Hints[j].GroupName {
			return copyData.Hints[i].CategoryCode < copyData.Hints[j].CategoryCode
		}
		return copyData.Hints[i].GroupName < copyData.Hints[j].GroupName
	})
	b, err := json.Marshal(copyData)
	if err != nil {
		return "", err
	}
	h := sha256.Sum256(b)
	return hex.EncodeToString(h[:]), nil
}
