package archtest

import (
	"errors"
	"fmt"
	"go/parser"
	"go/token"
	"io/fs"
	"os"
	"path/filepath"
	"slices"
	"strconv"
	"strings"
)

// Rule names one Dependency Rule. A Violation carries the rule it breaks.
type Rule string

// The rules enforced by Check. An empty Rule means the import is allowed.
const (
	RuleDomainImports          Rule = "domain-imports"
	RuleUsecaseImports         Rule = "usecase-imports"
	RuleUsecaseOuterLayer      Rule = "usecase-outer-layer"
	RuleUsecasePlatformAdapter Rule = "usecase-platform-adapter"
	RuleCrossModule            Rule = "cross-module"
	RulePlatformModules        Rule = "platform-modules"
	RulePurePlatformImports    Rule = "pure-platform-imports"
	RuleTestHarness            Rule = "test-harness"
	// RuleInnerTransitiveFramework reports an import of a package of this
	// module that the per-import rules allow but that reaches a framework.
	RuleInnerTransitiveFramework Rule = "inner-transitive-framework"
	// RuleAdapterUnitOfWork reports an HTTP adapter importing the
	// unit-of-work port (P0-30 D-2): adapters call use cases, which own the
	// transactions, so no handler can reach tx.SystemManager.
	RuleAdapterUnitOfWork Rule = "adapter-unit-of-work"
	// RuleKernelImports reports a shared-kernel package (internal/kernel,
	// ADR-0007) importing anything the domain could not: every module's
	// domain imports the kernel, so it is held to the same rule.
	RuleKernelImports Rule = "kernel-imports"
	// RuleInwardAdapter reports a package other than an adapter or cmd/
	// importing the top-level HTTP delivery tree (adapter/..., httperr
	// included; P0-29 FU3): delivery details never flow inward.
	RuleInwardAdapter Rule = "inward-adapter"
)

// Violation is one forbidden import found in a non-test Go file.
type Violation struct {
	File     string // slash-separated, relative to the module root
	Imported string
	Rule     Rule
}

// Inner layer names, as directories under internal/<module>/. The outer layers
// (adapter, infra) need no constant: the rules only name what is allowed inward.
const (
	layerDomain  = "domain"
	layerUsecase = "usecase"
)

const (
	internalDir = "internal"
	platformDir = "platform"
	kernelDir   = "kernel"
)

// domainPlatformAllowlist lists the pure platform packages a domain may import.
// They are held to the domain's own import rule, so the domain cannot reach a
// framework through them.
var domainPlatformAllowlist = []string{"money", "usertext"}

// domainExternalAllowlist lists the exact non-stdlib packages a domain may
// import (ADR-0004): pure algorithms with no I/O and no framework. Pure
// platform packages stay stdlib-only.
var domainExternalAllowlist = []string{"golang.org/x/text/unicode/norm"}

// kernelExternalAllowlist lists pure algorithms used by the shared fiscal kernel.
var kernelExternalAllowlist = []string{"golang.org/x/text/unicode/norm"}

// usecaseExternalAllowlist lists, exactly, the packages from outside this
// module a use case may import: pure standard-library packages and the
// reviewed third-party ones. It is an allowlist, not a framework denylist: a
// transport, driver, SDK or OS package nobody listed (net, os/exec,
// database/sql/driver, a new client library) is refused until someone
// decides it belongs in a use case. This module's own packages are judged by
// the other rules (cross-module, outer-layer, platform adapters, transitive
// frameworks).
var usecaseExternalAllowlist = []string{
	// Standard library: language support, data, text and time.
	"bytes", "cmp", "context", "crypto/sha256", "encoding/base64", "encoding/hex", "encoding/json",
	"errors", "fmt", "io", "iter", "log/slog", "maps", "math", "math/big", "regexp", "slices",
	"sort", "strconv", "strings", "sync", "time", "unicode", "unicode/utf8",
	// Third-party: ids (uuid), structured concurrency (errgroup, singleflight)
	// and the NFKC normalization ADR-0004 allows the domain too.
	"github.com/google/uuid", "golang.org/x/sync/errgroup", "golang.org/x/sync/singleflight",
	"golang.org/x/text/unicode/norm",
}

