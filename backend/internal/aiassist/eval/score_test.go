package eval

import (
	"testing"

	"github.com/romodevx/control-contable/backend/internal/aiassist/domain"
)

func TestCompareField(t *testing.T) {
	tests := []struct {
		name    string
		field   string
		want    any
		got     any
		correct bool
	}{
		{name: "normalized name", field: "issuer_name", want: "Proveedor Demo SA de CV", got: " proveedor   demo sa de cv ", correct: true},
		{name: "exact RFC", field: "issuer_rfc", want: "GOMA800101AB6", got: "goma800101ab6"},
		{name: "centavos exact", field: "total_cents", want: int64(12345), got: int64(12345), correct: true},
		{name: "different amount", field: "total_cents", want: int64(12345), got: int64(12346)},
		{name: "expected null", field: "cfdi_uuid", want: nil, got: nil, correct: true},
		{name: "null recall misses value", field: "cfdi_uuid", want: nil, got: "550e8400-e29b-41d4-a716-446655440000"},
	}
	for _, tt := range tests {
		t.Run(tt.name, func(t *testing.T) {
			if got := CompareField(tt.field, tt.want, tt.got); got != tt.correct {
				t.Fatalf("CompareField() = %v, want %v", got, tt.correct)
			}
		})
	}
}

func TestValuesDereferencesValidatedFields(t *testing.T) {
	name := "Proveedor Demo SA de CV"
	amount := int64(12345)
	values := Values(domain.Draft{IssuerName: domain.DraftString{Value: &name}, TotalCents: domain.DraftCents{Value: &amount}})
	if !CompareField("issuer_name", "PROVEEDOR DEMO SA DE CV", values["issuer_name"]) {
		t.Fatalf("issuer_name did not compare after extracting validated value: %#v", values["issuer_name"])
	}
	if !CompareField("total_cents", int64(12345), values["total_cents"]) {
		t.Fatalf("total_cents did not compare exactly: %#v", values["total_cents"])
	}
	if values["cfdi_uuid"] != nil {
		t.Fatalf("nil draft field = %#v, want nil", values["cfdi_uuid"])
	}
}

func TestAggregateAndCost(t *testing.T) {
	cases := []ScoredCase{
		{ID: "a", Kind: "clean", Fields: map[string]FieldResult{
			"issuer_rfc": {Expected: "GOMA800101AB6", Actual: "GOMA800101AB6", Correct: true},
			"cfdi_uuid":  {Expected: nil, Actual: "uuid", Correct: false},
		}},
		{ID: "b", Kind: "photo", Fields: map[string]FieldResult{
			"issuer_rfc": {Expected: "ABC010101AB1", Actual: nil, Correct: false},
			"cfdi_uuid":  {Expected: nil, Actual: nil, Correct: true},
		}},
	}
	got := Aggregate(cases)
	if got.Fields["issuer_rfc"].Accuracy() != 50 || got.Fields["cfdi_uuid"].NullRecall() != 50 {
		t.Fatalf("Aggregate() fields = %#v", got.Fields)
	}
	if sum := SumCostMicroUSD([]int64{3, 0, 4}); sum != 7 {
		t.Fatalf("SumCostMicroUSD() = %d, want 7", sum)
	}
	if got := domain.CostMicroUSD(domain.Usage{Model: "m", InputTokens: 1, OutputTokens: 1}, domain.PriceTable{"m": {Input: 1_000_000, Output: 2_000_000}}); got != 3 {
		t.Fatalf("domain cost = %d, want 3", got)
	}
}
