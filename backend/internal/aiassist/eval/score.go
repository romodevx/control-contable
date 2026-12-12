// Package eval contains pure scoring and fixture metadata helpers for AI extraction evaluations.
package eval

import (
	"fmt"
	"math"
	"sort"
	"strings"
	"unicode"

	"github.com/romodevx/control-contable/backend/internal/aiassist/domain"
)

// Fields are the extraction fields scored by the harness.
var Fields = []string{"issued_on", "issuer_rfc", "issuer_name", "receiver_rfc", "receiver_name", "cfdi_uuid", "payment_method", "subtotal_cents", "iva_cents", "isr_withheld_cents", "iva_withheld_cents", "total_cents"}

// FieldResult records one expected and observed value.
type FieldResult struct {
	Expected any
	Actual   any
	Correct  bool
}

// ScoredCase contains the score and cost metadata for one document.
type ScoredCase struct {
	ID            string
	Kind          string
	Fields        map[string]FieldResult
	CostMicroUSD  int64
	LatencyMillis int64
	Escalated     bool
}

// FieldStats summarizes accuracy and recall for expected nulls.
type FieldStats struct{ Correct, Total, NullCorrect, NullTotal int }

// Accuracy is the percentage of all examples extracted exactly under field rules.
func (s FieldStats) Accuracy() float64 { return Rate(s.Correct, s.Total) }

// NullRecall is the percentage of expected absent values left absent.
func (s FieldStats) NullRecall() float64 { return Rate(s.NullCorrect, s.NullTotal) }

// Summary is the aggregate result for a set of documents.
type Summary struct {
	Fields               map[string]FieldStats
	CostMicroUSD         int64
	Escalated, Documents int
	Latencies            []int64
}

// CompareField applies normalized case-insensitive whitespace comparison only to names.
func CompareField(field string, expected, actual any) bool {
	if expected == nil || actual == nil {
		return expected == nil && actual == nil
	}
	if field == "issuer_name" || field == "receiver_name" {
		return normalizeName(expected) == normalizeName(actual)
	}
	return equalScalar(expected, actual)
}

func equalScalar(a, b any) bool { return fmt.Sprint(a) == fmt.Sprint(b) }
func normalizeName(v any) string {
	var out strings.Builder
	space := false
	for _, r := range strings.ToLower(strings.TrimSpace(fmt.Sprint(v))) {
		if unicode.IsSpace(r) {
			space = out.Len() > 0
			continue
		}
		if space {
			out.WriteByte(' ')
			space = false
		}
		out.WriteRune(r)
	}
	return out.String()
}

// Values extracts nullable comparable values from a validated draft.
func Values(d domain.Draft) map[string]any {
	return map[string]any{
		"issued_on": dereference(d.IssuedOn.Value), "issuer_rfc": dereference(d.IssuerRFC.Value), "issuer_name": dereference(d.IssuerName.Value),
		"receiver_rfc": dereference(d.ReceiverRFC.Value), "receiver_name": dereference(d.ReceiverName.Value), "cfdi_uuid": dereference(d.CFDIUUID.Value),
		"payment_method": dereference(d.PaymentMethod.Value), "subtotal_cents": dereference(d.SubtotalCents.Value), "iva_cents": dereference(d.IVACents.Value),
		"isr_withheld_cents": dereference(d.ISRWithheldCents.Value), "iva_withheld_cents": dereference(d.IVAWithheldCents.Value), "total_cents": dereference(d.TotalCents.Value),
	}
}

func dereference[T any](value *T) any {
	if value == nil {
		return nil
	}
	return *value
}

// Aggregate computes per-field rates and totals. Accuracy includes every expected field;
// null recall is measured only over values expected to be absent.
func Aggregate(cases []ScoredCase) Summary {
	s := Summary{Fields: make(map[string]FieldStats), Documents: len(cases)}
	costs := make([]int64, 0, len(cases))
	for _, c := range cases {
		costs = append(costs, c.CostMicroUSD)
		if c.Escalated {
			s.Escalated++
		}
		s.Latencies = append(s.Latencies, c.LatencyMillis)
		for field, result := range c.Fields {
			stats := s.Fields[field]
			stats.Total++
			if result.Correct {
				stats.Correct++
			}
			if result.Expected == nil {
				stats.NullTotal++
				if result.Actual == nil {
					stats.NullCorrect++
				}
			}
			s.Fields[field] = stats
		}
	}
	s.CostMicroUSD = SumCostMicroUSD(costs)
	sort.Slice(s.Latencies, func(i, j int) bool { return s.Latencies[i] < s.Latencies[j] })
	return s
}

// SumCostMicroUSD sums independently rounded per-call micro-USD amounts.
func SumCostMicroUSD(costs []int64) int64 {
	var total int64
	for _, cost := range costs {
		total += cost
	}
	return total
}

// Rate returns a percentage rounded to one decimal place, or zero for an empty denominator.
func Rate(numerator, denominator int) float64 {
	if denominator == 0 {
		return 0
	}
	return math.Round(float64(numerator)*1000/float64(denominator)) / 10
}

// Percentile returns the nearest-rank percentile from sorted or unsorted values.
func Percentile(values []int64, percentile int) int64 {
	if len(values) == 0 {
		return 0
	}
	copyValues := append([]int64(nil), values...)
	sort.Slice(copyValues, func(i, j int) bool { return copyValues[i] < copyValues[j] })
	if percentile < 1 {
		percentile = 1
	}
	if percentile > 100 {
		percentile = 100
	}
	index := (percentile*len(copyValues)+99)/100 - 1
	return copyValues[index]
}
