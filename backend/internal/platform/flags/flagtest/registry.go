package flagtest

import "slices"

// moduleKeys is the complete flag registry seeded by migrations, sorted by
// key. Launch-gated LG flags are registered here but intentionally omitted
// from every preset; the flag suites compare this list against the database.
var moduleKeys = []string{
	"module_activity", "module_aiassist", "module_annual", "module_auth", "module_dashboard", "module_expenses", "module_history", "module_incomes", "module_legalgrounding",
	"module_reminders", "module_subscriptions", "module_tax_engine", "module_taxpayers",
}

// demoFullKeys is the MODULES.md demo_full preset, sorted by key: every
// product module. module_activity and module_legalgrounding are in no preset
// until the LG launch gate passes (PLAN-ai-legal-grounding LG-4.4).
var demoFullKeys = []string{
	"module_aiassist", "module_annual", "module_auth", "module_dashboard", "module_expenses", "module_history", "module_incomes",
	"module_reminders", "module_subscriptions", "module_tax_engine", "module_taxpayers",
}

// demoCoreKeys is the MODULES.md demo_core preset, sorted by key.
var demoCoreKeys = []string{
	"module_aiassist", "module_auth", "module_dashboard", "module_expenses", "module_incomes", "module_tax_engine", "module_taxpayers",
}

// demoMonetizationKeys is demo_core + module_subscriptions, sorted by key.
var demoMonetizationKeys = []string{
	"module_aiassist", "module_auth", "module_dashboard", "module_expenses", "module_incomes", "module_subscriptions",
	"module_tax_engine", "module_taxpayers",
}

// ModuleKeys returns a copy of every registered module flag key, sorted.
func ModuleKeys() []string { return slices.Clone(moduleKeys) }

// DemoFullKeys returns a copy of the demo_full preset's keys, sorted.
func DemoFullKeys() []string { return slices.Clone(demoFullKeys) }

// DemoCoreKeys returns a copy of the demo_core preset's keys, sorted.
func DemoCoreKeys() []string { return slices.Clone(demoCoreKeys) }

// DemoMonetizationKeys returns a copy of the demo_monetization preset's keys, sorted.
func DemoMonetizationKeys() []string { return slices.Clone(demoMonetizationKeys) }
