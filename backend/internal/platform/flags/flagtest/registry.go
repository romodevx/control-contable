package flagtest

import "slices"

// moduleKeys is the flag registry the migrations seed, sorted by key:
// M1–M10, module_annual (MODULE-annual §6, ANN-22), the client-only
// module_redesign_cobalto (PLAN-redesign-cobalto §3) and the launch-gated LG
// flags module_activity and module_legalgrounding, which are in no preset
// until the LG launch gate passes (PLAN-ai-legal-grounding LG-4.4). It is the
// one list the flag suites compare the database against; a new module's flag
// migration adds its key here and every count follows from len.
var moduleKeys = []string{
	"module_activity", "module_aiassist", "module_annual", "module_auth", "module_dashboard", "module_expenses", "module_history", "module_incomes", "module_legalgrounding",
	"module_redesign_cobalto", "module_reminders", "module_subscriptions", "module_tax_engine", "module_taxpayers",
}

// demoFullKeys is the MODULES.md demo_full preset, sorted by key: every
// product module. module_redesign_cobalto is a client look, not a product
// module, so it stays out (PLAN-redesign-cobalto §3, RD-11.3), and the
// launch-gated LG flags join no preset before LG-4.4.
var demoFullKeys = []string{
	"module_aiassist", "module_annual", "module_auth", "module_dashboard", "module_expenses", "module_history", "module_incomes",
	"module_reminders", "module_subscriptions", "module_tax_engine", "module_taxpayers",
}

// demoCoreKeys is the MODULES.md demo_core preset, sorted by key; the
// Cobalto redesign joined it in RD-11.3.
var demoCoreKeys = []string{
	"module_aiassist", "module_auth", "module_dashboard", "module_expenses", "module_incomes", "module_redesign_cobalto",
	"module_tax_engine", "module_taxpayers",
}

// demoMonetizationKeys is demo_core + module_subscriptions, sorted by key.
var demoMonetizationKeys = []string{
	"module_aiassist", "module_auth", "module_dashboard", "module_expenses", "module_incomes", "module_redesign_cobalto",
	"module_subscriptions", "module_tax_engine", "module_taxpayers",
}

// ModuleKeys returns a copy of every registered module flag key, sorted.
func ModuleKeys() []string { return slices.Clone(moduleKeys) }

// DemoFullKeys returns a copy of the demo_full preset's keys, sorted.
func DemoFullKeys() []string { return slices.Clone(demoFullKeys) }

// DemoCoreKeys returns a copy of the demo_core preset's keys, sorted.
func DemoCoreKeys() []string { return slices.Clone(demoCoreKeys) }

// DemoMonetizationKeys returns a copy of the demo_monetization preset's keys, sorted.
func DemoMonetizationKeys() []string { return slices.Clone(demoMonetizationKeys) }
