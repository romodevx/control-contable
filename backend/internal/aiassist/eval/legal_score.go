package eval

import "math"

// LegalMetricReport is the reproducible result for one legal eval metric.
type LegalMetricReport struct {
	Numerator   int     `json:"numerator"`
	Denominator int     `json:"denominator"`
	Rate        float64 `json:"rate"`
	WilsonLow   float64 `json:"wilson_low"`
	WilsonHigh  float64 `json:"wilson_high"`
	Threshold   float64 `json:"threshold"`
	LabelStatus string  `json:"label_status"`
	DryRun      bool    `json:"dry_run"`
	Gated       bool    `json:"gated"`
	Passed      bool    `json:"passed"`
}

// ScoreLegalMetric computes a point rate, 95% Wilson interval and acceptance gate.
func ScoreLegalMetric(numerator, denominator int, threshold float64, labelStatus string, dryRun bool) LegalMetricReport {
	low, high := WilsonInterval(numerator, denominator, 1.96)
	rate := 0.0
	if denominator > 0 {
		rate = float64(numerator) / float64(denominator)
	}
	gated := labelStatus == "accepted" && !dryRun
	return LegalMetricReport{
		Numerator: numerator, Denominator: denominator, Rate: rate,
		WilsonLow: low, WilsonHigh: high, Threshold: threshold,
		LabelStatus: labelStatus, DryRun: dryRun, Gated: gated,
		Passed: !gated || rate >= threshold,
	}
}

// RecallAtK is the fraction of expected keys present in the first k results.
func RecallAtK(expected, actual []string, k int) float64 {
	if len(expected) == 0 || k <= 0 {
		return 0
	}
	if k > len(actual) {
		k = len(actual)
	}
	wanted := make(map[string]struct{}, len(expected))
	for _, key := range expected {
		wanted[key] = struct{}{}
	}
	seen := make(map[string]struct{}, k)
	for _, key := range actual[:k] {
		if _, ok := wanted[key]; ok {
			seen[key] = struct{}{}
		}
	}
	return float64(len(seen)) / float64(len(wanted))
}

// TopKHit reports whether any expected value appears in the first k results.
func TopKHit(expected, actual []string, k int) bool {
	if k <= 0 {
		return false
	}
	if k > len(actual) {
		k = len(actual)
	}
	wanted := make(map[string]struct{}, len(expected))
	for _, value := range expected {
		wanted[value] = struct{}{}
	}
	for _, value := range actual[:k] {
		if _, ok := wanted[value]; ok {
			return true
		}
	}
	return false
}

// WilsonInterval returns the two-sided Wilson score interval for a binomial rate.
func WilsonInterval(successes, trials int, z float64) (float64, float64) {
	if trials <= 0 || successes < 0 || successes > trials || z <= 0 {
		return 0, 0
	}
	n := float64(trials)
	p := float64(successes) / n
	z2 := z * z
	denominator := 1 + z2/n
	center := (p + z2/(2*n)) / denominator
	margin := z * math.Sqrt((p*(1-p)+z2/(4*n))/n) / denominator
	return math.Max(0, center-margin), math.Min(1, center+margin)
}

// ThresholdMissed gates only accepted labels on non-dry-run evaluations.
func ThresholdMissed(score, threshold float64, labelStatus string, dryRun bool) bool {
	return !dryRun && labelStatus == "accepted" && score < threshold
}