// platformAdapters are the platform packages that wrap a framework (the
// database adapter and its test harness). Use cases reach them only through
// framework-free ports (internal/platform/tx); infra and cmd/ wire them.
var platformAdapters = []string{"pgdb", "pgtest"}

// frameworkPrefixes are delivery and persistence details that domain and
// usecase packages must never see.
var frameworkPrefixes = []string{
	"net/http",
	"database/sql",
	"gorm.io",
	"github.com/jackc",
}

type kind int

const (
	kindExternal kind = iota // outside this module's internal/ tree (stdlib, third-party, cmd/)
	kindPlatform
	kindKernel // internal/kernel: pure business concepts shared by modules (ADR-0007)
	kindModule
)

// location is where a package sits in the backend layout.
type location struct {
	kind   kind
	module string // module name for kindModule, sub-package name for kindPlatform and kindKernel
	layer  string // first directory under the module; empty for kindPlatform
}

func locate(modulePath, pkg string) location {
	rel, ok := strings.CutPrefix(pkg, modulePath+"/")
	if !ok {
		return location{kind: kindExternal}
	}
	parts := strings.Split(rel, "/")
	if len(parts) < 2 || parts[0] != internalDir {
		return location{kind: kindExternal}
	}
	switch parts[1] {
	case platformDir:
		return location{kind: kindPlatform, module: elementAt(parts, 2)}
	case kernelDir:
		return location{kind: kindKernel, module: elementAt(parts, 2)}
	}
	return location{kind: kindModule, module: parts[1], layer: elementAt(parts, 2)}
}

func elementAt(parts []string, i int) string {
	if i < len(parts) {
		return parts[i]
	}
	return ""
}

// unitOfWorkPort is the platform package holding tx.Manager and
// tx.SystemManager.
const unitOfWorkPort = "tx"

// adapterDir is the delivery layer's directory, both at the top level
// (adapter/http/...) and inside a module (internal/<module>/adapter/...).
const adapterDir = "adapter"

// testHarness is the platform package that only tests may link: it starts
// containers and logs in as superuser with fixed passwords.
const testHarness = "pgtest"

// checkImport returns the rule that importer → imported breaks, or "" if allowed.
func checkImport(modulePath, importer, imported string) Rule {
	from := locate(modulePath, importer)
	to := locate(modulePath, imported)
	var rule Rule
	switch from.kind {
	case kindPlatform:
		rule = checkPlatformImport(from, to, imported)
	case kindKernel:
		rule = checkKernelImport(to, imported)
	case kindModule:
		rule = checkModuleImport(from, to, imported, isOutsideModule(modulePath, imported))
	}
	if rule == "" && isTestHarness(to) && !isTestHarness(from) {
		return RuleTestHarness
	}
	if rule == "" && isAdapter(modulePath, importer, from) && to.kind == kindPlatform && to.module == unitOfWorkPort {
		return RuleAdapterUnitOfWork
	}
	if rule == "" && isDeliveryTree(modulePath, imported) && !isAdapter(modulePath, importer, from) && !isCompositionRoot(modulePath, importer) {
		return RuleInwardAdapter
	}
	return rule
}

// compositionRootDir holds the binaries that wire every layer (cmd/).
const compositionRootDir = "cmd"

// isDeliveryTree reports a package of this module's top-level adapter/ tree
// (the router, the generated server, httperr, ...).
func isDeliveryTree(modulePath, pkg string) bool {
	rel, ok := strings.CutPrefix(pkg, modulePath+"/")
	return ok && (rel == adapterDir || strings.HasPrefix(rel, adapterDir+"/"))
}

