package flagtest_test

import (
	"slices"
	"testing"

	"github.com/stretchr/testify/assert"

	"github.com/romodevx/control-contable/backend/internal/platform/flags"
	"github.com/romodevx/control-contable/backend/internal/platform/flags/flagtest"
)

func TestModuleKeys_isASortedSetOfValidKeys(t *testing.T) {
	keys := flagtest.ModuleKeys()

	assert.NotEmpty(t, keys)
	assert.True(t, slices.IsSorted(keys), "ordered by key, as the stores list them")
	assert.Len(t, slices.Compact(slices.Clone(keys)), len(keys), "no duplicates")
	for _, k := range keys {
		assert.True(t, flags.ValidKey(k), k)
	}
}

func TestModuleKeys_registersLegalGroundingAndActivitySeparately(t *testing.T) {
	keys := flagtest.ModuleKeys()
	assert.Contains(t, keys, "module_activity")
	assert.Contains(t, keys, "module_legalgrounding")
	assert.NotContains(t, flagtest.DemoCoreKeys(), "module_activity")
	assert.NotContains(t, flagtest.DemoCoreKeys(), "module_legalgrounding")
	assert.NotContains(t, flagtest.DemoMonetizationKeys(), "module_activity")
	assert.NotContains(t, flagtest.DemoMonetizationKeys(), "module_legalgrounding")
}

// Every module the prerequisite graph names is a registered flag: a module
// declared in code but missing from the registry fails here, not in a count.
func TestModuleKeys_holdsEveryModuleOfThePrerequisiteGraph(t *testing.T) {
	keys := flagtest.ModuleKeys()
	for module, prereqs := range flags.Prerequisites() {
		assert.Contains(t, keys, module)
		assert.Subset(t, keys, prereqs, module)
	}
}

func TestPresetKeys_areSortedProperSubsetsOfTheRegistry(t *testing.T) {
	keys := flagtest.ModuleKeys()
	for name, preset := range map[string][]string{
		"demo_core":         flagtest.DemoCoreKeys(),
		"demo_monetization": flagtest.DemoMonetizationKeys(),
		"demo_full":         flagtest.DemoFullKeys(),
	} {
		assert.True(t, slices.IsSorted(preset), name)
		assert.Subset(t, keys, preset, name)
		assert.Less(t, len(preset), len(keys), "%s does not hold every flag", name)
	}
	assert.Subset(t, flagtest.DemoMonetizationKeys(), flagtest.DemoCoreKeys(),
		"demo_monetization is demo_core + subscriptions")
}

// MODULE-reminders §3, OQ-R8 (M9-11): module_reminders is registered and
// only demo_full (every product module) holds it.
func TestModuleKeys_holdsTheRemindersInDemoFullOnly(t *testing.T) {
	assert.Contains(t, flagtest.ModuleKeys(), "module_reminders")
	assert.NotContains(t, flagtest.DemoCoreKeys(), "module_reminders")
	assert.NotContains(t, flagtest.DemoMonetizationKeys(), "module_reminders")
	assert.Contains(t, flagtest.DemoFullKeys(), "module_reminders")
}

// PLAN-redesign-cobalto §3, RD-11.3: module_redesign_cobalto is registered
// (seeded OFF) and, with RD-1..RD-10 done, joins demo_core (and so
// demo_monetization, demo_core + subscriptions). demo_full keeps meaning
// "every product module": the redesign is a client look, not a module.
func TestModuleKeys_holdsTheCobaltoRedesignInTheCoreDemos(t *testing.T) {
	const redesign = "module_redesign_cobalto"
	assert.Contains(t, flagtest.ModuleKeys(), redesign)
	assert.Contains(t, flagtest.DemoCoreKeys(), redesign)
	assert.Contains(t, flagtest.DemoMonetizationKeys(), redesign)
	assert.NotContains(t, flagtest.DemoFullKeys(), redesign)

	monetizationModules := slices.DeleteFunc(flagtest.DemoMonetizationKeys(),
		func(k string) bool { return k == redesign })
	assert.Subset(t, flagtest.DemoFullKeys(), monetizationModules)
}

func TestRegistry_returnsCopies(t *testing.T) {
	keys := flagtest.ModuleKeys()
	keys[0] = "module_mutated"
	core := flagtest.DemoCoreKeys()
	core[0] = "module_mutated"

	assert.NotContains(t, flagtest.ModuleKeys(), "module_mutated")
	assert.NotContains(t, flagtest.DemoCoreKeys(), "module_mutated")
}
