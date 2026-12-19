package eval

import (
	"strings"
	"testing"
)

func TestDecodeLegalCasesLabelProvenance(t *testing.T) {
	tests := []struct {
		name    string
		row     string
		wantErr bool
	}{
		{"draft without owners loads", `{"id":"a","label_status":"draft","labelled_by":""}`, false},
		{"draft with missing owner fields loads", `{"id":"a","label_status":"draft"}`, false},
		{"accepted with a labeller loads", `{"id":"a","label_status":"accepted","labelled_by":"cpa-1"}`, false},
		{"accepted with a second-CPA adjudicator loads", `{"id":"a","label_status":"accepted","labelled_by":"cpa-1","adjudicated_by":"cpa-2"}`, false},
		{"accepted without a labeller is rejected", `{"id":"a","label_status":"accepted","labelled_by":""}`, true},
		{"accepted with a blank labeller is rejected", `{"id":"a","label_status":"accepted","labelled_by":"   "}`, true},
		{"accepted adjudicated by its own labeller is rejected", `{"id":"a","label_status":"accepted","labelled_by":"cpa-1","adjudicated_by":"cpa-1"}`, true},
		{"draft with a labeller is rejected", `{"id":"a","label_status":"draft","labelled_by":"cpa-1"}`, true},
		{"draft with an adjudicator is rejected", `{"id":"a","label_status":"draft","adjudicated_by":"cpa-2"}`, true},
		{"unknown status is rejected", `{"id":"a","label_status":"reviewed","labelled_by":"cpa-1"}`, true},
		{"missing id is rejected", `{"label_status":"accepted","labelled_by":"cpa-1"}`, true},
	}
	for _, tt := range tests {
		t.Run(tt.name, func(t *testing.T) {
			cases, err := DecodeLegalCases(strings.NewReader(tt.row + "\n"))
			if (err != nil) != tt.wantErr {
				t.Fatalf("DecodeLegalCases error = %v, want error %v", err, tt.wantErr)
			}
			if err == nil && (len(cases) != 1 || cases[0].Raw == nil) {
				t.Fatalf("cases = %+v", cases)
			}
		})
	}
}