func isCompositionRoot(modulePath, pkg string) bool {
	rel, ok := strings.CutPrefix(pkg, modulePath+"/")
	return ok && (rel == compositionRootDir || strings.HasPrefix(rel, compositionRootDir+"/"))
}

// isAdapter reports a package of the delivery layer: the top-level adapter/
// tree or a module's adapter/ layer.
func isAdapter(modulePath, pkg string, loc location) bool {
	if loc.kind == kindModule {
		return loc.layer == adapterDir
	}
	rel, ok := strings.CutPrefix(pkg, modulePath+"/")
	return ok && (rel == adapterDir || strings.HasPrefix(rel, adapterDir+"/"))
}

func isTestHarness(loc location) bool {
	return loc.kind == kindPlatform && loc.module == testHarness
}

// isOutsideModule reports a package that is not this module's (the standard
// library or a third-party module).
func isOutsideModule(modulePath, pkg string) bool {
	return pkg != modulePath && !strings.HasPrefix(pkg, modulePath+"/")
}

func checkModuleImport(from, to location, imported string, outsideModule bool) Rule {
	if from.layer == layerDomain {
		return checkDomainImport(from, to, imported)
	}
	if to.kind == kindModule && to.module != from.module {
		return RuleCrossModule
	}
	if from.layer != layerUsecase {
		return ""
	}
	if outsideModule && !slices.Contains(usecaseExternalAllowlist, imported) {
		return RuleUsecaseImports
	}
	if to.kind == kindModule && to.layer != layerDomain && to.layer != layerUsecase {
		return RuleUsecaseOuterLayer
	}
	if to.kind == kindPlatform && slices.Contains(platformAdapters, to.module) {
		return RuleUsecasePlatformAdapter
	}
	return ""
}

// checkPlatformImport keeps platform free of modules, and keeps the pure
// platform packages (domainPlatformAllowlist) as clean as the domain itself.
func checkPlatformImport(from, to location, imported string) Rule {
	if to.kind == kindModule || to.kind == kindKernel {
		return RulePlatformModules
	}
	if !isPurePlatform(from) {
		return ""
	}
	if to.kind == kindExternal && isPureStdlib(imported) {
		return ""
	}
	if to.kind == kindPlatform && isPurePlatform(to) {
		return ""
	}
	return RulePurePlatformImports
}

// checkDomainImport allows only the standard library (minus frameworks), the
// allow-listed external packages, the module's own domain tree and the
// allow-listed pure platform packages.
func checkDomainImport(from, to location, imported string) Rule {
	switch to.kind {
	case kindExternal:
		if isPureStdlib(imported) || slices.Contains(domainExternalAllowlist, imported) {
			return ""
		}
	case kindModule:
		if to.module == from.module && to.layer == layerDomain {
			return ""
		}
	case kindPlatform:
		if isPurePlatform(to) {
			return ""
		}
	case kindKernel:
		return ""
	}
	return RuleDomainImports
}

// checkKernelImport holds the shared kernel to its import rule: the standard
// library minus frameworks, the exact NFC package for RFC canonicalization,
// pure platform packages and other kernel packages. Never a module.
func checkKernelImport(to location, imported string) Rule {
	switch {
	case to.kind == kindExternal && isPureStdlib(imported),
		to.kind == kindExternal && slices.Contains(kernelExternalAllowlist, imported),
		to.kind == kindKernel,
		isPurePlatform(to):
		return ""
	}
	return RuleKernelImports
}

func isPurePlatform(loc location) bool {
	return loc.kind == kindPlatform && slices.Contains(domainPlatformAllowlist, loc.module)
}

// isPureStdlib reports a standard-library package that is not a framework.
func isPureStdlib(path string) bool {
	return isStdlib(path) && !isFramework(path)
}

func isStdlib(path string) bool {
	first, _, _ := strings.Cut(path, "/")
	return !strings.Contains(first, ".")
}

