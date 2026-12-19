package domain

import "testing"

func TestCostMicroUSD(t *testing.T) {
	prices := PriceTable{"model": {Input: 100_000, Output: 500_000, CacheRead: 10_000, CacheWrite: 125_000}}
	tests := []struct {
		name  string
		usage Usage
		want  int64
	}{
		{name: "mixed tokens rounded up", usage: Usage{Model: "model", InputTokens: 1, OutputTokens: 1, CacheReadTokens: 1, CacheCreationTokens: 1}, want: 1},
		{name: "million tokens exact", usage: Usage{Model: "model", InputTokens: 1_000_000}, want: 100_000},
		{name: "unknown model is zero", usage: Usage{Model: "unknown", InputTokens: 1_000_000}, want: 0},
	}
	for _, tt := range tests {
		t.Run(tt.name, func(t *testing.T) {
			if got := CostMicroUSD(tt.usage, prices); got != tt.want {
				t.Fatalf("CostMicroUSD() = %d, want %d", got, tt.want)
			}
		})
	}
}

func TestCostReservationMicroUSD(t *testing.T) {
	prices := PriceTable{
		"cache-write-higher": {Input: 100_000, Output: 500_000, CacheWrite: 125_000},
		"input-higher":       {Input: 150_000, Output: 500_000, CacheWrite: 125_000},
	}
	tests := []struct {
		name  string
		model string
		want  int64
	}{
		{name: "reserves cache-write-priced input and max output", model: "cache-write-higher", want: 13_012},
		{name: "reserves regular input and max output", model: "input-higher", want: 15_512},
		{name: "unknown model has no estimate", model: "unknown"},
	}
	for _, tt := range tests {
		t.Run(tt.name, func(t *testing.T) {
			if got := CostReservationMicroUSD(tt.model, prices, 100_000, 1_024); got != tt.want {
				t.Fatalf("CostReservationMicroUSD() = %d, want %d", got, tt.want)
			}
		})
	}
}