func isFramework(path string) bool {
	return slices.ContainsFunc(frameworkPrefixes, func(prefix string) bool {
		return path == prefix || strings.HasPrefix(path, prefix+"/")
	})
}

// Check walks every non-test Go file under root (skipping testdata, vendor and
// hidden directories) and returns its Dependency Rule violations, sorted by
// file and import path.
func Check(root, modulePath string) ([]Violation, error) {
	files, err := readImports(root, modulePath)
	if err != nil {
		return nil, err
	}
	graph := newImportGraph(modulePath, files)
	var violations []Violation
	for _, f := range files {
		for _, imported := range f.imports {
			if rule := graph.check(f.importer, imported); rule != "" {
				violations = append(violations, Violation{File: f.rel, Imported: imported, Rule: rule})
			}
		}
	}
	slices.SortFunc(violations, func(a, b Violation) int {
		if c := strings.Compare(a.File, b.File); c != 0 {
			return c
		}
		return strings.Compare(a.Imported, b.Imported)
	})
	return violations, nil
}

func skipDir(root, path, name string) error {
	if path == root {
		return nil
	}
	if name == "testdata" || name == "vendor" || strings.HasPrefix(name, ".") || strings.HasPrefix(name, "_") {
		return filepath.SkipDir
	}
	return nil
}

func isProductionGoFile(name string) bool {
	return strings.HasSuffix(name, ".go") && !strings.HasSuffix(name, "_test.go")
}

// fileImports is the import list of one non-test Go file.
type fileImports struct {
	rel      string // slash-separated, relative to the module root
	importer string // import path of the file's package
	imports  []string
}

// readImports parses the imports of every non-test Go file under root.
func readImports(root, modulePath string) ([]fileImports, error) {
	var files []fileImports
	fset := token.NewFileSet()
	err := filepath.WalkDir(root, func(path string, d fs.DirEntry, err error) error {
		if err != nil {
			return err
		}
		if d.IsDir() {
			return skipDir(root, path, d.Name())
		}
		if !isProductionGoFile(d.Name()) {
			return nil
		}
		f, err := readFile(fset, root, path, modulePath)
		files = append(files, f)
		return err
	})
	if err != nil {
		return nil, fmt.Errorf("archtest: walk %s: %w", root, err)
	}
	return files, nil
}

func readFile(fset *token.FileSet, root, path, modulePath string) (fileImports, error) {
	file, err := parser.ParseFile(fset, path, nil, parser.ImportsOnly)
	if err != nil {
		return fileImports{}, fmt.Errorf("parse %s: %w", path, err)
	}
	rel, err := filepath.Rel(root, path)
	if err != nil {
		return fileImports{}, fmt.Errorf("relative path of %s: %w", path, err)
	}
	rel = filepath.ToSlash(rel)
	importer := modulePath
	if dir := filepath.ToSlash(filepath.Dir(rel)); dir != "." {
		importer = modulePath + "/" + dir
	}
	imports := make([]string, 0, len(file.Imports))
	for _, spec := range file.Imports {
		imported, err := strconv.Unquote(spec.Path.Value)
		if err != nil {
			return fileImports{}, fmt.Errorf("import path in %s: %w", path, err)
		}
		imports = append(imports, imported)
	}
	return fileImports{rel: rel, importer: importer, imports: imports}, nil
}

// ErrNoModuleDirective is returned when a go.mod file has no module line.
var ErrNoModuleDirective = errors.New("archtest: go.mod has no module directive")

// ReadModulePath returns the module path declared in the given go.mod file.
func ReadModulePath(goMod string) (string, error) {
	data, err := os.ReadFile(filepath.Clean(goMod))
	if err != nil {
		return "", fmt.Errorf("archtest: read go.mod: %w", err)
	}
	for line := range strings.Lines(string(data)) {
		if rest, ok := strings.CutPrefix(strings.TrimSpace(line), "module "); ok {
			return strings.Trim(strings.TrimSpace(rest), `"`), nil
		}
	}
	return "", ErrNoModuleDirective
}
